// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {AdvancedTransactionExecutor} from "src/executors/advanced-transactions/AdvancedTransactionExecutor.sol";
import {SwapOrderERC7579Executor, SwapOrderExecutor} from "src/executors/advanced-transactions/SwapOrderERC7579Executor.sol";
import {CallOrderERC7579Executor, CallOrderExecutor} from "src/executors/advanced-transactions/CallOrderERC7579Executor.sol";
import {SimpleOrderFiller} from "src/samples/SimpleOrderFiller.sol";
import {KernelHelper} from "../helpers/KernelHelper.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {Addresses} from "../helpers/Addresses.sol";
import {MainnetAddresses} from "../helpers/MainnetAddresses.sol";
import {IWETH} from "src/interfaces/external/IWETH.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {Execution} from "kernel/types/Structs.sol";

contract SimpleOrderFiller_Test is Test {
    using MessageHashUtils for bytes32;
    using SafeCast for uint256;

    KernelHelper kernelHelper;
    MasterOracleMock oracle;
    ISwapper swapperMock;
    SwapOrderERC7579Executor swapOrderExecutor;
    CallOrderERC7579Executor callOrderExecutor;
    address alice;
    uint256 alicePk;
    address smartAccount;
    SimpleOrderFiller filler;
    address fillerEOA;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        kernelHelper = new KernelHelper();

        (alice, alicePk) = makeAddrAndKey("alice");
        fillerEOA = makeAddr("bot");

        oracle = new MasterOracleMock();
        swapperMock = new SwapperMock(oracle);

        oracle.updatePrice(address(MainnetAddresses.USDC), 1e18);
        oracle.updatePrice(address(MainnetAddresses.WETH), 2_000e18);
        deal(address(MainnetAddresses.USDC), address(swapperMock), 1_000_000e6);
        deal(address(MainnetAddresses.WETH), address(swapperMock), 1_000e18);

        swapOrderExecutor = new SwapOrderERC7579Executor(address(this));
        callOrderExecutor = new CallOrderERC7579Executor(address(this));

        filler = new SimpleOrderFiller(
            fillerEOA,
            swapOrderExecutor,
            callOrderExecutor,
            swapperMock,
            IWETH(address(MainnetAddresses.WETH))
        );

        //
        // Create smart account and install executor module
        //
        bytes memory _initData = kernelHelper.buildInitData(alice);
        smartAccount = Addresses.KERNEL_FACTORY.createAccount(_initData, 0);
        kernelHelper.installModule(alice, alicePk, address(swapOrderExecutor));
        kernelHelper.installModule(alice, alicePk, address(callOrderExecutor));
    }

    function test_swapOrder_fill() public {
        // given
        deal(address(MainnetAddresses.USDC), address(smartAccount), 2_010e6);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: 2000e6,
            tokenOut: MainnetAddresses.WETH,
            amountOutMin: 0.9e18
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(swapOrderExecutor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(MainnetAddresses.USDC, 10e6),
            additionalData: abi.encode(_additionalData),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = swapOrderExecutor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.prank(address(fillerEOA));
        filler.fill(SimpleOrderFiller.OrderType.SwapOrder, _order);

        // then
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), 0);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0.9e18);
        assertEq(fillerEOA.balance, 0.105e18);
    }

    function test_swapOrder_fill_withIncentives() public {
        // given
        deal(address(MainnetAddresses.USDC), address(smartAccount), 2_010e6);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: 2000e6,
            tokenOut: MainnetAddresses.WETH,
            amountOutMin: 0.9e18
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(swapOrderExecutor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(MainnetAddresses.USDC, 10e6),
            additionalData: abi.encode(_additionalData),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        uint256 _incentivesEth = oracle.quote(address(MainnetAddresses.USDC), address(MainnetAddresses.WETH), 10e6);

        bytes32 _orderHash = swapOrderExecutor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.prank(address(fillerEOA));
        filler.fill(SimpleOrderFiller.OrderType.SwapOrder, _order);

        // then
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), 0);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0.9e18);
        assertEq(fillerEOA.balance, _incentivesEth + 0.1e18);
    }

    function test_swapOrder_swapTokenForEth() public {
        // given
        deal(address(MainnetAddresses.USDC), address(smartAccount), 2_010e6);
        assertEq(address(smartAccount).balance, 0);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: 2_000e6,
            tokenOut: IERC20(MainnetAddresses.NATIVE_TOKEN),
            amountOutMin: 0.9e18
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(swapOrderExecutor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(MainnetAddresses.USDC, 10e6),
            additionalData: abi.encode(_additionalData),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        uint256 _incentivesEth = oracle.quote(address(MainnetAddresses.USDC), address(MainnetAddresses.WETH), 10e6);

        bytes32 _orderHash = swapOrderExecutor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.prank(address(fillerEOA));
        filler.fill(SimpleOrderFiller.OrderType.SwapOrder, _order);

        // then
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), 0);
        assertEq(address(smartAccount).balance, 0.9e18);
        assertEq(fillerEOA.balance, 0.1e18 + _incentivesEth);
    }

    function test_swapOrder_swapEthForToken() public {
        // given
        uint256 _amountIn = 1e18;
        uint256 _minAmountOut = 1_700e6;
        deal(address(smartAccount), _amountIn);
        deal(address(MainnetAddresses.USDC), address(smartAccount), 10e6);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: IERC20(MainnetAddresses.NATIVE_TOKEN),
            amountIn: _amountIn,
            tokenOut: MainnetAddresses.USDC,
            amountOutMin: _minAmountOut
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(swapOrderExecutor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(MainnetAddresses.USDC, 10e6),
            additionalData: abi.encode(_additionalData),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = swapOrderExecutor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.prank(address(fillerEOA));
        filler.fill(SimpleOrderFiller.OrderType.SwapOrder, _order);

        // then
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), _minAmountOut);
        assertEq(address(smartAccount).balance, 0);
        assertEq(address(fillerEOA).balance, 0.155e18);
    }

    function test_swapOrder_fillWithFee() public {
        // given
        address _feeCollector = address(123456);

        swapOrderExecutor.updateFee(AdvancedTransactionExecutor.FeeConfig({feeBps: 1_00, collector: _feeCollector}));
        deal(address(MainnetAddresses.USDC), address(smartAccount), 2_010e6);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: 2_000e6,
            tokenOut: MainnetAddresses.WETH,
            amountOutMin: 0.9e18
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(swapOrderExecutor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(MainnetAddresses.USDC, 10e6),
            additionalData: abi.encode(_additionalData),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = swapOrderExecutor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.prank(address(fillerEOA));
        filler.fill(SimpleOrderFiller.OrderType.SwapOrder, _order);

        // then
        assertEq(MainnetAddresses.USDC.balanceOf(address(_feeCollector)), 20e6);
    }

    function test_recurringSwap_fill() public {
        // given
        deal(address(MainnetAddresses.USDC), address(smartAccount), 2 * 2010e6);
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), 2 * 2010e6);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: 2000e6,
            tokenOut: MainnetAddresses.WETH,
            amountOutMin: 0.9e18
        });

        uint256 _validFrom = uint48(block.timestamp - 1);
        uint256 validTo = _validFrom + 2 * 2 hours; // 2 rounds, 2 hours each

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(swapOrderExecutor),
            validFrom: uint48(_validFrom),
            rounds: 2,
            roundDuration: 2 hours,
            incentive: AdvancedTransactionExecutor.Incentive(MainnetAddresses.USDC, 10e6),
            additionalData: abi.encode(_additionalData),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = swapOrderExecutor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.startPrank(address(fillerEOA));

        // first round
        filler.fill(SimpleOrderFiller.OrderType.SwapOrder, _order);

        // then
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0.9e18);
        assertEq(fillerEOA.balance, 0.105e18);

        vm.expectRevert(abi.encodeWithSelector(AdvancedTransactionExecutor.OrderAlreadyFilled.selector));
        filler.fill(SimpleOrderFiller.OrderType.SwapOrder, _order);

        vm.warp(block.timestamp + 2 hours);
        filler.fill(SimpleOrderFiller.OrderType.SwapOrder, _order);

        vm.warp(block.timestamp + 2 hours);
        vm.expectRevert(abi.encodeWithSelector(AdvancedTransactionExecutor.DeadlineHasAlreadyPassed.selector, validTo));
        filler.fill(SimpleOrderFiller.OrderType.SwapOrder, _order);

        vm.stopPrank();
    }
}
