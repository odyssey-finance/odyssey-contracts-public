// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Test} from "forge-std/Test.sol";
import {console} from "forge-std/console.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {ExecLib} from "kernel/utils/ExecLib.sol";
import {Execution} from "kernel/types/Structs.sol";
import {IERC7579Account} from "kernel/interfaces/IERC7579Account.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {IMorpho, Id, MarketParams, IOracle} from "src/interfaces/external/IMorpho.sol";
import {Addresses} from "../../helpers/Addresses.sol";
import {MainnetAddresses} from "../../helpers/MainnetAddresses.sol";
import {KernelHelper} from "../../helpers/KernelHelper.sol";
import {SwapParamsV, IFlashLoanExecutorV, DeployedAbi} from "../DeployedAbi.sol";

/// @notice Simple (non-fuzz) mainnet-fork e2e base for Morpho borrow markets, exercising leverage and
///         deleverage through the REAL deployed FlashLoanExecutor and PositionRegistry. Nothing is mocked.
/// @dev    Concrete markets set `MARKET_ID`, `STRATEGY_ID`, `AMOUNT_IN`, `LEVERAGE_X` in their own
///         `setUp()` and then call `_baseSetUp()`. Collateral/loan tokens are derived from the market id.
abstract contract MorphoBorrowLeverageTestBase is Test {
    using SafeERC20 for IERC20;

    uint256 constant ORACLE_PRICE_SCALE = 1e36;

    /// @dev on-chain Swapper slot in the deployed SwapAggregator (EXECUTOR_2 == 0x229f…).
    uint8 constant SWAPPER_EXECUTOR_INDEX = 2;

    // Deployed mainnet contracts (real, no mocks).
    IFlashLoanExecutorV flashLoanExecutor = IFlashLoanExecutorV(DeployedAbi.FLASH_LOAN_EXECUTOR);
    PositionRegistry positionRegistry = PositionRegistry(0xeE156D8ea7b96a5524CcC3CF9283ab85E80E9534);
    IMorpho morpho = IMorpho(MainnetAddresses.MORPHO);

    // Set by the concrete market's setUp() before calling _baseSetUp().
    bytes32 MARKET_ID;
    uint256 STRATEGY_ID;
    uint256 AMOUNT_IN;
    uint256 LEVERAGE_X;

    // Derived / built during setup.
    IERC20 DEPOSIT_TOKEN;
    IERC20 BORROW_TOKEN;
    IBorrowStrategy position;
    KernelHelper kernelHelper;
    address smartAccount;
    address alice;
    uint256 alicePk;

    /// @dev How much more borrow token (vs. the oracle quote) the leveraged open needed to cover the
    ///      flash loan at market price (1e18 = none). See `_coverAtMarketPrice`.
    uint256 borrowMarketPremium = 1e18;

    function _baseSetUp() internal {
        // Fork mainnet at the current block (no pinned block number).
        vm.createSelectFork(vm.envString("MAINNET_NODE_URL"));
        DeployedAbi.useMainnetEvmVersion(address(vm));
        console.log("forked at block number", block.number);

        kernelHelper = new KernelHelper();
        (alice, alicePk) = makeAddrAndKey("alice-wallet");
        smartAccount = Addresses.KERNEL_FACTORY.createAccount(kernelHelper.buildInitData(alice), 0);

        kernelHelper.installModule(alice, alicePk, address(flashLoanExecutor));

        position = IBorrowStrategy(
            address(
                new ERC1967Proxy{salt: bytes32(0)}(
                    positionRegistry.implementationOf(STRATEGY_ID),
                    abi.encodeWithSignature(
                        "initialize(uint256,address,address)",
                        STRATEGY_ID,
                        smartAccount,
                        positionRegistry
                    )
                )
            )
        );

        MarketParams memory _params = morpho.idToMarketParams(Id.wrap(MARKET_ID));
        DEPOSIT_TOKEN = IERC20(_params.collateralToken);
        BORROW_TOKEN = IERC20(_params.loanToken);
    }

    /*//////////////////////////////////////////////////////////////
                                 TESTS
    //////////////////////////////////////////////////////////////*/

    /// @notice Leverage: open a leveraged position through the FlashLoanExecutor.
    function test_open_leveraged() public {
        _open_leveraged(AMOUNT_IN, LEVERAGE_X);

        uint256 _expectedLTV = (((LEVERAGE_X - 1e18) * 1e18) / LEVERAGE_X) * borrowMarketPremium / 1e18;

        // Tolerance accommodates the extra borrow headroom used to cover real Swapper slippage.
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.02e18);
        assertApproxEqRel(position.depositedAmount(), (AMOUNT_IN * LEVERAGE_X) / 1e18, 0.0075e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqAbs(BORROW_TOKEN.balanceOf(address(position)), 0, 1);
        assertTrue(position.isOpen());
    }

    /// @notice Deleverage: open then close a leveraged position through the FlashLoanExecutor (round-trip).
    function test_close_leveraged() public {
        _open_leveraged(AMOUNT_IN, LEVERAGE_X);

        _close_leveraged();

        assertEq(position.borrowedAmount(), 0);
        assertEq(position.depositedAmount(), 0);
        assertFalse(position.isOpen());
    }

    /// @notice Deleverage without a flash loan: repay the whole debt and withdraw all collateral.
    function test_repayAll_withdrawAll() public {
        _open_leveraged(AMOUNT_IN, LEVERAGE_X);

        uint256 _debt = position.borrowedAmount();
        deal(address(BORROW_TOKEN), address(position), _debt * 2);

        // Deployed strategy ABI is repayAndWithdraw(bytes) = abi.encode(repayAmount, withdrawAmount);
        // max/max repays all debt (by shares) and withdraws all collateral.
        vm.prank(smartAccount);
        (bool _ok, ) = address(position).call(
            abi.encodeWithSignature(
                "repayAndWithdraw(bytes)",
                abi.encode(type(uint256).max, type(uint256).max)
            )
        );
        require(_ok, "repayAndWithdraw failed");

        assertEq(position.borrowedAmount(), 0);
        assertEq(position.depositedAmount(), 0);
    }

    /*//////////////////////////////////////////////////////////////
                          LEVERAGE / DELEVERAGE
    //////////////////////////////////////////////////////////////*/

    function _open_leveraged(uint256 _marginDeposit, uint256 _leverageX) internal {
        bytes memory _positionParams = _getPositionParams();

        deal(address(DEPOSIT_TOKEN), address(position), _marginDeposit);

        (
            uint256 _flashLoanAmount,
            uint256 _totalCollateralDeposit,
            uint256 _borrowAmount
        ) = _calculatePushFeatureWithFlashLoan(DEPOSIT_TOKEN, _marginDeposit, _leverageX);

        bytes memory _pushParams = abi.encode(_totalCollateralDeposit, _borrowAmount);

        bytes memory _featureCalldata = abi.encodeWithSignature("open(bytes,bytes)", _positionParams, _pushParams);

        _callPushFeatureWithFlashLoan({
            flashLoanToken_: DEPOSIT_TOKEN,
            flashLoanAmount_: _flashLoanAmount,
            depositToken_: DEPOSIT_TOKEN,
            featureCalldata_: _featureCalldata,
            transferOutToken_: BORROW_TOKEN,
            transferOutAmount_: _borrowAmount
        });
    }

    function _close_leveraged() internal {
        // Correct deleverage flow (see test/foundry/strategies):
        // 1. flash-borrow the BORROW token
        // 2. repay the debt directly (no zap-in; the flashed token is the borrow token)
        // 3. withdraw all collateral
        // 4. transfer out the withdrawn collateral, zapping it back to the borrow token
        // 5. repay the flash loan in the borrow token
        uint256 _flashLoanAmount = position.borrowedAmount() + 1;

        // Withdraw (and zap to borrow) enough collateral to cover the flash-loan repayment; the
        // extra headroom on top of the oracle quote absorbs real Swapper slippage on the zap-out.
        uint256 _flashLoanRepayAmount = (flashLoanExecutor.getRepayAmount(address(BORROW_TOKEN), _flashLoanAmount) *
            1.02e18) / 1e18;
        uint256 _transferOutAmount = _quoteBorrowInCollateral(_flashLoanRepayAmount);

        // Deployed strategy ABI: close(bytes claimParams, bytes pullParams).
        //  - claimParams = abi.encode(SwapParams[] , bytes) — empty: no rewards to claim.
        //  - pullParams  = abi.encode(repayAmount, withdrawAmount) — max/max repays all (by shares) and withdraws all.
        bytes memory _claimParams = abi.encode(new SwapParamsV[](0), bytes(""));
        bytes memory _pullParams = abi.encode(type(uint256).max, type(uint256).max);
        bytes memory _featureCalldata = abi.encodeWithSignature("close(bytes,bytes)", _claimParams, _pullParams);

        _callPullFeatureWithFlashLoan({
            flashLoanToken_: BORROW_TOKEN,
            flashLoanAmount_: _flashLoanAmount,
            featureCalldata_: _featureCalldata,
            transferOutToken_: DEPOSIT_TOKEN,
            transferOutAmount_: _transferOutAmount
        });
    }

    function _calculatePushFeatureWithFlashLoan(
        IERC20 flashToken_,
        uint256 amountIn_,
        uint256 leverageX_
    ) internal returns (uint256 _flashLoanAmount, uint256 _totalCollateralDeposit, uint256 _borrowAmount) {
        _flashLoanAmount = ((leverageX_ - 1e18) * amountIn_) / 1e18;

        _totalCollateralDeposit = amountIn_ + _flashLoanAmount;

        // Extra headroom on top of the oracle quote to absorb real Swapper slippage on the
        // borrow-token -> collateral-token zap that repays the flash loan.
        uint256 _flashLoanRepayAmount = (flashLoanExecutor.getRepayAmount(address(flashToken_), _flashLoanAmount) *
            1.02e18) / 1e18;

        _borrowAmount = _coverAtMarketPrice(_quoteCollateralInBorrow(_flashLoanRepayAmount), _flashLoanRepayAmount);
    }

    /// @dev The borrow token may trade below the market's oracle price (e.g., depegged synths), in which case
    ///      swapping the oracle-quoted borrow amount can't repay the flash loan. Dry-run the real Swapper swap
    ///      and scale the borrow amount up (+1% buffer) until its output covers `amountOut_`.
    function _coverAtMarketPrice(uint256 borrowAmount_, uint256 amountOut_) internal returns (uint256) {
        borrowMarketPremium = 1e18;
        uint256 _amountOut = _dryRunSwap(BORROW_TOKEN, DEPOSIT_TOKEN, borrowAmount_);
        if (_amountOut >= amountOut_) return borrowAmount_;

        uint256 _adjusted = (borrowAmount_ * amountOut_ * 1.01e18) / (_amountOut * 1e18);
        borrowMarketPremium = (_adjusted * 1e18) / borrowAmount_;
        console.log("borrow market premium (1e18 = none)", borrowMarketPremium);
        return _adjusted;
    }

    /// @dev Execute the Swapper swap the test would do and revert the state, returning its output.
    function _dryRunSwap(IERC20 tokenIn_, IERC20 tokenOut_, uint256 amountIn_) internal returns (uint256 _amountOut) {
        uint256 _snapshot = vm.snapshotState();

        address _swapper = DeployedAbi.executorOf(address(positionRegistry.swapAggregator()), SWAPPER_EXECUTOR_INDEX);
        deal(address(tokenIn_), address(this), amountIn_);
        tokenIn_.forceApprove(_swapper, amountIn_);
        _amountOut = ISwapper(_swapper).swapExactInput(
            address(tokenIn_),
            address(tokenOut_),
            amountIn_,
            0,
            address(this)
        );

        vm.revertToState(_snapshot);
    }

    function _callPushFeatureWithFlashLoan(
        IERC20 flashLoanToken_,
        uint256 flashLoanAmount_,
        IERC20 depositToken_,
        bytes memory featureCalldata_,
        IERC20 transferOutToken_,
        uint256 transferOutAmount_
    ) internal {
        Execution[] memory executions = new Execution[](2);
        executions[0] = Execution({target: address(position), value: 0, callData: featureCalldata_});
        executions[1] = Execution({
            target: address(position),
            value: 0,
            callData: _transferOutCalldata(transferOutToken_, transferOutAmount_, flashLoanToken_)
        });

        SwapParamsV memory _zapInParams = (flashLoanToken_ != depositToken_)
            ? _swapperParams(flashLoanToken_, depositToken_, flashLoanAmount_, address(position))
            : _emptySwapParams();

        _start(flashLoanToken_, flashLoanAmount_, _zapInParams, executions);
    }

    function _callPullFeatureWithFlashLoan(
        IERC20 flashLoanToken_,
        uint256 flashLoanAmount_,
        bytes memory featureCalldata_,
        IERC20 transferOutToken_,
        uint256 transferOutAmount_
    ) internal {
        Execution[] memory executions = new Execution[](2);
        executions[0] = Execution({target: address(position), value: 0, callData: featureCalldata_});
        executions[1] = Execution({
            target: address(position),
            value: 0,
            callData: _transferOutCalldata(transferOutToken_, transferOutAmount_, flashLoanToken_)
        });

        SwapParamsV memory _zapInParams = (flashLoanToken_ != BORROW_TOKEN)
            ? _swapperParams(flashLoanToken_, BORROW_TOKEN, flashLoanAmount_, address(position))
            : _emptySwapParams();

        _start(flashLoanToken_, flashLoanAmount_, _zapInParams, executions);
    }

    /// @dev Invoke `FlashLoanExecutor.start` from the smart account (executor installed as ERC-7579 module).
    function _start(
        IERC20 flashLoanToken_,
        uint256 flashLoanAmount_,
        SwapParamsV memory zapInParams_,
        Execution[] memory executions_
    ) internal {
        vm.prank(alice);
        IERC7579Account(smartAccount).execute(
            ExecLib.encodeSimpleSingle(),
            ExecLib.encodeSingle(
                address(flashLoanExecutor),
                0,
                abi.encodeCall(
                    IFlashLoanExecutorV.start,
                    (address(flashLoanToken_), flashLoanAmount_, address(position), zapInParams_, executions_, alice)
                )
            )
        );
    }

    /// @dev `position.transferOut(token, executor, amount, zapOut)` with the deployed 6-field SwapParams.
    function _transferOutCalldata(
        IERC20 transferOutToken_,
        uint256 transferOutAmount_,
        IERC20 flashLoanToken_
    ) internal view returns (bytes memory) {
        SwapParamsV memory _zapOut = (transferOutToken_ != flashLoanToken_)
            ? _swapperParams(transferOutToken_, flashLoanToken_, transferOutAmount_, address(flashLoanExecutor))
            : _emptySwapParams();

        return
            abi.encodeWithSignature(
                "transferOut(address,address,uint256,(uint8,address,address,uint256,address,bytes))",
                transferOutToken_,
                address(flashLoanExecutor),
                transferOutAmount_,
                _zapOut
            );
    }

    /*//////////////////////////////////////////////////////////////
                        SWAP PARAMS / MORPHO QUOTES
    //////////////////////////////////////////////////////////////*/

    /// @dev Build 6-field SwapParams routed through the on-chain Swapper (executorIndex 2).
    function _swapperParams(
        IERC20 tokenIn_,
        IERC20 tokenOut_,
        uint256 amountIn_,
        address receiver_
    ) internal pure returns (SwapParamsV memory) {
        return
            SwapParamsV({
                executorIndex: SWAPPER_EXECUTOR_INDEX,
                tokenIn: address(tokenIn_),
                tokenOut: address(tokenOut_),
                amountIn: amountIn_,
                receiver: receiver_,
                callData: abi.encodeCall(
                    ISwapper.swapExactInput,
                    (address(tokenIn_), address(tokenOut_), amountIn_, 0, receiver_)
                )
            });
    }

    function _emptySwapParams() internal pure returns (SwapParamsV memory) {
        return
            SwapParamsV({
                executorIndex: 0,
                tokenIn: address(0),
                tokenOut: address(0),
                amountIn: 0,
                receiver: address(0),
                callData: ""
            });
    }

    function _quoteCollateralInBorrow(uint256 amount_) internal view returns (uint256 _amountOut) {
        MarketParams memory _marketParams = morpho.idToMarketParams(Id.wrap(MARKET_ID));
        uint256 _collateralPrice = IOracle(_marketParams.oracle).price(); // denominated in borrow token

        _amountOut = (amount_ * _collateralPrice) / ORACLE_PRICE_SCALE;

        _amountOut = (_amountOut * 100_50) / 100_00;
    }

    function _quoteBorrowInCollateral(uint256 amount_) internal view returns (uint256 _amountOut) {
        MarketParams memory _marketParams = morpho.idToMarketParams(Id.wrap(MARKET_ID));
        uint256 _collateralPrice = IOracle(_marketParams.oracle).price(); // denominated in deposit token

        _amountOut = (amount_ * ORACLE_PRICE_SCALE) / _collateralPrice;

        _amountOut = (_amountOut * 100_50) / 100_00;
    }

    function _getPositionParams() internal view returns (bytes memory) {
        return abi.encode(abi.encode(address(DEPOSIT_TOKEN)), abi.encode(MARKET_ID));
    }
}
