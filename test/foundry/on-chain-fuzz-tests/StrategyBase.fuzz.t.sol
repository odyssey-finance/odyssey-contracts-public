// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {ExecLib} from "kernel/utils/ExecLib.sol";
import {Execution} from "kernel/types/Structs.sol";
import {Addresses} from "../helpers/Addresses.sol";
import {KernelHelper} from "../helpers/KernelHelper.sol";
import {SwapParams} from "src/components/SwapAggregator.sol";
import {SwapParamsV, IFlashLoanExecutorV, IBorrowStrategyV, DeployedAbi} from "./DeployedAbi.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {IERC7579Account} from "kernel/interfaces/IERC7579Account.sol";
import {SwapCalldataHelper, SwapAggregator} from "../helpers/SwapCalldata.sol";
import {console} from "forge-std/console.sol";

abstract contract StrategyBaseFuzzTest is Test {
    using Address for address;
    using SafeERC20 for IERC20;

    IERC20 DEPOSIT_TOKEN;
    IERC20 BORROW_TOKEN;
    SwapAggregator swapAggregator = SwapAggregator.Swapper;

    address smartAccount;

    // same addresses on all networks
    IFlashLoanExecutorV flashLoanExecutor = IFlashLoanExecutorV(DeployedAbi.FLASH_LOAN_EXECUTOR);
    PositionRegistry positionRegistry = PositionRegistry(0xeE156D8ea7b96a5524CcC3CF9283ab85E80E9534);

    uint256 STRATEGY_ID;
    IBorrowStrategy strategyImpl;
    IBorrowStrategy position;
    KernelHelper kernelHelper;

    address alice;
    uint256 alicePk;

    /// @dev How much more borrow token (vs. the oracle quote) the latest leveraged open needed to cover the
    ///      flash loan at market price (1e18 = none). See `_coverAtMarketPrice`.
    uint256 borrowMarketPremium = 1e18;

    function setUp() public virtual {
        _forkSetUp();
        DeployedAbi.useMainnetEvmVersion(address(vm));
        // for debug purposes
        console.log("forked at block number", block.number);
        kernelHelper = new KernelHelper();
        (alice, alicePk) = makeAddrAndKey("alice");
        smartAccount = Addresses.KERNEL_FACTORY.createAccount(kernelHelper.buildInitData(alice), 0);

        kernelHelper.installModule(alice, alicePk, address(flashLoanExecutor));
        strategyImpl = IBorrowStrategy(positionRegistry.implementationOf(STRATEGY_ID));

        position = IBorrowStrategy(
            address(
                new ERC1967Proxy{salt: bytes32(0)}(
                    address(strategyImpl),
                    abi.encodeWithSignature(
                        "initialize(uint256,address,address)",
                        STRATEGY_ID,
                        smartAccount,
                        positionRegistry
                    )
                )
            )
        );
    }

    function testFuzz_open_leveraged(uint256 _marginDeposit, uint256 _leverageX) public virtual {
        _marginDeposit = bound(_marginDeposit, 2, 5);
        _leverageX = bound(_leverageX, 2, 4) * 1e18;

        _marginDeposit = _marginDeposit * (10 ** IERC20Metadata(address(DEPOSIT_TOKEN)).decimals());

        _open_leveraged_and_assert(_marginDeposit, _leverageX);
    }

    function testFuzz_repay(uint256 _marginDeposit, uint256 _repayPercentage) public virtual {
        _marginDeposit = bound(_marginDeposit, 5, 10);
        _repayPercentage = bound(_repayPercentage, 11, 19);
        uint256 _leverageX = 2e18;
        _marginDeposit = _marginDeposit * (10 ** IERC20Metadata(address(DEPOSIT_TOKEN)).decimals());
        _open_leveraged(_marginDeposit, _leverageX);
        vm.warp(block.timestamp + 30 days);
        // Pay tiny amount to ensure accrue interest is called
        _repay(100);
        uint256 _borrowedAmount = position.borrowedAmount();
        uint256 _repayAmount = (_borrowedAmount * _repayPercentage) / 100;

        _repay(_repayAmount);

        assertApproxEqRel(position.borrowedAmount(), _borrowedAmount - _repayAmount, 0.001e18);
    }

    function testFuzz_repayAll_withdrawAll(uint256 _marginDeposit) public virtual {
        _marginDeposit = bound(_marginDeposit, 1, 10);
        uint256 _leverageX = 2e18;
        _marginDeposit = _marginDeposit * (10 ** IERC20Metadata(address(DEPOSIT_TOKEN)).decimals());
        _open_leveraged(_marginDeposit, _leverageX);
        vm.warp(block.timestamp + 5 days);
        uint256 _borrowedAmount = position.borrowedAmount();
        deal(address(BORROW_TOKEN), address(position), _borrowedAmount * 2);
        vm.prank(smartAccount);
        IBorrowStrategyV(address(position)).repayAndWithdraw(abi.encode(type(uint256).max, type(uint256).max));
        assertEq(position.borrowedAmount(), 0);
        assertEq(position.depositedAmount(), 0);
    }

    function testFuzz_close_leveraged(uint256 _marginDeposit, uint256 _leverageX) public virtual {
        _marginDeposit = bound(_marginDeposit, 1, 10);
        _leverageX = bound(_leverageX, 2, 5) * 1e18;
        _marginDeposit = _marginDeposit * (10 ** IERC20Metadata(address(DEPOSIT_TOKEN)).decimals());
        _open_leveraged(_marginDeposit, _leverageX);
        // vm.warp(block.timestamp + 2 hours);
        _close_leveraged();
        assertEq(position.borrowedAmount(), 0);
        assertEq(position.depositedAmount(), 0);
    }

    function _open_leveraged(uint256 _marginDeposit, uint256 _leverageX) internal virtual {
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

    function _open_leveraged_and_assert(uint256 _amountIn, uint256 _leverageX) internal virtual {
        _open_leveraged(_amountIn, _leverageX);

        uint256 _expectedLTV = ((((_leverageX - 1e18) * 1e18) / _leverageX) * borrowMarketPremium) / 1e18;

        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqAbs(BORROW_TOKEN.balanceOf(address(position)), 0, 1);
        assertTrue(position.isOpen());
        assertApproxEqRel(position.depositedAmount(), (_amountIn * _leverageX) / 1e18, 0.0075e18);
        assertEq(address(position.asset()), address(DEPOSIT_TOKEN));
    }

    function _close_leveraged() internal virtual {
        uint256 _repayAmount = position.borrowedAmount();
        _repayAmount = (_repayAmount * 105) / 100;
        uint256 _withdrawAmount = type(uint256).max;

        // by default deposit token is the flash loan token
        uint256 _flashLoanAmount = _quoteBorrowInCollateral(_repayAmount);
        uint256 _transferOutAmount = (flashLoanExecutor.getRepayAmount(address(DEPOSIT_TOKEN), _flashLoanAmount) *
            100_10) / 100_00;
        bytes memory _pullParams = abi.encode(UINT256_MAX, _withdrawAmount);

        bytes memory _featureCalldata = abi.encodeWithSignature(
            DeployedAbi.CLOSE_SIGNATURE,
            DeployedAbi.emptyClaimParams(),
            _pullParams
        );

        // 1. flash loan deposit token.
        // 2. zap-in for borrow token and transfer it to position contract
        // 3. repay debt
        // 4. withdraw all amount from position
        // 5. transfer repayment to FLE
        _callPullFeatureWithFlashLoan({
            flashLoanToken_: DEPOSIT_TOKEN,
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
    ) internal virtual returns (uint256 _flashLoanAmount, uint256 _totalCollateralDeposit, uint256 _borrowAmount) {
        _flashLoanAmount = ((leverageX_ - 1e18) * amountIn_) / 1e18;

        _totalCollateralDeposit = amountIn_ + _flashLoanAmount;

        uint256 _flashLoanRepayAmount = (flashLoanExecutor.getRepayAmount(address(flashToken_), _flashLoanAmount) *
            1.001e18) / 1e18;

        _borrowAmount = _coverAtMarketPrice(_quoteCollateralInBorrow(_flashLoanRepayAmount), _flashLoanRepayAmount);
    }

    /// @dev The borrow token may trade below the market's oracle price (e.g., depegged synths), in which case
    ///      swapping the oracle-quoted borrow amount can't repay the flash loan. Dry-run the real swap and scale
    ///      the borrow amount up (+1% buffer) until its output covers `amountOut_`.
    function _coverAtMarketPrice(uint256 borrowAmount_, uint256 amountOut_) internal returns (uint256) {
        borrowMarketPremium = 1e18;
        uint256 _amountOut = _dryRunSwap(BORROW_TOKEN, DEPOSIT_TOKEN, borrowAmount_);
        if (_amountOut >= amountOut_) return borrowAmount_;

        uint256 _adjusted = (borrowAmount_ * amountOut_ * 1.01e18) / (_amountOut * 1e18);
        borrowMarketPremium = (_adjusted * 1e18) / borrowAmount_;
        console.log("borrow market premium (1e18 = none)", borrowMarketPremium);
        return _adjusted;
    }

    /// @dev Execute the swap the test would do (same aggregator) and revert the state, returning its output.
    function _dryRunSwap(IERC20 tokenIn_, IERC20 tokenOut_, uint256 amountIn_) internal returns (uint256 _amountOut) {
        uint256 _snapshot = vm.snapshotState();

        SwapParamsV memory _params = _getSwapParams(tokenIn_, tokenOut_, address(this), amountIn_);
        address _executor = DeployedAbi.executorOf(address(positionRegistry.swapAggregator()), _params.executorIndex);

        deal(address(tokenIn_), address(this), amountIn_);
        tokenIn_.forceApprove(_executor, amountIn_);
        uint256 _before = tokenOut_.balanceOf(address(this));
        _executor.functionCall(_params.callData);
        _amountOut = tokenOut_.balanceOf(address(this)) - _before;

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
            callData: abi.encodeWithSignature(
                DeployedAbi.TRANSFER_OUT_SIGNATURE,
                transferOutToken_,
                address(flashLoanExecutor),
                transferOutAmount_,
                (transferOutToken_ != flashLoanToken_)
                    ? _getSwapParams(transferOutToken_, flashLoanToken_, address(flashLoanExecutor), transferOutAmount_)
                    : _getSwapParams(IERC20(address(0)), IERC20(address(0)), address(0), 0)
            )
        });

        SwapParamsV memory _zapInParams = (flashLoanToken_ != depositToken_)
            ? _getSwapParams(flashLoanToken_, depositToken_, address(position), flashLoanAmount_)
            : _getSwapParams(IERC20(address(0)), IERC20(address(0)), address(0), 0);

        vm.prank(alice);
        IERC7579Account(smartAccount).execute(
            ExecLib.encodeSimpleSingle(),
            ExecLib.encodeSingle(
                address(flashLoanExecutor),
                0,
                abi.encodeCall(
                    IFlashLoanExecutorV.start,
                    (address(flashLoanToken_), flashLoanAmount_, address(position), _zapInParams, executions, alice)
                )
            )
        );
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
            callData: abi.encodeWithSignature(
                DeployedAbi.TRANSFER_OUT_SIGNATURE,
                transferOutToken_,
                address(flashLoanExecutor),
                transferOutAmount_,
                (transferOutToken_ != flashLoanToken_)
                    ? _getSwapParams(transferOutToken_, flashLoanToken_, address(flashLoanExecutor), transferOutAmount_)
                    : _getSwapParams(IERC20(address(0)), IERC20(address(0)), address(0), 0)
            )
        });

        SwapParamsV memory _zapInParams = (flashLoanToken_ != BORROW_TOKEN)
            ? _getSwapParams(flashLoanToken_, BORROW_TOKEN, address(position), flashLoanAmount_)
            : _getSwapParams(IERC20(address(0)), IERC20(address(0)), address(0), 0);

        vm.prank(alice);
        IERC7579Account(smartAccount).execute(
            ExecLib.encodeSimpleSingle(),
            ExecLib.encodeSingle(
                address(flashLoanExecutor),
                0,
                abi.encodeCall(
                    IFlashLoanExecutorV.start,
                    (
                        address(flashLoanToken_), // borrowToken
                        flashLoanAmount_, // borrowAmount
                        address(position),
                        _zapInParams,
                        executions,
                        alice
                    )
                )
            )
        );
    }

    function _forkSetUp() internal virtual;

    function _quoteCollateralInBorrow(uint256 flashLoanRepayAmount_) internal view virtual returns (uint256);

    function _quoteBorrowInCollateral(uint256 flashLoanRepayAmount_) internal view virtual returns (uint256);

    function _getPositionParams() internal view virtual returns (bytes memory);

    function _getSwapParams(
        IERC20 tokenIn_,
        IERC20 tokenOut_,
        address receiver_,
        uint256 amountIn_
    ) internal virtual returns (SwapParamsV memory) {
        SwapCalldataHelper swapCalldataHelper = new SwapCalldataHelper();
        SwapParams memory _params = swapCalldataHelper.prepareSwapParams(
            tokenIn_,
            tokenOut_,
            amountIn_,
            receiver_,
            swapAggregator
        );
        // Drop the fields the deployed contracts don't have (`amountOutMin`, `refundAddress`)
        return
            SwapParamsV({
                executorIndex: _params.executorIndex,
                tokenIn: address(_params.tokenIn),
                tokenOut: address(_params.tokenOut),
                amountIn: _params.amountIn,
                receiver: _params.receiver,
                callData: _params.callData
            });
    }

    function _repay(uint256 repayAmount_) internal virtual {
        deal(address(BORROW_TOKEN), address(position), repayAmount_);
        vm.prank(smartAccount);
        IBorrowStrategyV(address(position)).repay(abi.encode(repayAmount_));
    }
}
