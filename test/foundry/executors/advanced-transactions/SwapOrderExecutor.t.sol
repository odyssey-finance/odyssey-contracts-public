// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeCast} from "@openzeppelin/contracts/utils/math/SafeCast.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {SwapOrderERC7579Executor, SwapOrderExecutor, AdvancedTransactionExecutor} from "src/executors/advanced-transactions/SwapOrderERC7579Executor.sol";
import {IAdvancedTransactionCaller} from "src/interfaces/IAdvancedTransactionCaller.sol";
import {KernelHelper} from "test/foundry/helpers/KernelHelper.sol";
import {Addresses} from "test/foundry/helpers/Addresses.sol";
import {MainnetAddresses} from "test/foundry/helpers/MainnetAddresses.sol";
import {IChainlinkAggregator} from "src/interfaces/external/chainlink/IChainlinkAggregator.sol";
import {Execution} from "kernel/types/Structs.sol";

import {Address} from "@openzeppelin/contracts/utils/Address.sol";

contract SwapOrderFillerMock is IAdvancedTransactionCaller, Test {
    function callback(bytes memory data_) external {
        (address _tokenOut, address _to, uint256 _amountOut) = abi.decode(data_, (address, address, uint256));
        if (MainnetAddresses.NATIVE_TOKEN == _tokenOut) {
            Address.sendValue(payable(_to), _amountOut);
        } else {
            IERC20(_tokenOut).transfer(_to, _amountOut);
        }
    }

    // solhint-disable-next-line no-empty-blocks
    receive() external payable {}
}

contract SwapOrderExecutor_Test is Test {
    using MessageHashUtils for bytes32;
    using SafeCast for int256;

    KernelHelper kernelHelper;

    SwapOrderExecutor executor;
    address alice;
    uint256 alicePk;
    address smartAccount;
    IAdvancedTransactionCaller caller;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        kernelHelper = new KernelHelper();

        executor = new SwapOrderERC7579Executor(address(this));
        caller = new SwapOrderFillerMock();

        (alice, alicePk) = makeAddrAndKey("alice");

        //
        // Create smart account and install executor module
        //
        bytes memory _initData = kernelHelper.buildInitData(alice);
        smartAccount = Addresses.KERNEL_FACTORY.createAccount(_initData, 0);
        kernelHelper.installModule(alice, alicePk, address(executor));
    }

    function test_swap_fill() public {
        // given
        deal(address(MainnetAddresses.USDC), address(smartAccount), 3000e6);
        deal(address(MainnetAddresses.WETH), address(caller), 1e18);
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), 3000e6);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: 3000e6,
            tokenOut: MainnetAddresses.WETH,
            amountOutMin: 1e18
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(IERC20(address(0)), 0),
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

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.startPrank(address(caller));
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );
        vm.stopPrank();

        // then
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), 0);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 1e18);
    }

    function test_recurring_swap_fill() public {
        // given
        deal(address(MainnetAddresses.USDC), address(smartAccount), 2 * 3000e6);
        deal(address(MainnetAddresses.WETH), address(caller), 2 * 1e18);
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), 2 * 3000e6);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: 3000e6,
            tokenOut: MainnetAddresses.WETH,
            amountOutMin: 1e18
        });

        uint256 _validFrom = uint48(block.timestamp - 1);
        uint256 validTo = _validFrom + 2 * 2 hours; // 2 rounds, 2 hours each

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: uint48(_validFrom),
            rounds: 2,
            roundDuration: 2 hours,
            incentive: AdvancedTransactionExecutor.Incentive(IERC20(address(0)), 0),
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

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.startPrank(address(caller));

        // first round
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );

        // then
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 1e18);
        assertEq(MainnetAddresses.WETH.balanceOf(address(caller)), 1e18);

        vm.expectRevert(abi.encodeWithSelector(AdvancedTransactionExecutor.OrderAlreadyFilled.selector));
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );

        vm.warp(block.timestamp + 2 hours);
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );

        vm.warp(block.timestamp + 2 hours);
        vm.expectRevert(abi.encodeWithSelector(AdvancedTransactionExecutor.DeadlineHasAlreadyPassed.selector, validTo));
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );

        vm.stopPrank();
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 2e18);
    }

    function test_stopLoss_exactPrice() public {
        IChainlinkAggregator ETH_USDC_PRICE = IChainlinkAggregator(0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419);
        Execution[] memory _executions = new Execution[](1);
        AdvancedTransactionExecutor.ReturnCondition[]
            memory _conditions = new AdvancedTransactionExecutor.ReturnCondition[](1);

        uint256 actualPrice = ETH_USDC_PRICE.latestAnswer().toUint256();

        _executions[0] = Execution(
            address(ETH_USDC_PRICE),
            0,
            abi.encodeWithSelector(ETH_USDC_PRICE.latestAnswer.selector)
        );
        _conditions[0] = AdvancedTransactionExecutor.ReturnCondition({
            operator: AdvancedTransactionExecutor.Operator.EQ,
            expected: abi.encode(actualPrice)
        });

        uint256 _amountIn = 3000e6;
        uint256 _minAmountOut = 1e18;
        deal(address(MainnetAddresses.USDC), address(smartAccount), _amountIn);
        deal(address(MainnetAddresses.WETH), address(caller), _minAmountOut);
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), _amountIn);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: _amountIn,
            tokenOut: MainnetAddresses.WETH,
            amountOutMin: _minAmountOut
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(IERC20(address(0)), 0),
            additionalData: abi.encode(_additionalData),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({executions: _executions, conditions: _conditions}),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.startPrank(address(caller));
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );
        vm.stopPrank();

        // then
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), 0);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), _minAmountOut);
    }

    function test_stopLoss_priceRange() public {
        IChainlinkAggregator ETH_USDC_PRICE = IChainlinkAggregator(0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419);
        Execution[] memory _executions = new Execution[](2);
        AdvancedTransactionExecutor.ReturnCondition[]
            memory _conditions = new AdvancedTransactionExecutor.ReturnCondition[](2);

        uint256 actualPrice = ETH_USDC_PRICE.latestAnswer().toUint256();
        uint256 maxPrice = actualPrice + 100e8;
        uint256 minPrice = actualPrice - 100e8;

        _executions[0] = Execution(
            address(ETH_USDC_PRICE),
            0,
            abi.encodeWithSelector(ETH_USDC_PRICE.latestAnswer.selector)
        );
        _conditions[0] = AdvancedTransactionExecutor.ReturnCondition({
            operator: AdvancedTransactionExecutor.Operator.GT,
            expected: abi.encode(minPrice)
        });

        _executions[1] = Execution(
            address(ETH_USDC_PRICE),
            0,
            abi.encodeWithSelector(ETH_USDC_PRICE.latestAnswer.selector)
        );
        _conditions[1] = AdvancedTransactionExecutor.ReturnCondition({
            operator: AdvancedTransactionExecutor.Operator.LT,
            expected: abi.encode(maxPrice)
        });

        uint256 _amountIn = 3000e6;
        uint256 _minAmountOut = 1e18;
        deal(address(MainnetAddresses.USDC), address(smartAccount), _amountIn);
        deal(address(MainnetAddresses.WETH), address(caller), _minAmountOut);
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), _amountIn);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: _amountIn,
            tokenOut: MainnetAddresses.WETH,
            amountOutMin: _minAmountOut
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(IERC20(address(0)), 0),
            additionalData: abi.encode(_additionalData),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({executions: _executions, conditions: _conditions}),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.startPrank(address(caller));

        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );
    }

    function test_recurring_swap_within_price_range() public {
        // given
        uint32 _rounds = 3;
        uint32 _roundInterval = 1 days;
        deal(address(MainnetAddresses.USDC), address(smartAccount), 3000e6 * uint256(_rounds));
        deal(address(MainnetAddresses.WETH), address(caller), 1e18 * uint256(_rounds));
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), 3000e6 * uint256(_rounds));
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0);

        IChainlinkAggregator ETH_USDC_PRICE = IChainlinkAggregator(0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419);
        vm.mockCall(address(ETH_USDC_PRICE), abi.encodeWithSignature("latestAnswer()"), abi.encode(1800e8));
        Execution[] memory _executions = new Execution[](2);
        AdvancedTransactionExecutor.ReturnCondition[]
            memory _conditions = new AdvancedTransactionExecutor.ReturnCondition[](2);

        _executions[0] = Execution(
            address(ETH_USDC_PRICE),
            0,
            abi.encodeWithSelector(ETH_USDC_PRICE.latestAnswer.selector)
        );
        _conditions[0] = AdvancedTransactionExecutor.ReturnCondition({
            operator: AdvancedTransactionExecutor.Operator.GT,
            expected: abi.encode(1790e8)
        });

        _executions[1] = Execution(
            address(ETH_USDC_PRICE),
            0,
            abi.encodeWithSelector(ETH_USDC_PRICE.latestAnswer.selector)
        );
        _conditions[1] = AdvancedTransactionExecutor.ReturnCondition({
            operator: AdvancedTransactionExecutor.Operator.LT,
            expected: abi.encode(1810e8)
        });

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: 3000e6,
            tokenOut: MainnetAddresses.WETH,
            amountOutMin: 1e18
        });

        uint256 _validFrom = uint48(block.timestamp - 1);
        uint256 validTo = _validFrom + (_rounds * _roundInterval); // 2 rounds, 2 hours each

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: uint48(_validFrom),
            rounds: _rounds,
            roundDuration: _roundInterval,
            incentive: AdvancedTransactionExecutor.Incentive(IERC20(address(0)), 0),
            additionalData: abi.encode(_additionalData),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({executions: _executions, conditions: _conditions}),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.startPrank(address(caller));

        // first round
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );

        // then
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 1e18);

        vm.expectRevert(abi.encodeWithSelector(AdvancedTransactionExecutor.OrderAlreadyFilled.selector));
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );

        vm.warp(block.timestamp + 1 days);

        vm.mockCall(address(ETH_USDC_PRICE), abi.encodeWithSignature("latestAnswer()"), abi.encode(1900e8));
        // second round time is valid but price is not within the range
        vm.expectRevert(
            abi.encodeWithSelector(
                AdvancedTransactionExecutor.ReturnConditionFailed.selector,
                abi.encode(1900e8),
                4,
                abi.encode(1810e8)
            )
        );
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );

        vm.warp(block.timestamp + 1 days);

        vm.mockCall(address(ETH_USDC_PRICE), abi.encodeWithSignature("latestAnswer()"), abi.encode(1805e8));
        // second round missed. Not 3rd  round window is valid and price is valid too
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 2e18);

        vm.expectRevert(abi.encodeWithSelector(AdvancedTransactionExecutor.OrderAlreadyFilled.selector));
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );

        vm.warp(block.timestamp + 1 days);
        vm.expectRevert(abi.encodeWithSelector(AdvancedTransactionExecutor.DeadlineHasAlreadyPassed.selector, validTo));
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );

        vm.stopPrank();
    }

    function test_fail_when_actual_price_low() public {
        IChainlinkAggregator ETH_USDC_PRICE = IChainlinkAggregator(0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419);
        Execution[] memory _executions = new Execution[](2);
        AdvancedTransactionExecutor.ReturnCondition[]
            memory _conditions = new AdvancedTransactionExecutor.ReturnCondition[](2);

        uint256 actualPrice = ETH_USDC_PRICE.latestAnswer().toUint256();
        uint256 maxPrice = actualPrice + 200e8;
        uint256 minPrice = actualPrice + 100e8;

        _executions[0] = Execution(
            address(ETH_USDC_PRICE),
            0,
            abi.encodeWithSelector(ETH_USDC_PRICE.latestAnswer.selector)
        );
        _conditions[0] = AdvancedTransactionExecutor.ReturnCondition({
            operator: AdvancedTransactionExecutor.Operator.GT,
            expected: abi.encode(minPrice)
        });

        _executions[1] = Execution(
            address(ETH_USDC_PRICE),
            0,
            abi.encodeWithSelector(ETH_USDC_PRICE.latestAnswer.selector)
        );
        _conditions[1] = AdvancedTransactionExecutor.ReturnCondition({
            operator: AdvancedTransactionExecutor.Operator.LT,
            expected: abi.encode(maxPrice)
        });

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: 3000e6,
            tokenOut: MainnetAddresses.WETH,
            amountOutMin: 1e18
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(IERC20(address(0)), 0),
            additionalData: abi.encode(_additionalData),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({executions: _executions, conditions: _conditions}),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.startPrank(address(caller));
        vm.expectRevert(
            abi.encodeWithSelector(
                AdvancedTransactionExecutor.ReturnConditionFailed.selector,
                abi.encode(ETH_USDC_PRICE.latestAnswer()),
                AdvancedTransactionExecutor.Operator.GT,
                abi.encode(minPrice)
            )
        );
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );
    }

    function test_fail_when_actual_price_high() public {
        IChainlinkAggregator ETH_USDC_PRICE = IChainlinkAggregator(0x5f4eC3Df9cbd43714FE2740f5E3616155c5b8419);
        Execution[] memory _executions = new Execution[](2);
        AdvancedTransactionExecutor.ReturnCondition[]
            memory _conditions = new AdvancedTransactionExecutor.ReturnCondition[](2);

        uint256 actualPrice = ETH_USDC_PRICE.latestAnswer().toUint256();
        uint256 maxPrice = actualPrice - 100e8;
        uint256 minPrice = actualPrice - 200e8;

        _executions[0] = Execution(
            address(ETH_USDC_PRICE),
            0,
            abi.encodeWithSelector(ETH_USDC_PRICE.latestAnswer.selector)
        );
        _conditions[0] = AdvancedTransactionExecutor.ReturnCondition({
            operator: AdvancedTransactionExecutor.Operator.GT,
            expected: abi.encode(minPrice)
        });

        _executions[1] = Execution(
            address(ETH_USDC_PRICE),
            0,
            abi.encodeWithSelector(ETH_USDC_PRICE.latestAnswer.selector)
        );
        _conditions[1] = AdvancedTransactionExecutor.ReturnCondition({
            operator: AdvancedTransactionExecutor.Operator.LT,
            expected: abi.encode(maxPrice)
        });

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: 3000e6,
            tokenOut: MainnetAddresses.WETH,
            amountOutMin: 1e18
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(IERC20(address(0)), 0),
            additionalData: abi.encode(_additionalData),
            nonce: 0,
            beforeFill: AdvancedTransactionExecutor.Hook({executions: _executions, conditions: _conditions}),
            afterFill: AdvancedTransactionExecutor.Hook({
                executions: new Execution[](0), // blank array
                conditions: new AdvancedTransactionExecutor.ReturnCondition[](0)
            }),
            signature: bytes("")
        });

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.startPrank(address(caller));
        vm.expectRevert(
            abi.encodeWithSelector(
                AdvancedTransactionExecutor.ReturnConditionFailed.selector,
                abi.encode(ETH_USDC_PRICE.latestAnswer()),
                AdvancedTransactionExecutor.Operator.LT,
                abi.encode(maxPrice)
            )
        );
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );
    }

    function test_swapTokenForEth() public {
        // given
        uint256 _amountIn = 3000e6;
        uint256 _minAmountOut = 1e18;
        deal(address(MainnetAddresses.USDC), address(smartAccount), _amountIn);
        deal(address(caller), _minAmountOut);
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), _amountIn);
        assertEq(address(smartAccount).balance, 0);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: _amountIn,
            tokenOut: IERC20(MainnetAddresses.NATIVE_TOKEN),
            amountOutMin: _minAmountOut
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(IERC20(address(0)), 0),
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

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.startPrank(address(caller));
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );
        vm.stopPrank();

        // then
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), 0);
        assertEq(address(smartAccount).balance, _minAmountOut);
        assertEq(MainnetAddresses.USDC.balanceOf(address(caller)), _amountIn);
    }

    function test_swapEthForToken() public {
        // given
        uint256 _amountIn = 1e18;
        uint256 _minAmountOut = 3000e6;
        deal(address(smartAccount), _amountIn);
        deal(address(MainnetAddresses.USDC), address(caller), _minAmountOut);
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), 0);
        assertEq(address(smartAccount).balance, _amountIn);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: IERC20(MainnetAddresses.NATIVE_TOKEN),
            amountIn: _amountIn,
            tokenOut: MainnetAddresses.USDC,
            amountOutMin: _minAmountOut
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(IERC20(address(0)), 0),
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

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.startPrank(address(caller));
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );
        vm.stopPrank();

        // then
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), _minAmountOut);
        assertEq(address(smartAccount).balance, 0);
        assertEq(address(caller).balance, _amountIn);
    }

    function test_fee() public {
        // given
        address _feeCollector = address(123456);

        deal(address(MainnetAddresses.WETH), address(caller), 1e18);
        executor.updateFee(AdvancedTransactionExecutor.FeeConfig({feeBps: 1_00, collector: _feeCollector}));
        deal(address(MainnetAddresses.USDC), address(smartAccount), 3000e6);
        assertEq(MainnetAddresses.USDC.balanceOf(address(smartAccount)), 3000e6);
        assertEq(MainnetAddresses.WETH.balanceOf(address(smartAccount)), 0);

        // when
        SwapOrderExecutor.AdditionalData memory _additionalData = SwapOrderExecutor.AdditionalData({
            tokenIn: MainnetAddresses.USDC,
            amountIn: 3000e6,
            tokenOut: MainnetAddresses.WETH,
            amountOutMin: 1e18
        });

        AdvancedTransactionExecutor.Order memory _order = AdvancedTransactionExecutor.Order({
            smartAccount: address(smartAccount),
            executor: address(executor),
            validFrom: 0,
            rounds: 1,
            roundDuration: type(uint32).max,
            incentive: AdvancedTransactionExecutor.Incentive(IERC20(address(0)), 0),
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

        bytes32 _orderHash = executor.getOrderHash(_order).toEthSignedMessageHash();
        _order.signature = kernelHelper.signMessage(smartAccount, alicePk, _orderHash);

        vm.prank(address(caller));
        executor.fill(
            _order,
            abi.encode(_additionalData.tokenOut, address(smartAccount), _additionalData.amountOutMin)
        );

        // then
        assertEq(MainnetAddresses.USDC.balanceOf(address(_feeCollector)), 30e6);
    }
}
