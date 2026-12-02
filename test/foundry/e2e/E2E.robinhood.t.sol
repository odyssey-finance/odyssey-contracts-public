// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {IERC7579Account} from "kernel/interfaces/IERC7579Account.sol";
import {ExecLib, Execution as KernelExecution} from "kernel/utils/ExecLib.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {IStrategy} from "src/strategies/Strategy.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {IKernel} from "src/interfaces/external/IKernel.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {KernelHelper} from "test/foundry/helpers/KernelHelper.sol";
import {RobinhoodAddresses as Addresses} from "../helpers/RobinhoodAddresses.sol";
import {Addresses as SharedAddresses} from "../helpers/Addresses.sol";

/// @dev `SwapParams` layout of the live Robinhood deployment (predates `amountOutMin`/`refundAddress`)
struct LegacySwapParams {
    uint8 executorIndex;
    IERC20 tokenIn;
    IERC20 tokenOut;
    uint256 amountIn;
    address receiver;
    bytes callData;
}

interface ILegacyFlashLoanExecutor {
    function start(
        IERC20 borrowToken_,
        uint256 borrowAmount_,
        address beneficiary_,
        LegacySwapParams memory zapInParams_,
        KernelExecution[] memory executions_,
        address refundAddress_
    ) external;
}

/// @dev `close` signature of the live Robinhood strategies (predates removal of the swap params)
interface ILegacyStrategy {
    function close(bytes memory swapParams_, bytes memory pullParams_) external;
}

/// @dev Exercises the *live* Robinhood Chain deployment: the real PositionRegistry, SwapAggregator,
/// FlashLoanERC7579Executor and registered strategies. Nothing is deployed here except mocks.
contract E2E_Robinhood_Test is Test {
    IERC20 DEPOSIT_TOKEN = Addresses.USDe; // 18 decimals
    IERC20 BORROW_TOKEN = Addresses.USDG; // 6 decimals

    address alice;
    uint256 alicePrivKey;
    IKernel smartAccount;
    KernelHelper kernelHelper;
    MasterOracleMock oracle;

    function setUp() public {
        vm.createSelectFork(vm.envString("ROBINHOOD_FORK_NODE_URL"), vm.envUint("ROBINHOOD_FORK_BLOCK_NUMBER"));

        // This chain has no Metronome MasterOracle; both legs are ~$1 stables
        oracle = new MasterOracleMock();
        oracle.updatePrice(address(DEPOSIT_TOKEN), 1e18);
        oracle.updatePrice(address(BORROW_TOKEN), 1e18);

        _setupSwapper();

        (alice, alicePrivKey) = makeAddrAndKey("alice");
        kernelHelper = new KernelHelper();
        smartAccount = IKernel(
            SharedAddresses.KERNEL_FACTORY
                .createAccount(kernelHelper.buildInitData(alice), kernelHelper.WALLET_NONCE_KEY())
        );
        kernelHelper.installModule(alice, alicePrivKey, address(Addresses.FLASH_LOAN_EXECUTOR));

        vm.label(address(DEPOSIT_TOKEN), "USDe");
        vm.label(address(BORROW_TOKEN), "USDG");
        vm.label(address(smartAccount), "SCA");
        vm.label(address(Addresses.POSITION_REGISTRY), "PositionRegistry");
        vm.label(address(Addresses.FLASH_LOAN_EXECUTOR), "FlashLoanExecutor");
    }

    /// @dev The live SwapAggregator's executor 0 is 1inch. Replace it with a mock so the leverage
    /// flow can be exercised without a real quote/route.
    function _setupSwapper() private {
        SwapperMock swapperMock = new SwapperMock(oracle);
        vm.etch(Addresses.ONE_INCH, address(swapperMock).code);
        vm.store(Addresses.ONE_INCH, bytes32(uint256(0)), bytes32(uint256(uint160(address(oracle)))));
        deal(address(DEPOSIT_TOKEN), Addresses.ONE_INCH, 1_000_000e18);
        deal(address(BORROW_TOKEN), Addresses.ONE_INCH, 1_000_000e6);
    }

    function _deployPosition(uint256 strategyId_, uint256 salt_) private returns (address) {
        return Addresses.POSITION_REGISTRY.deployPosition(address(smartAccount), strategyId_, salt_);
    }

    function _morphoPositionParams() private view returns (bytes memory) {
        return abi.encode(abi.encode(address(DEPOSIT_TOKEN)), abi.encode(Addresses.MORPHO_MARKET_USDe_USDG));
    }

    /*//////////////////////////////////////////////////////////////
                          DEPLOYMENT WIRING
    //////////////////////////////////////////////////////////////*/

    function test_registryIsWiredCorrectly() external view {
        assertEq(Addresses.POSITION_REGISTRY.owner(), Addresses.ODYSSEY_SAFE, "registry owner should be the Safe");
        assertEq(Addresses.POSITION_REGISTRY.feeCollector(), Addresses.ODYSSEY_SAFE, "feeCollector should be the Safe");
        assertEq(
            address(Addresses.POSITION_REGISTRY.swapAggregator()),
            address(Addresses.SWAP_AGGREGATOR),
            "swapAggregator not set"
        );
    }

    function test_strategiesAreRegistered() external view {
        address[] memory _morpho = Addresses.POSITION_REGISTRY.implementationsOf(Addresses.MORPHO_STRATEGY_ID);
        address[] memory _erc4626 = Addresses.POSITION_REGISTRY.implementationsOf(Addresses.ERC4626_STRATEGY_ID);

        assertEq(_morpho.length, 1);
        assertEq(_morpho[0], Addresses.MORPHO_BORROW_STRATEGY);
        assertEq(_erc4626.length, 1);
        assertEq(_erc4626[0], Addresses.ERC4626_STRATEGY);

        assertEq(
            Addresses.POSITION_REGISTRY.feePolicyOf(Addresses.MORPHO_STRATEGY_ID),
            Addresses.PERFORMANCE_FEE_POLICY_1000_0_0
        );
        assertEq(
            Addresses.POSITION_REGISTRY.feePolicyOf(Addresses.ERC4626_STRATEGY_ID),
            Addresses.PERFORMANCE_FEE_POLICY_1000_0_0
        );
    }

    function test_swapAggregatorExecutors() external view {
        assertEq(Addresses.SWAP_AGGREGATOR.EXECUTOR_0(), Addresses.ONE_INCH, "executor 0 should be 1inch");
        assertEq(
            Addresses.SWAP_AGGREGATOR.EXECUTOR_1(), Addresses.MATCHA_ALLOWANCE_HOLDER, "executor 1 should be Matcha"
        );
        assertEq(
            Addresses.SWAP_AGGREGATOR.EXECUTOR_2(),
            Addresses.UNISWAP_UNIVERSAL_ROUTER,
            "executor 2 should be the Universal Router"
        );
        assertEq(Addresses.SWAP_AGGREGATOR.EXECUTOR_3(), address(0));
        assertEq(Addresses.SWAP_AGGREGATOR.EXECUTOR_4(), address(0));
    }

    function test_flashLoanExecutorHasMorphoLender() external view {
        assertEq(
            Addresses.FLASH_LOAN_EXECUTOR.flashLoanComponentBySender(address(Addresses.MORPHO)),
            Addresses.MORPHO_FLASH_LOAN,
            "Morpho should be a registered flash lender"
        );
    }

    /*//////////////////////////////////////////////////////////////
                              MORPHO
    //////////////////////////////////////////////////////////////*/

    function test_openMorphoPosition() external {
        IBorrowStrategy position = IBorrowStrategy(_deployPosition(Addresses.MORPHO_STRATEGY_ID, 0));
        address[] memory _positions = Addresses.POSITION_REGISTRY.positionsOf(address(smartAccount));
        assertEq(_positions.length, 1);
        assertEq(_positions[0], address(position), "position should be registered to the smart account");

        uint256 _depositAmount = 10_000e18; // USDe
        uint256 _borrowAmount = 5_000e6; // USDG
        deal(address(DEPOSIT_TOKEN), address(position), _depositAmount);

        vm.prank(address(smartAccount));
        position.open(_morphoPositionParams(), abi.encode(_depositAmount, _borrowAmount));

        assertTrue(position.isOpen());
        assertEq(address(position.asset()), address(DEPOSIT_TOKEN));
        assertApproxEqRel(position.depositedAmount(), _depositAmount, 0.001e18);
        assertApproxEqRel(position.borrowedAmount(), _borrowAmount, 0.001e18);
        assertEq(BORROW_TOKEN.balanceOf(address(position)), _borrowAmount);
        assertEq(position.collateralFactor(), 0.915e18);

        uint256 _healthFactor = position.healthFactor();
        assertGt(_healthFactor, 1e18, "position should be healthy");
    }

    function test_closeMorphoPosition() external {
        IBorrowStrategy position = IBorrowStrategy(_deployPosition(Addresses.MORPHO_STRATEGY_ID, 1));

        uint256 _depositAmount = 10_000e18;
        uint256 _borrowAmount = 5_000e6;
        deal(address(DEPOSIT_TOKEN), address(position), _depositAmount);

        vm.startPrank(address(smartAccount));
        position.open(_morphoPositionParams(), abi.encode(_depositAmount, _borrowAmount));

        // Cover accrued interest
        deal(address(BORROW_TOKEN), address(position), 2 * _borrowAmount);
        vm.warp(block.timestamp + 1 hours);
        ILegacyStrategy(address(position))
            .close(abi.encode(new LegacySwapParams[](0), ""), abi.encode(type(uint256).max, type(uint256).max));
        vm.stopPrank();

        assertFalse(position.isOpen());
        assertEq(uint256(position.status()), uint256(IStrategy.Status.CLOSED));
        assertEq(position.totalAllocated(), 0);
        assertApproxEqRel(DEPOSIT_TOKEN.balanceOf(address(position)), _depositAmount, 0.01e18);
    }

    function test_openMorphoPositionWithLeverage() external {
        IBorrowStrategy position = IBorrowStrategy(_deployPosition(Addresses.MORPHO_STRATEGY_ID, 2));

        uint256 _marginAmount = 10_000e18;
        uint256 _leverageX = 2e18;
        deal(address(DEPOSIT_TOKEN), address(position), _marginAmount);
        // Note: `healthFactor()` reverts before `open()` on this strategy - the market id is still 0x0
        assertFalse(position.isOpen());

        _openWithLeverage(position, _marginAmount, _leverageX);

        assertTrue(position.isOpen());
        // ~2x: collateral ≈ 2 * margin, debt ≈ 1 * margin
        assertApproxEqRel(position.depositedAmount(), 2 * _marginAmount, 0.02e18);
        uint256 _healthFactor = position.healthFactor();
        assertGt(_healthFactor, 1e18, "leveraged position should be healthy");
        assertLt(_healthFactor, 3e18, "leverage should have taken effect");
    }

    function _openWithLeverage(IBorrowStrategy position_, uint256 marginAmount_, uint256 leverageX_) private {
        uint256 _flashLoanAmount = ((leverageX_ - 1e18) * marginAmount_) / 1e18;
        uint256 _depositAmount = marginAmount_ + _flashLoanAmount;
        // Borrow slightly more than needed to cover swap slippage when repaying the flash loan
        uint256 _borrowAmount =
            (oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _flashLoanAmount) * 1.001e18) / 1e18;

        KernelExecution[] memory _executions = new KernelExecution[](2);
        _executions[0] = KernelExecution({
            target: address(position_),
            value: 0,
            callData: abi.encodeWithSignature(
                "open(bytes,bytes)", _morphoPositionParams(), abi.encode(_depositAmount, _borrowAmount)
            )
        });
        _executions[1] = KernelExecution({
            target: address(position_),
            value: 0,
            callData: abi.encodeWithSignature(
                "transferOut(address,address,uint256,(uint8,address,address,uint256,address,bytes))",
                BORROW_TOKEN,
                address(Addresses.FLASH_LOAN_EXECUTOR),
                _borrowAmount,
                LegacySwapParams({
                    executorIndex: 0, // 1inch slot, mocked in `_setupSwapper`
                    tokenIn: BORROW_TOKEN,
                    tokenOut: DEPOSIT_TOKEN,
                    amountIn: _borrowAmount,
                    receiver: address(Addresses.FLASH_LOAN_EXECUTOR),
                    callData: abi.encodeCall(
                        ISwapper.swapExactInput,
                        (
                            address(BORROW_TOKEN),
                            address(DEPOSIT_TOKEN),
                            _borrowAmount,
                            0,
                            address(Addresses.FLASH_LOAN_EXECUTOR)
                        )
                    )
                })
            )
        });

        LegacySwapParams memory _zapInParams = LegacySwapParams({
            executorIndex: 0,
            tokenIn: IERC20(address(0)),
            tokenOut: IERC20(address(0)),
            amountIn: 0,
            receiver: address(0),
            callData: ""
        });

        bytes memory _startCall = abi.encodeCall(
            ILegacyFlashLoanExecutor.start,
            (DEPOSIT_TOKEN, _flashLoanAmount, address(position_), _zapInParams, _executions, alice)
        );

        vm.prank(alice);
        IERC7579Account(address(smartAccount))
            .execute(
                ExecLib.encodeSimpleSingle(),
                ExecLib.encodeSingle(address(Addresses.FLASH_LOAN_EXECUTOR), 0, _startCall)
            );
    }

    /*//////////////////////////////////////////////////////////////
                              ERC4626
    //////////////////////////////////////////////////////////////*/

    function test_openErc4626Position() external {
        IStrategy position = IStrategy(_deployPosition(Addresses.ERC4626_STRATEGY_ID, 0));

        IERC4626 _vault = Addresses.STEAKHOUSE_USDG;
        uint256 _depositAmount = 10_000e6; // USDG
        deal(address(BORROW_TOKEN), address(position), _depositAmount);

        bytes memory _positionParams = abi.encode(abi.encode(address(BORROW_TOKEN), abi.encode(address(_vault))));

        vm.prank(address(smartAccount));
        position.open(_positionParams, abi.encode(_depositAmount, 0));

        assertTrue(position.isOpen());
        assertEq(address(position.asset()), address(BORROW_TOKEN));
        assertEq(BORROW_TOKEN.balanceOf(address(position)), 0, "assets should be in the vault");
        assertGt(_vault.balanceOf(address(position)), 0, "no vault shares minted");
        assertApproxEqRel(position.totalAllocated(), _depositAmount, 0.001e18);
    }
}
