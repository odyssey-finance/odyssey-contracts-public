// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC7579Account} from "kernel/interfaces/IERC7579Account.sol";
import {ExecLib, Execution as KernelExecution} from "kernel/utils/ExecLib.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {ZeroedFeePolicy} from "src/fees/ZeroedFeePolicy.sol";
import {IStrategy} from "src/interfaces/IStrategy.sol";
import {SynthStrategy} from "src/strategies/SynthStrategy.sol";
import {Synth} from "src/components/Synth.sol";
import {AaveV3BorrowStrategy} from "src/strategies/AaveV3BorrowStrategy.sol";
import {AaveV3} from "src/components/AaveV3.sol";
import {FlashLoanExecutor, FlashLoanERC7579Executor} from "src/executors/flash-loan/FlashLoanERC7579Executor.sol";
import {SwapParams, SwapAggregator} from "src/components/SwapAggregator.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {MainnetAddresses} from "../helpers/MainnetAddresses.sol";
import {MainnetTestHelper} from "../helpers/MainnetTestHelper.sol";
import {Addresses} from "../helpers/Addresses.sol";
import {Constants} from "../helpers/Constants.sol";
import {LooprFactory} from "src/LooprFactory.sol";

/// @dev Minimal interface to read ECDSAValidator public storage
interface IECDSAValidator {
    function ecdsaValidatorStorage(address smartAccount) external view returns (address owner);
}

/**
 * @title LooprFactory_Test
 * @notice E2E tests for LooprFactory covering:
 *         1. deployAndCall()  — SynthStrategy, vaUSDC, no flash loan
 *         2. deployAndCall()  — AaveV3BorrowStrategy, WETH/USDC, flash loan via caller execs
 *         3. deployAndOpen()  — AaveV3BorrowStrategy, WETH/USDC, flash loan via built-in Loopr flow
 */
contract LooprFactory_Test is Test {
    // ── Shared state ──
    address alice;
    PositionRegistry positionRegistry;
    LooprFactory factory;
    FlashLoanExecutor fleExecutor;

    // ── Strategy IDs ──
    uint256 synthStrategyId;
    uint256 aaveV3StrategyId;

    // ── Constants ──
    IERC20 constant WETH = MainnetAddresses.WETH;
    IERC20 constant USDC = MainnetAddresses.USDC;

    // =====================================================================
    // Setup
    // =====================================================================

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));
        (alice, ) = makeAddrAndKey("alice");
        deal(alice, 10 ether);

        _deployInfra();
        factory = new LooprFactory(Addresses.KERNEL_FACTORY, Addresses.ECDSA_VALIDATOR, positionRegistry);
    }

    // =====================================================================
    // Tests
    // =====================================================================

    /// @notice deployAndCall() with SynthStrategy — no flash loan, single open() exec
    function test_deployAndCall_simple() external {
        uint256 depositAmount = 100e18;
        deal(address(MainnetAddresses.vaUSDC), alice, depositAmount);

        address expectedSCA = factory.getAddress(_singleModule(address(fleExecutor)), bytes32(0));
        address expectedPosition = positionRegistry.getPositionAddress(expectedSCA, synthStrategyId, 0);

        KernelExecution[] memory execs = _buildSimpleExecs(expectedPosition, depositAmount);

        (address sca, address position, address validator) = _callDeploy(
            synthStrategyId,
            0,
            IERC20(address(MainnetAddresses.vaUSDC)),
            depositAmount,
            execs
        );

        assertEq(sca, expectedSCA, "SCA address matches predicted");
        assertEq(position, expectedPosition, "Position address matches predicted");
        _assertCommon(sca, validator, position, IERC20(address(MainnetAddresses.vaUSDC)));

        emit log_named_string("=== DEPLOY: SIMPLE (SYNTH) ===", "");
        emit log_named_address("SCA      ", sca);
        emit log_named_address("Position ", position);
        emit log_named_uint("Deposit  ", depositAmount);
    }

    /// @notice deployAndCall() with AaveV3BorrowStrategy — flash loan via caller-provided execs
    function test_deployAndCall_loopr() external {
        uint256 marginAmount = 2.5e18; // 2.5 WETH
        uint256 flashLoanAmount = _flashLoanAmount(marginAmount, 1.5e18);
        uint256 totalDeposit = marginAmount + flashLoanAmount;

        deal(address(WETH), alice, marginAmount);

        address expectedSCA = factory.getAddress(_singleModule(address(fleExecutor)), bytes32(0));
        address expectedPosition = positionRegistry.getPositionAddress(expectedSCA, aaveV3StrategyId, 0);

        KernelExecution[] memory execs = _buildLooprExecs(
            expectedPosition,
            address(WETH),
            marginAmount,
            totalDeposit,
            flashLoanAmount
        );

        (address sca, address position, address validator) = _callDeploy(
            aaveV3StrategyId,
            0,
            WETH,
            marginAmount,
            execs
        );

        assertEq(sca, expectedSCA, "SCA address matches predicted");
        assertEq(position, expectedPosition, "Position address matches predicted");
        _assertCommon(sca, validator, position, WETH);
        _assertLooprPosition(position, totalDeposit);

        emit log_named_string("=== DEPLOY: LOOPR (AAVE V3) ===", "");
        emit log_named_address("SCA              ", sca);
        emit log_named_address("Position         ", position);
        emit log_named_uint("Margin (WETH)    ", marginAmount);
        emit log_named_uint("Flash loan       ", flashLoanAmount);
        emit log_named_uint("Total deposit    ", totalDeposit);
        emit log_named_uint("Deposited amount ", AaveV3BorrowStrategy(payable(position)).depositedAmount());
        emit log_named_uint("Borrowed amount  ", AaveV3BorrowStrategy(payable(position)).borrowedAmount());
    }

    function test_deployAndCall_usingNativeETH() external {
        uint256 marginAmount = 2.5e18; // 2.5 WETH
        uint256 flashLoanAmount = _flashLoanAmount(marginAmount, 1.5e18);
        uint256 totalDeposit = marginAmount + flashLoanAmount;

        deal(alice, marginAmount);

        address expectedSCA = factory.getAddress(_singleModule(address(fleExecutor)), bytes32(0));
        address expectedPosition = positionRegistry.getPositionAddress(expectedSCA, aaveV3StrategyId, 0);

        KernelExecution[] memory execs = _buildLooprExecs(
            expectedPosition,
            address(0),
            marginAmount,
            totalDeposit,
            flashLoanAmount
        );

        (address sca, address position, address validator) = _callDeploy(
            aaveV3StrategyId,
            0,
            IERC20(address(0)),
            marginAmount,
            execs
        );

        assertEq(sca, expectedSCA, "SCA address matches predicted");
        assertEq(position, expectedPosition, "Position address matches predicted");
        _assertCommon(sca, validator, position, WETH);
        _assertLooprPosition(position, totalDeposit);

        emit log_named_string("=== DEPLOY: LOOPR (AAVE V3) ===", "");
        emit log_named_address("SCA              ", sca);
        emit log_named_address("Position         ", position);
        emit log_named_uint("Margin (WETH)    ", marginAmount);
        emit log_named_uint("Flash loan       ", flashLoanAmount);
        emit log_named_uint("Total deposit    ", totalDeposit);
        emit log_named_uint("Deposited amount ", AaveV3BorrowStrategy(payable(position)).depositedAmount());
        emit log_named_uint("Borrowed amount  ", AaveV3BorrowStrategy(payable(position)).borrowedAmount());
    }

    /// @notice deployAndOpen() — full Loopr flow handled internally by the contract
    function test_deployAndOpen() external {
        uint256 marginAmount = 2.5e18; // 2.5 WETH
        uint256 flashLoanAmount = _flashLoanAmount(marginAmount, 1.5e18);
        uint256 totalDeposit = marginAmount + flashLoanAmount;
        uint256 borrowAmount = _borrowAmount(flashLoanAmount);

        LooprFactory.LooprParams memory params = LooprFactory.LooprParams({
            owner: alice,
            scaSalt: bytes32(0),
            positionSalt: 0,
            flashLoanAmount: flashLoanAmount,
            marginAmount: marginAmount,
            modules: _singleModule(address(fleExecutor)),
            strategyId: aaveV3StrategyId,
            fleExecutor: address(fleExecutor),
            zapInParams: SwapParams({
                executorIndex: 0,
                tokenIn: WETH,
                tokenOut: WETH,
                amountIn: flashLoanAmount,
                receiver: address(0),
                callData: ""
            }),
            zapOutParams: SwapParams({
                executorIndex: 0,
                tokenIn: USDC,
                tokenOut: WETH,
                amountIn: borrowAmount,
                receiver: address(fleExecutor),
                callData: abi.encodeCall(
                    ISwapper.swapExactInput,
                    (address(USDC), address(WETH), borrowAmount, 0, address(fleExecutor))
                )
            }),
            positionParams: abi.encode(abi.encode(WETH), abi.encode(USDC, uint8(0))),
            pushParams: abi.encode(totalDeposit, borrowAmount)
        });

        vm.startPrank(alice);
        deal(address(WETH), alice, marginAmount);
        WETH.approve(address(factory), marginAmount);
        (address sca, address validator, address position) = factory.deployAndOpen(params);
        vm.stopPrank();

        _assertCommon(sca, validator, position, WETH);
        _assertLooprPosition(position, totalDeposit);
        assertGt(WETH.balanceOf(alice), 0, "Alice received excess from flash loan repayment");
    }

    // =====================================================================
    // Internal — shared helpers
    // =====================================================================

    /// @dev Build DeployParams, approve tokens, and call factory.deployAndCall()
    function _callDeploy(
        uint256 strategyId,
        uint256 positionSalt,
        IERC20 token,
        uint256 amount,
        KernelExecution[] memory execs
    ) internal returns (address sca, address position, address validator) {
        LooprFactory.DeployParams memory params = LooprFactory.DeployParams({
            accountSalt: bytes32(0),
            owner: alice,
            marginToken: address(token),
            marginAmount: address(token) == address(0) ? 0 : amount,
            strategyId: strategyId,
            positionSalt: positionSalt,
            modules: _singleModule(address(fleExecutor)),
            executions: execs
        });

        uint256 _value = 0;
        vm.startPrank(alice);
        if (address(token) == address(0)) {
            _value = amount;
        } else {
            token.approve(address(factory), amount);
        }
        (sca, position, validator) = factory.deployAndCall{value: _value}(params);
        vm.stopPrank();
    }

    /// @dev Shared assertions for any deployment path
    function _assertCommon(address sca, address validator, address position, IERC20 depositToken) internal {
        assertGt(sca.code.length, 0, "SCA has code");
        assertGt(position.code.length, 0, "Position has code");
        assertTrue(IStrategy(position).isOpen(), "Position is open");
        assertEq(OwnableUpgradeable(position).owner(), sca, "Position owner is SCA");

        // Position registered in registry
        address[] memory positions = positionRegistry.positionsOf(sca);
        assertEq(positions.length, 1, "SCA has 1 position");
        assertEq(positions[0], position, "Position registered to SCA");

        // Alice's deposit tokens transferred
        assertApproxEqAbs(depositToken.balanceOf(alice), 0, 0.0015e18, "Alice deposit token balance is near to 0");

        // Alice is SCA owner via validator
        assertEq(IECDSAValidator(validator).ecdsaValidatorStorage(sca), alice, "Alice is SCA owner");

        // Alice can operate her SCA
        deal(address(USDC), sca, 100e6);
        address recipient = makeAddr("recipient");
        vm.prank(alice);
        IERC7579Account(sca).execute(
            ExecLib.encodeSimpleSingle(),
            ExecLib.encodeSingle(address(USDC), 0, abi.encodeWithSelector(IERC20.transfer.selector, recipient, 50e6))
        );
        assertEq(USDC.balanceOf(recipient), 50e6, "Alice can execute transfers via SCA");

        // Factory CANNOT operate the SCA anymore
        vm.expectRevert();
        IERC7579Account(sca).execute(ExecLib.encodeSimpleSingle(), ExecLib.encodeSingle(address(0xBEEF), 0, ""));
    }

    /// @dev Assertions specific to Loopr (AaveV3Borrow) positions
    function _assertLooprPosition(address position, uint256 totalDeposit) internal view {
        assertApproxEqRel(
            AaveV3BorrowStrategy(payable(position)).depositedAmount(),
            totalDeposit,
            0.005e18,
            "Position deposited approx equals total deposit"
        );
        assertGt(AaveV3BorrowStrategy(payable(position)).borrowedAmount(), 0, "Position has borrowed");
    }

    // =====================================================================
    // Internal — exec builders
    // =====================================================================

    /// @dev Build execs for simple (Synth) deploy: just position.open()
    function _buildSimpleExecs(
        address position_,
        uint256 depositAmount_
    ) internal pure returns (KernelExecution[] memory) {
        bytes memory positionParams = abi.encode(
            abi.encode(address(MainnetAddresses.vaUSDC)),
            abi.encode(MainnetAddresses.msUSD)
        );
        bytes memory pushParams = abi.encode(depositAmount_, 2e18, 0);

        KernelExecution[] memory execs = new KernelExecution[](1);
        execs[0] = KernelExecution({
            target: position_,
            value: 0,
            callData: abi.encodeWithSelector(IStrategy.open.selector, positionParams, pushParams)
        });
        return execs;
    }

    /// @dev Build execs for Loopr deploy: just the flash-loan-executor call
    function _buildLooprExecs(
        address position_,
        address marginToken_,
        uint256 marginAmount,
        uint256 totalDeposit,
        uint256 flashLoanAmount
    ) internal view returns (KernelExecution[] memory) {
        uint256 borrowAmount = _borrowAmount(flashLoanAmount);
        bytes memory fleCallData;

        if (marginToken_ == address(0)) {
            fleCallData = _buildFleCallData_withEthZapIn(
                position_,
                marginAmount,
                totalDeposit,
                borrowAmount,
                flashLoanAmount
            );
        } else {
            fleCallData = _buildFleCallData(position_, totalDeposit, borrowAmount, flashLoanAmount);
        }

        KernelExecution[] memory execs = new KernelExecution[](1);
        execs[0] = KernelExecution({target: address(fleExecutor), value: 0, callData: fleCallData});
        return execs;
    }

    /// @dev Build the FlashLoanExecutor.start() calldata
    function _buildFleCallData(
        address position_,
        uint256 totalDeposit_,
        uint256 borrowAmount_,
        uint256 flashLoanAmount_
    ) internal view returns (bytes memory) {
        bytes memory positionParams = abi.encode(abi.encode(WETH), abi.encode(USDC, uint8(0)));
        bytes memory pushParams = abi.encode(totalDeposit_, borrowAmount_);

        KernelExecution[] memory fleExecutions = new KernelExecution[](2);
        fleExecutions[0] = KernelExecution({
            target: position_,
            value: 0,
            callData: abi.encodeWithSignature("open(bytes,bytes)", positionParams, pushParams)
        });
        fleExecutions[1] = KernelExecution({
            target: position_,
            value: 0,
            callData: abi.encodeWithSignature(
                "transferOut(address,address,uint256,(uint8,address,address,uint256,address,bytes))",
                USDC,
                address(fleExecutor),
                borrowAmount_,
                SwapParams({
                    executorIndex: 0,
                    tokenIn: USDC,
                    tokenOut: WETH,
                    amountIn: borrowAmount_,
                    receiver: address(fleExecutor),
                    callData: abi.encodeCall(
                        ISwapper.swapExactInput,
                        (address(USDC), address(WETH), borrowAmount_, 0, address(fleExecutor))
                    )
                })
            )
        });

        SwapParams memory zapInParams = SwapParams({
            executorIndex: 0,
            tokenIn: IERC20(address(0)),
            tokenOut: IERC20(address(0)),
            amountIn: 0,
            receiver: address(0),
            callData: ""
        });

        return
            abi.encodeCall(
                FlashLoanExecutor.start,
                (WETH, flashLoanAmount_, position_, zapInParams, fleExecutions, alice)
            );
    }

    function _buildFleCallData_withEthZapIn(
        address position_,
        uint256 marginAmount_,
        uint256 totalDeposit_,
        uint256 borrowAmount_,
        uint256 flashLoanAmount_
    ) internal view returns (bytes memory) {
        bytes memory positionParams = abi.encode(abi.encode(WETH), abi.encode(USDC, uint8(0)));
        bytes memory pushParams = abi.encode(totalDeposit_, borrowAmount_);

        KernelExecution[] memory fleExecutions = new KernelExecution[](4);
        fleExecutions[0] = KernelExecution({
            target: address(WETH),
            value: marginAmount_,
            callData: abi.encodeWithSignature("deposit(uint256)")
        });
        fleExecutions[1] = KernelExecution({
            target: address(WETH),
            value: 0,
            callData: abi.encodeWithSignature("transfer(address,uint256)", position_, marginAmount_)
        });
        fleExecutions[2] = KernelExecution({
            target: position_,
            value: 0,
            callData: abi.encodeWithSignature("open(bytes,bytes)", positionParams, pushParams)
        });
        fleExecutions[3] = KernelExecution({
            target: position_,
            value: 0,
            callData: abi.encodeWithSignature(
                "transferOut(address,address,uint256,(uint8,address,address,uint256,address,bytes))",
                USDC,
                address(fleExecutor),
                borrowAmount_,
                SwapParams({
                    executorIndex: 0,
                    tokenIn: USDC,
                    tokenOut: WETH,
                    amountIn: borrowAmount_,
                    receiver: address(fleExecutor),
                    callData: abi.encodeCall(
                        ISwapper.swapExactInput,
                        (address(USDC), address(WETH), borrowAmount_, 0, address(fleExecutor))
                    )
                })
            )
        });

        SwapParams memory zapInParams = SwapParams({
            executorIndex: 0,
            tokenIn: IERC20(address(0)),
            tokenOut: IERC20(address(0)),
            amountIn: 0,
            receiver: address(0),
            callData: ""
        });

        return
            abi.encodeCall(
                FlashLoanExecutor.start,
                (WETH, flashLoanAmount_, position_, zapInParams, fleExecutions, alice)
            );
    }

    // =====================================================================
    // Internal — computation helpers
    // =====================================================================

    function _flashLoanAmount(uint256 marginAmount, uint256 leverageX) internal pure returns (uint256) {
        return ((leverageX - 1e18) * marginAmount) / 1e18;
    }

    function _borrowAmount(uint256 flashLoanAmount) internal view returns (uint256) {
        uint256 repayAmount = (fleExecutor.getRepayAmount(address(WETH), flashLoanAmount) * 1.001e18) / 1e18;
        return MainnetAddresses.MASTER_ORACLE.quote(address(WETH), address(USDC), repayAmount);
    }

    function _singleModule(address module) internal pure returns (address[] memory modules) {
        modules = new address[](1);
        modules[0] = module;
    }

    // =====================================================================
    // Private — infrastructure deployment
    // =====================================================================

    function _deployInfra() private {
        // SwapperMock (uses oracle for fair pricing)
        SwapperMock swapper = new SwapperMock(MainnetAddresses.MASTER_ORACLE);
        deal(address(USDC), address(swapper), 10_000_000e6);
        deal(address(WETH), address(swapper), 1_000e18);

        // SwapAggregator with SwapperMock as first executor
        SwapAggregator swapAggregator = new SwapAggregator(
            address(swapper),
            address(0),
            address(0),
            address(0),
            address(0)
        );

        // PositionRegistry (shared by both strategies)
        ERC1967Proxy positionRegistryProxy = new ERC1967Proxy{salt: bytes32(0)}(
            address(new PositionRegistry()),
            abi.encodeWithSelector(PositionRegistry.initialize.selector, address(this), address(0xFEE))
        );
        positionRegistry = PositionRegistry(address(positionRegistryProxy));
        positionRegistry.updateSwapAggregator(swapAggregator);

        // ZeroedFeePolicy (shared)
        ZeroedFeePolicy zeroedFeePolicy = new ZeroedFeePolicy();
        vm.store(address(zeroedFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));
        zeroedFeePolicy.initialize();

        // Flash Lenders
        FlashLoanExecutor.FlashLender[] memory lenders = MainnetTestHelper.prepareFlashLenders();
        fleExecutor = new FlashLoanERC7579Executor(swapAggregator, lenders);

        // Strategy 1: AaveV3BorrowStrategy (Loopr)
        AaveV3 aaveV3 = new AaveV3(MainnetAddresses.AAVE_V3_POOL_ADDRESS_PROVIDER);
        aaveV3StrategyId = positionRegistry.addStrategy(
            address(new AaveV3BorrowStrategy(aaveV3)),
            address(zeroedFeePolicy)
        );

        // Strategy 2: SynthStrategy (Simple)
        Synth synthModule = new Synth(MainnetAddresses.SYNTH_POOL);
        synthStrategyId = positionRegistry.addStrategy(
            address(new SynthStrategy(synthModule)),
            address(zeroedFeePolicy)
        );
    }
}
