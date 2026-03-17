// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {CallOrderERC7579Executor, CallOrderExecutor, AdvancedTransactionExecutor} from "src/executors/advanced-transactions/CallOrderERC7579Executor.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {Synth} from "src/components/Synth.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {IDebtToken} from "src/interfaces/external/ISynth.sol";
import {SynthStrategy, Strategy} from "src/strategies/SynthStrategy.sol";
import {IFeePolicy} from "src/interfaces/IFeePolicy.sol";
import {ZeroedFeePolicy} from "src/fees/ZeroedFeePolicy.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {Addresses} from "test/foundry/helpers/Addresses.sol";
import {MainnetAddresses} from "test/foundry/helpers/MainnetAddresses.sol";
import {IUniswapV2Router} from "src/interfaces/external/IUniswapV2.sol";
import {KernelHelper} from "test/foundry/helpers/KernelHelper.sol";
import {Execution} from "kernel/types/Structs.sol";

interface IDefaultOracle {
    function updateDefaultStalePeriod(uint256 stalePeriod_) external;

    function updateCustomStalePeriod(address token_, uint256 stalePeriod_) external;
}

contract CallOrderExecutor_Test is Test {
    using MessageHashUtils for bytes32;
    using SafeCast for uint256;

    IDefaultOracle constant DEFAULT_ORACLE = IDefaultOracle(0x0C102819074dA01f30360676F36b86c8be68A3E7);
    address constant ORACLE_GOVERNOR = 0x9520b477Aa81180E6DdC006Fc09Fb6d3eb4e807A;

    KernelHelper kernelHelper;

    CallOrderERC7579Executor executor;
    PositionRegistry positionRegistry;
    IFeePolicy zeroedFeePolicy;
    SynthStrategy strategy;
    SynthStrategy position;
    MasterOracleMock oracle;

    address caller = address(0x123456);
    address feeCollector = address(0x9999);

    address alice;
    uint256 alicePk;
    address smartAccount;

    uint256 constant DEPOSIT_AMOUNT = 1_000e18;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        kernelHelper = new KernelHelper();

        executor = new CallOrderERC7579Executor(address(this));

        (alice, alicePk) = makeAddrAndKey("alice");

        //
        // Create smart account and install executor module
        //
        bytes memory _initData = kernelHelper.buildInitData(alice);
        smartAccount = Addresses.KERNEL_FACTORY.createAccount(_initData, 0);
        kernelHelper.installModule(alice, alicePk, address(executor));

        //
        // Create Synth position
        //
        PositionRegistry positionRegistryImpl = new PositionRegistry();
        ERC1967Proxy positionRegistryProxy = new ERC1967Proxy{salt: bytes32(0)}(
            address(positionRegistryImpl),
            abi.encodeWithSelector(PositionRegistry.initialize.selector, address(this), feeCollector)
        );

        positionRegistry = PositionRegistry(address(positionRegistryProxy));

        Synth synthModule = new Synth(MainnetAddresses.SYNTH_POOL);
        strategy = new SynthStrategy(synthModule);

        vm.startPrank(ORACLE_GOVERNOR);
        DEFAULT_ORACLE.updateDefaultStalePeriod(type(uint256).max);
        DEFAULT_ORACLE.updateCustomStalePeriod(address(MainnetAddresses.USDC), type(uint256).max);
        vm.stopPrank();

        zeroedFeePolicy = new ZeroedFeePolicy();
        uint256 strategyId = positionRegistry.addStrategy(address(strategy), address(zeroedFeePolicy));

        position = SynthStrategy(positionRegistry.deployPosition(smartAccount, strategyId, 0));

        deal(address(MainnetAddresses.vaUSDC), smartAccount, DEPOSIT_AMOUNT);

        vm.startPrank(smartAccount);
        MainnetAddresses.vaUSDC.transfer((address(position)), DEPOSIT_AMOUNT);
        bytes memory _positionParams = abi.encode(
            abi.encode(address(MainnetAddresses.vaUSDC)),
            abi.encode(MainnetAddresses.msUSD)
        );
        bytes memory _pushParams = abi.encode(DEPOSIT_AMOUNT, 2e18, 0);
        position.open(_positionParams, _pushParams);
        vm.stopPrank();
    }

    function test_simpleSwapOrder() public {
        uint256 _incentive = 50e18;
        uint256 _amountIn = 1_000e18;
        uint256 _amountOutMin = 940e6; // low liq. pool

        deal(address(MainnetAddresses.DAI), smartAccount, _amountIn + _incentive);

        address[] memory _path = new address[](2);
        _path[0] = address(MainnetAddresses.DAI);
        _path[1] = address(MainnetAddresses.USDT);

        Execution[] memory _executions = new Execution[](2);

        _executions[0] = Execution(
            address(MainnetAddresses.DAI),
            0,
            abi.encodeWithSelector(IERC20.approve.selector, MainnetAddresses.UNISWAP_V2_ROUTER, _amountIn)
        );

        _executions[1] = Execution(
            MainnetAddresses.UNISWAP_V2_ROUTER,
            0,
            abi.encodeWithSelector(
                IUniswapV2Router.swapExactTokensForTokens.selector,
                _amountIn,
                _amountOutMin,
                _path,
                address(smartAccount),
                block.timestamp + 10_000
            )
        );

        CallOrderExecutor.AdditionalData memory _data = CallOrderExecutor.AdditionalData({executions: _executions});

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive({token: MainnetAddresses.DAI, amount: _incentive}),
            additionalData: abi.encode(_data),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new CallOrderExecutor.ReturnCondition[](0)
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new CallOrderExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();

        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.prank(caller);
        executor.fill(_order, bytes(""));

        assertEq(MainnetAddresses.DAI.balanceOf(smartAccount), 0);
        assertGe(MainnetAddresses.USDT.balanceOf(smartAccount), _amountOutMin);
        assertGe(MainnetAddresses.DAI.balanceOf(caller), _incentive);
    }

    function test_ethTransfer() public {
        uint256 _amountIn = 1e18;
        uint256 _incentive = 0.1e18;

        deal(smartAccount, _amountIn + _incentive);

        Execution[] memory _executions = new Execution[](1);

        _executions[0] = Execution(alice, _amountIn, bytes(""));

        CallOrderExecutor.AdditionalData memory _data = CallOrderExecutor.AdditionalData({executions: _executions});

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive({
                token: IERC20(MainnetAddresses.NATIVE_TOKEN),
                amount: _incentive
            }),
            additionalData: abi.encode(_data),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0),
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();

        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.prank(caller);
        uint256 _aliceBalanceBefore = alice.balance;
        uint256 _callerBalanceBefore = caller.balance;
        executor.fill(_order, bytes(""));
        uint256 _aliceBalanceAfter = alice.balance;
        uint256 _callerBalanceAfter = caller.balance;
        assertEq(_aliceBalanceAfter - _aliceBalanceBefore, _amountIn);
        assertGe(_callerBalanceAfter - _callerBalanceBefore, _incentive);
    }

    function test_recurring_order() public {
        uint256 _amountIn = 1e18;
        uint256 _incentive = 0.1e18;

        deal(smartAccount, 3 * (_amountIn + _incentive));

        Execution[] memory _executions = new Execution[](1);

        _executions[0] = Execution(alice, _amountIn, bytes(""));

        CallOrderExecutor.AdditionalData memory _data = CallOrderExecutor.AdditionalData({executions: _executions});
        uint256 _start = block.timestamp - 100;
        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: uint48(_start),
            rounds: 2,
            roundDuration: 600,
            incentive: AdvancedTransactionExecutor.Incentive({
                token: IERC20(MainnetAddresses.NATIVE_TOKEN),
                amount: _incentive
            }),
            additionalData: abi.encode(_data),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0),
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();

        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.startPrank(caller);
        // round 1
        executor.fill(_order, bytes(""));
        // expect OrderAlreadyFilled()
        vm.expectRevert(AdvancedTransactionExecutor.OrderAlreadyFilled.selector);
        executor.fill(_order, bytes(""));
        vm.warp(block.timestamp + 900);
        // round 2
        executor.fill(_order, bytes(""));
        uint256 validTo = _start + (2 * 600);
        vm.warp(validTo - 1);
        vm.expectRevert(AdvancedTransactionExecutor.OrderAlreadyFilled.selector);
        executor.fill(_order, bytes(""));

        vm.warp(validTo);
        // expect deadline has already passed
        vm.expectRevert(abi.encodeWithSelector(AdvancedTransactionExecutor.DeadlineHasAlreadyPassed.selector, validTo));
        // round 3. This should fail because only 2 rounds are allowed
        executor.fill(_order, bytes(""));
        vm.stopPrank();
    }

    function test_conditionalClosure() public {
        uint256 _maxLTV = 0.7e18; // Auto-close when LTV > 70%

        Execution[] memory _preHookExecutions = new Execution[](1);
        CallOrderExecutor.ReturnCondition[] memory _preHookConditions = new CallOrderExecutor.ReturnCondition[](1);
        Execution[] memory _executions = new Execution[](2);
        Execution[] memory _postHookExecutions = new Execution[](0);
        CallOrderExecutor.ReturnCondition[] memory _postHookConditions = new CallOrderExecutor.ReturnCondition[](0);

        {
            //
            // Check LTV (Pre-condition)
            //
            _preHookExecutions[0] = Execution(address(position), 0, abi.encodeWithSelector(SynthStrategy.ltv.selector));
            _preHookConditions[0] = AdvancedTransactionExecutor.ReturnCondition({
                operator: AdvancedTransactionExecutor.Operator.GT,
                expected: abi.encode(_maxLTV)
            });

            //
            // Close position
            //

            // when
            IDebtToken _debtToken = MainnetAddresses.SYNTH_POOL.debtTokenOf(MainnetAddresses.msUSD);
            (uint256 _repayAmount, ) = _debtToken.quoteRepayIn(_debtToken.balanceOf(address(position)));
            uint256 _withdrawAmount = MainnetAddresses.SYNTH_POOL.masterOracle().quote(
                address(MainnetAddresses.msUSD),
                address(MainnetAddresses.vaUSDC),
                _repayAmount
            );
            bytes memory _pullParams = abi.encode(
                _withdrawAmount,
                type(uint256).max,
                0 // _repayAmountMin
            );

            _executions[0] = Execution(
                address(position),
                0,
                abi.encodeWithSignature("close(bytes,bytes)", abi.encode(bytes(""), bytes("")), _pullParams)
            );

            //
            // Transfer out
            //
            _executions[1] = Execution(
                address(position),
                0,
                abi.encodeWithSignature("transferOut(address,uint256)", MainnetAddresses.vaUSDC, type(uint256).max)
            );
        }

        CallOrderExecutor.AdditionalData memory _data = CallOrderExecutor.AdditionalData({executions: _executions});

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive({token: IERC20(address(0)), amount: 0}),
            additionalData: abi.encode(_data),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: _preHookExecutions,
                conditions: _preHookConditions
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: _postHookExecutions,
                conditions: _postHookConditions
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();

        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        assertLe(position.ltv(), _maxLTV);

        vm.prank(caller);
        vm.expectRevert(
            abi.encodeWithSelector(
                AdvancedTransactionExecutor.ReturnConditionFailed.selector,
                abi.encode(position.ltv()),
                AdvancedTransactionExecutor.Operator.GT,
                abi.encode(_maxLTV)
            )
        );
        executor.fill(_order, bytes(""));

        vm.mockCall(address(position), abi.encodeWithSignature("ltv()"), abi.encode(0.8e18));
        assertGt(position.ltv(), _maxLTV);

        assertEq(position.isOpen(), true);

        vm.prank(caller);
        executor.fill(_order, bytes(""));

        assertEq(position.isOpen(), false);
    }

    function test_conditionalDeposit() public {
        uint256 _threshold = 0.80e18; // Deposit more when LTV > 80%
        uint256 _depositAmount = 500e18;
        deal(address(MainnetAddresses.vaUSDC), smartAccount, _depositAmount);

        Execution[] memory _preHookExecutions = new Execution[](1);
        AdvancedTransactionExecutor.ReturnCondition[]
            memory _preHookConditions = new AdvancedTransactionExecutor.ReturnCondition[](1);
        Execution[] memory _executions = new Execution[](2);
        Execution[] memory _postHookExecutions = new Execution[](0);
        CallOrderExecutor.ReturnCondition[] memory _postHookConditions = new CallOrderExecutor.ReturnCondition[](0);

        //
        // Check LTV (Pre-condition)
        //
        _preHookExecutions[0] = Execution(address(position), 0, abi.encodeWithSelector(SynthStrategy.ltv.selector));
        _preHookConditions[0] = AdvancedTransactionExecutor.ReturnCondition({
            operator: AdvancedTransactionExecutor.Operator.GT,
            expected: abi.encode(_threshold)
        });

        //
        // Transfer `depositAmount` to the position
        //
        _executions[0] = Execution(
            address(MainnetAddresses.vaUSDC),
            0,
            abi.encodeWithSelector(IERC20.transfer.selector, position, _depositAmount)
        );

        //
        // Deposit more if LTV reaches threshold
        //
        _executions[1] = Execution(
            address(position),
            0,
            abi.encodeWithSelector(SynthStrategy.deposit.selector, abi.encode(_depositAmount))
        );

        CallOrderExecutor.AdditionalData memory _data = CallOrderExecutor.AdditionalData({executions: _executions});

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive({token: IERC20(address(0)), amount: 0}),
            additionalData: abi.encode(_data),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: _preHookExecutions,
                conditions: _preHookConditions
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: _postHookExecutions,
                conditions: _postHookConditions
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();

        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        assertLe(position.ltv(), _threshold);

        // LTV didn't reach threshold yet
        vm.prank(caller);
        vm.expectRevert(
            abi.encodeWithSelector(
                AdvancedTransactionExecutor.ReturnConditionFailed.selector,
                abi.encode(position.ltv()),
                AdvancedTransactionExecutor.Operator.GT,
                abi.encode(_threshold)
            )
        );
        executor.fill(_order, bytes(""));

        // LTV did reach threshold
        vm.mockCall(address(position), abi.encodeWithSignature("ltv()"), abi.encode(0.85e18));
        assertGt(position.ltv(), _threshold);

        // Fill order
        vm.prank(caller);
        executor.fill(_order, bytes(""));

        // LTV back to a lower LTV
        vm.clearMockedCalls();
        assertLe(position.ltv(), _threshold);
    }

    function test_conditionalRepayment() public {
        uint256 _threshold = 0.80e18; // Repay debt when LTV > 80%
        uint256 _repayAmount = 50e18;
        deal(address(MainnetAddresses.msUSD), smartAccount, _repayAmount);

        Execution[] memory _preHookExecutions = new Execution[](1);
        AdvancedTransactionExecutor.ReturnCondition[]
            memory _preHookConditions = new AdvancedTransactionExecutor.ReturnCondition[](1);
        Execution[] memory _executions = new Execution[](2);
        Execution[] memory _postHookExecutions = new Execution[](0);
        CallOrderExecutor.ReturnCondition[] memory _postHookConditions = new CallOrderExecutor.ReturnCondition[](0);

        //
        // Check LTV (Pre-condition)
        //
        _preHookExecutions[0] = Execution(address(position), 0, abi.encodeWithSelector(SynthStrategy.ltv.selector));
        _preHookConditions[0] = AdvancedTransactionExecutor.ReturnCondition({
            operator: AdvancedTransactionExecutor.Operator.GT,
            expected: abi.encode(_threshold)
        });

        //
        // Transfer `_repayAmount` to the position
        //
        _executions[0] = Execution(
            address(MainnetAddresses.msUSD),
            0,
            abi.encodeWithSelector(IERC20.transfer.selector, position, _repayAmount)
        );

        //
        // Repay if LTV reaches threshold
        //
        _executions[1] = Execution(
            address(position),
            0,
            abi.encodeWithSelector(SynthStrategy.repay.selector, abi.encode(_repayAmount))
        );

        CallOrderExecutor.AdditionalData memory _data = CallOrderExecutor.AdditionalData({executions: _executions});

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive({token: IERC20(address(0)), amount: 0}),
            additionalData: abi.encode(_data),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: _preHookExecutions,
                conditions: _preHookConditions
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: _postHookExecutions,
                conditions: _postHookConditions
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();

        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        assertLe(position.ltv(), _threshold);

        // LTV didn't reach threshold yet
        vm.prank(caller);
        vm.expectRevert(
            abi.encodeWithSelector(
                AdvancedTransactionExecutor.ReturnConditionFailed.selector,
                abi.encode(position.ltv()),
                AdvancedTransactionExecutor.Operator.GT,
                abi.encode(_threshold)
            )
        );
        executor.fill(_order, bytes(""));

        // LTV did reach threshold
        vm.mockCall(address(position), abi.encodeWithSignature("ltv()"), abi.encode(0.85e18));
        assertGt(position.ltv(), _threshold);

        // Fill order
        vm.prank(caller);
        executor.fill(_order, bytes(""));

        // LTV back to a lower LTV
        vm.clearMockedCalls();
        assertLe(position.ltv(), _threshold);
    }

    function test_recurringConditionalDeposit() public {
        uint256 _ltvThreshold = 0.80e18; // 80%
        uint256 _depositAmount = 500e18;
        deal(address(MainnetAddresses.vaUSDC), smartAccount, _depositAmount * 2);

        Execution[] memory _preHookExecutions = new Execution[](1);
        AdvancedTransactionExecutor.ReturnCondition[]
            memory _preHookConditions = new AdvancedTransactionExecutor.ReturnCondition[](1);
        Execution[] memory _executions = new Execution[](2);
        Execution[] memory _postHookExecutions = new Execution[](0);
        CallOrderExecutor.ReturnCondition[] memory _postHookConditions = new CallOrderExecutor.ReturnCondition[](0);

        //
        // Check LTV (Pre-condition)
        //
        _preHookExecutions[0] = Execution(address(position), 0, abi.encodeWithSelector(SynthStrategy.ltv.selector));
        _preHookConditions[0] = AdvancedTransactionExecutor.ReturnCondition({
            operator: AdvancedTransactionExecutor.Operator.GT,
            expected: abi.encode(_ltvThreshold)
        });

        //
        // Transfer `depositAmount` to the position
        //
        _executions[0] = Execution(
            address(MainnetAddresses.vaUSDC),
            0,
            abi.encodeWithSelector(IERC20.transfer.selector, position, _depositAmount)
        );

        //
        // Deposit more if LTV reaches threshold
        //
        _executions[1] = Execution(
            address(position),
            0,
            abi.encodeWithSelector(SynthStrategy.deposit.selector, abi.encode(_depositAmount))
        );

        CallOrderExecutor.AdditionalData memory _data = CallOrderExecutor.AdditionalData({executions: _executions});

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: (block.timestamp + 30 days).toUint48(),
            rounds: 3,
            roundDuration: 30 days,
            incentive: AdvancedTransactionExecutor.Incentive({token: IERC20(address(0)), amount: 0}),
            additionalData: abi.encode(_data),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: _preHookExecutions,
                conditions: _preHookConditions
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: _postHookExecutions,
                conditions: _postHookConditions
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();

        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        // Didn't reach the 1st round
        vm.prank(caller);
        vm.expectRevert(abi.encodeWithSelector(AdvancedTransactionExecutor.TooEarlyToFill.selector));
        executor.fill(_order, bytes(""));

        vm.warp(block.timestamp + 31 days);

        // LTV didn't reach threshold yet
        assertLe(position.ltv(), _ltvThreshold);
        vm.prank(caller);
        vm.expectRevert(
            abi.encodeWithSelector(
                AdvancedTransactionExecutor.ReturnConditionFailed.selector,
                abi.encode(position.ltv()),
                AdvancedTransactionExecutor.Operator.GT,
                abi.encode(_ltvThreshold)
            )
        );
        executor.fill(_order, bytes(""));

        // LTV did reach threshold
        vm.mockCall(address(position), abi.encodeWithSignature("ltv()"), abi.encode(0.85e18));
        assertGt(position.ltv(), _ltvThreshold);

        // Fill order
        vm.prank(caller);
        executor.fill(_order, bytes(""));

        // LTV back to a lower LTV
        vm.clearMockedCalls();
        assertLe(position.ltv(), _ltvThreshold);

        // Didn't reach the 2nd round
        vm.expectRevert(abi.encodeWithSelector(AdvancedTransactionExecutor.OrderAlreadyFilled.selector));
        executor.fill(_order, bytes(""));

        vm.warp(block.timestamp + 31 days);

        // Execute 2nd round
        vm.mockCall(address(position), abi.encodeWithSignature("ltv()"), abi.encode(0.85e18));
        vm.prank(caller);
        executor.fill(_order, bytes(""));
        vm.clearMockedCalls();
        assertLe(position.ltv(), _ltvThreshold);
    }

    function test_return_condition_with_complex_types() public {
        // Create a mock contract that returns complex data types
        MockComplexReturns mockReturns = new MockComplexReturns();

        // Test data for a string return type
        string memory expectedString = "expected string value";
        string memory differentString = "different string value";

        Execution[] memory _executions = new Execution[](1);

        _executions[0] = Execution(
            address(MainnetAddresses.DAI),
            0,
            abi.encodeWithSelector(IERC20.approve.selector, MainnetAddresses.UNISWAP_V2_ROUTER, 0)
        );
        CallOrderExecutor.AdditionalData memory _data = CallOrderExecutor.AdditionalData({executions: _executions});
        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive({token: IERC20(address(0)), amount: 0}),
            additionalData: abi.encode(_data),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0),
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0),
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });
        // SCENARIO 1: String comparison with EQ (should succeed)
        {
            AdvancedTransactionExecutor.ReturnCondition[]
                memory _conditions = new AdvancedTransactionExecutor.ReturnCondition[](1);

            _executions[0] = Execution(
                address(mockReturns),
                0,
                abi.encodeWithSelector(MockComplexReturns.returnString.selector, expectedString)
            );

            _conditions[0] = AdvancedTransactionExecutor.ReturnCondition({
                operator: AdvancedTransactionExecutor.Operator.EQ,
                expected: abi.encode(expectedString)
            });
            _order.nonce = 1;
            _order.beforeFill = AdvancedTransactionExecutor.Hook({executions: _executions, conditions: _conditions});

            bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
            _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

            vm.prank(caller);
            // Should succeed - strings match
            executor.fill(_order, bytes(""));
        }

        // SCENARIO 2: String comparison with EQ (should fail)
        {
            AdvancedTransactionExecutor.ReturnCondition[]
                memory _conditions = new AdvancedTransactionExecutor.ReturnCondition[](1);

            _executions[0] = Execution(
                address(mockReturns),
                0,
                abi.encodeWithSelector(MockComplexReturns.returnString.selector, expectedString)
            );

            _conditions[0] = AdvancedTransactionExecutor.ReturnCondition({
                operator: AdvancedTransactionExecutor.Operator.EQ,
                expected: abi.encode(differentString)
            });

            _order.nonce = 1;
            _order.beforeFill = AdvancedTransactionExecutor.Hook({executions: _executions, conditions: _conditions});

            bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
            _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

            vm.prank(caller);
            // Should fail - strings don't match
            vm.expectRevert(
                abi.encodeWithSelector(
                    AdvancedTransactionExecutor.ReturnConditionFailed.selector,
                    abi.encode(expectedString),
                    AdvancedTransactionExecutor.Operator.EQ,
                    abi.encode(differentString)
                )
            );
            executor.fill(_order, bytes(""));
        }

        // SCENARIO 3: Struct comparison with NE (should succeed)
        {
            // Create test struct data
            MockComplexReturns.TestStruct memory testStruct = MockComplexReturns.TestStruct({
                id: 123,
                name: "test struct",
                active: true,
                balance: 1000
            });

            MockComplexReturns.TestStruct memory differentStruct = MockComplexReturns.TestStruct({
                id: 456,
                name: "different struct",
                active: false,
                balance: 2000
            });

            AdvancedTransactionExecutor.ReturnCondition[]
                memory _conditions = new AdvancedTransactionExecutor.ReturnCondition[](1);

            _executions[0] = Execution(
                address(mockReturns),
                0,
                abi.encodeWithSelector(MockComplexReturns.returnStruct.selector, testStruct)
            );

            _conditions[0] = AdvancedTransactionExecutor.ReturnCondition({
                operator: AdvancedTransactionExecutor.Operator.NE,
                expected: abi.encode(differentStruct)
            });

            _order.nonce = 3;
            _order.beforeFill = AdvancedTransactionExecutor.Hook({executions: _executions, conditions: _conditions});

            bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
            _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

            vm.prank(caller);
            // Should succeed - structs are different (NE condition)
            executor.fill(_order, bytes(""));
        }

        // SCENARIO 4: Struct comparison with NE (should fail)
        {
            // Create identical struct instances
            MockComplexReturns.TestStruct memory testStruct = MockComplexReturns.TestStruct({
                id: 123,
                name: "test struct",
                active: true,
                balance: 1000
            });

            MockComplexReturns.TestStruct memory sameStruct = MockComplexReturns.TestStruct({
                id: 123,
                name: "test struct",
                active: true,
                balance: 1000
            });

            AdvancedTransactionExecutor.ReturnCondition[]
                memory _conditions = new AdvancedTransactionExecutor.ReturnCondition[](1);

            _executions[0] = Execution(
                address(mockReturns),
                0,
                abi.encodeWithSelector(MockComplexReturns.returnStruct.selector, testStruct)
            );

            _conditions[0] = AdvancedTransactionExecutor.ReturnCondition({
                operator: AdvancedTransactionExecutor.Operator.NE,
                expected: abi.encode(sameStruct)
            });

            _order.nonce = 4;
            _order.beforeFill = AdvancedTransactionExecutor.Hook({executions: _executions, conditions: _conditions});
            bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
            _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

            vm.prank(caller);
            // Should fail - structs are identical (NE condition failing)
            vm.expectRevert(
                abi.encodeWithSelector(
                    AdvancedTransactionExecutor.ReturnConditionFailed.selector,
                    abi.encode(testStruct),
                    AdvancedTransactionExecutor.Operator.NE,
                    abi.encode(sameStruct)
                )
            );
            executor.fill(_order, bytes(""));
        }

        // SCENARIO 5: Mixed array comparison with EQ
        {
            uint256[] memory array1 = new uint256[](3);
            array1[0] = 1;
            array1[1] = 2;
            array1[2] = 3;

            AdvancedTransactionExecutor.ReturnCondition[]
                memory _conditions = new AdvancedTransactionExecutor.ReturnCondition[](1);

            _executions[0] = Execution(
                address(mockReturns),
                0,
                abi.encodeWithSelector(MockComplexReturns.returnArray.selector, array1)
            );

            _conditions[0] = AdvancedTransactionExecutor.ReturnCondition({
                operator: AdvancedTransactionExecutor.Operator.EQ,
                expected: abi.encode(array1)
            });

            _order.nonce = 5;
            _order.beforeFill = AdvancedTransactionExecutor.Hook({executions: _executions, conditions: _conditions});

            bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
            _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

            vm.prank(caller);
            // Should succeed - arrays are identical
            executor.fill(_order, bytes(""));
        }
    }
}

// Mock contract to test complex return types
contract MockComplexReturns {
    struct TestStruct {
        uint256 id;
        string name;
        bool active;
        uint256 balance;
    }

    function returnString(string calldata str) external pure returns (string memory) {
        return str;
    }

    function returnStruct(TestStruct calldata data) external pure returns (TestStruct memory) {
        return data;
    }

    function returnArray(uint256[] calldata arr) external pure returns (uint256[] memory) {
        return arr;
    }

    function returnBytes(bytes calldata data) external pure returns (bytes memory) {
        return data;
    }
}
