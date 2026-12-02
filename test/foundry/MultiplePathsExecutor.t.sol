// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ISwapAggregator} from "src/interfaces/ISwapAggregator.sol";
import {SwapParams, SwapAggregator} from "src/components/SwapAggregator.sol";
import {MultiplePathsExecutor} from "src/MultiplePathsExecutor.sol";
import {ERC20Mock} from "src/mock/ERC20Mock.sol";
import {SwapExecutorMock} from "src/mock/SwapExecutorMock.sol";
import {SwapAggregatorCaller} from "src/mock/SwapAggregatorCaller.sol";

contract MultiplePathsExecutor_Test is Test {
    MultiplePathsExecutor multiplePathsExecutor;
    SwapAggregator swapAggregator;
    SwapAggregatorCaller caller;
    SwapExecutorMock executorMock;

    ERC20Mock tokenA;
    ERC20Mock tokenB;
    ERC20Mock tokenC;
    ERC20Mock tokenD;

    uint256 constant AMOUNT_A = 1000e18;
    uint256 constant AMOUNT_B = 1000e18;
    uint256 constant AMOUNT_C = 500e18;
    uint256 constant AMOUNT_D = 2000e18;
    uint256 constant EXTRA = 1e18;
    address constant REFUND_RECEIVER = address(0xBEEF);

    function setUp() public {
        tokenA = new ERC20Mock();
        tokenB = new ERC20Mock();
        tokenC = new ERC20Mock();
        tokenD = new ERC20Mock();

        executorMock = new SwapExecutorMock();
        multiplePathsExecutor = new MultiplePathsExecutor({owner_: address(this)});

        // EXECUTOR_0 = executorMock (inner hops), EXECUTOR_1 = multiplePathsExecutor (outer)
        swapAggregator = new SwapAggregator(
            address(executorMock),
            address(multiplePathsExecutor),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0)
        );

        multiplePathsExecutor.updateSwapAggregator(ISwapAggregator(address(swapAggregator)));

        caller = new SwapAggregatorCaller(swapAggregator);

        tokenA.mint(address(caller), AMOUNT_A);
        tokenB.mint(address(executorMock), AMOUNT_B);
        tokenC.mint(address(executorMock), AMOUNT_C);
        tokenD.mint(address(executorMock), AMOUNT_D);
    }

    /// @dev Returns the 3 inner swaps (A→B→C→D), the outer SwapParams for MPE,
    ///      and the outer SwapParams for the aggregator.
    function _buildValidSwaps()
        internal
        view
        returns (SwapParams[] memory innerSwaps_, SwapParams memory outerMpeSwap_, SwapParams memory aggregatorSwap_)
    {
        innerSwaps_ = new SwapParams[](3);

        // Hop 0: A → B (output stays in MPE)
        innerSwaps_[0] = SwapParams({
            executorIndex: 0,
            tokenIn: IERC20(address(tokenA)),
            tokenOut: IERC20(address(tokenB)),
            amountIn: AMOUNT_A,
            amountOutMin: 0,
            receiver: address(multiplePathsExecutor),
            refundAddress: address(caller),
            callData: abi.encodeCall(
                SwapExecutorMock.executeSwap,
                (
                    IERC20(address(tokenA)), // tokenIn
                    address(multiplePathsExecutor), // from
                    IERC20(address(tokenB)), // tokenOut
                    AMOUNT_B, // amountOut
                    address(multiplePathsExecutor) // to
                )
            )
        });

        // Hop 1: B → C (output stays in MPE)
        innerSwaps_[1] = SwapParams({
            executorIndex: 0,
            tokenIn: IERC20(address(tokenB)),
            tokenOut: IERC20(address(tokenC)),
            amountIn: AMOUNT_B,
            amountOutMin: 0,
            receiver: address(multiplePathsExecutor),
            refundAddress: address(caller),
            callData: abi.encodeCall(
                SwapExecutorMock.executeSwap,
                (
                    IERC20(address(tokenB)), // tokenIn
                    address(multiplePathsExecutor), // from
                    IERC20(address(tokenC)), // tokenOut
                    AMOUNT_C, // amountOut
                    address(multiplePathsExecutor) // to
                )
            )
        });

        // Hop 2: C → D (final output goes to strategyMock)
        innerSwaps_[2] = SwapParams({
            executorIndex: 0,
            tokenIn: IERC20(address(tokenC)),
            tokenOut: IERC20(address(tokenD)),
            amountIn: AMOUNT_C,
            amountOutMin: AMOUNT_D,
            receiver: address(caller),
            refundAddress: address(caller),
            callData: abi.encodeCall(
                SwapExecutorMock.executeSwap,
                (
                    IERC20(address(tokenC)), // tokenIn
                    address(multiplePathsExecutor), // from
                    IERC20(address(tokenD)), // tokenOut
                    AMOUNT_D, // amountOut
                    address(caller) // to
                )
            )
        });

        outerMpeSwap_ = SwapParams({
            executorIndex: 0,
            tokenIn: IERC20(address(tokenA)),
            tokenOut: IERC20(address(tokenD)),
            amountIn: AMOUNT_A,
            amountOutMin: AMOUNT_D,
            receiver: address(caller),
            refundAddress: address(caller),
            callData: abi.encode(innerSwaps_)
        });

        aggregatorSwap_ = SwapParams({
            executorIndex: 1, // multiplePathsExecutor
            tokenIn: IERC20(address(tokenA)),
            tokenOut: IERC20(address(tokenD)),
            amountIn: AMOUNT_A,
            amountOutMin: AMOUNT_D,
            receiver: address(caller),
            refundAddress: address(caller),
            callData: abi.encodeCall(MultiplePathsExecutor.swap, (outerMpeSwap_))
        });
    }

    function test_swap() public {
        // given
        (, , SwapParams memory aggregatorSwap_) = _buildValidSwaps();

        assertEq(tokenA.balanceOf(address(caller)), AMOUNT_A);
        assertEq(tokenD.balanceOf(address(caller)), 0);

        // when
        caller.swap(aggregatorSwap_);

        // then
        assertEq(tokenA.balanceOf(address(caller)), 0);
        assertEq(tokenD.balanceOf(address(caller)), AMOUNT_D);
        assertEq(tokenA.balanceOf(address(multiplePathsExecutor)), 0);
        assertEq(tokenB.balanceOf(address(multiplePathsExecutor)), 0);
        assertEq(tokenC.balanceOf(address(multiplePathsExecutor)), 0);
        assertEq(tokenD.balanceOf(address(multiplePathsExecutor)), 0);
    }

    function test_swap_revertIfInvalidLength() public {
        // Reverts before any token transfer or aggregator interaction — no prank needed
        SwapParams memory badOuter = SwapParams({
            executorIndex: 0,
            tokenIn: IERC20(address(tokenA)),
            tokenOut: IERC20(address(tokenD)),
            amountIn: 0,
            amountOutMin: 0,
            receiver: address(0),
            refundAddress: address(0),
            callData: abi.encode(new SwapParams[](1))
        });

        vm.expectRevert(MultiplePathsExecutor.InvalidInnerSwapsLength.selector);
        multiplePathsExecutor.swap(badOuter);
    }

    function test_swap_revertIfInvalidExecutor() public {
        (SwapParams[] memory innerSwaps_, SwapParams memory outerMpeSwap_, ) = _buildValidSwaps();
        innerSwaps_[0].executorIndex = 5; // EXECUTOR_5 = address(0) → InvalidExecutor
        outerMpeSwap_.callData = abi.encode(innerSwaps_);

        vm.startPrank(address(caller));
        tokenA.approve(address(multiplePathsExecutor), AMOUNT_A);
        vm.expectRevert(SwapAggregator.InvalidExecutor.selector);
        multiplePathsExecutor.swap(outerMpeSwap_);
        vm.stopPrank();
    }

    function test_swap_revertIfInvalidReceiver() public {
        (SwapParams[] memory innerSwaps_, SwapParams memory outerMpeSwap_, ) = _buildValidSwaps();
        innerSwaps_[0].receiver = address(0xDEAD);
        outerMpeSwap_.callData = abi.encode(innerSwaps_);

        vm.startPrank(address(caller));
        tokenA.approve(address(multiplePathsExecutor), AMOUNT_A);
        vm.expectRevert(
            abi.encodeWithSelector(
                MultiplePathsExecutor.InvalidReceiver.selector,
                0,
                address(multiplePathsExecutor),
                address(0xDEAD)
            )
        );
        multiplePathsExecutor.swap(outerMpeSwap_);
        vm.stopPrank();
    }

    function test_swap_revertIfInvalidReceiver_secondHop() public {
        (SwapParams[] memory innerSwaps_, SwapParams memory outerMpeSwap_, ) = _buildValidSwaps();
        innerSwaps_[1].receiver = address(0xDEAD);
        outerMpeSwap_.callData = abi.encode(innerSwaps_);

        vm.startPrank(address(caller));
        tokenA.approve(address(multiplePathsExecutor), AMOUNT_A);
        vm.expectRevert(
            abi.encodeWithSelector(
                MultiplePathsExecutor.InvalidReceiver.selector,
                1,
                address(multiplePathsExecutor),
                address(0xDEAD)
            )
        );
        multiplePathsExecutor.swap(outerMpeSwap_);
        vm.stopPrank();
    }

    function test_swap_revertIfInvalidPaths() public {
        (SwapParams[] memory innerSwaps_, SwapParams memory outerMpeSwap_, ) = _buildValidSwaps();
        innerSwaps_[0].tokenOut = IERC20(address(tokenD)); // tokenOut[0] (D) != tokenIn[1] (B)
        outerMpeSwap_.callData = abi.encode(innerSwaps_);

        vm.startPrank(address(caller));
        tokenA.approve(address(multiplePathsExecutor), AMOUNT_A);
        vm.expectRevert(
            abi.encodeWithSelector(
                MultiplePathsExecutor.InvalidPaths.selector,
                0,
                IERC20(address(tokenD)),
                IERC20(address(tokenB))
            )
        );
        multiplePathsExecutor.swap(outerMpeSwap_);
        vm.stopPrank();
    }

    function test_swap_revertIfInvalidPaths_secondHop() public {
        (SwapParams[] memory innerSwaps_, SwapParams memory outerMpeSwap_, ) = _buildValidSwaps();
        innerSwaps_[1].tokenOut = IERC20(address(tokenA)); // tokenOut[1] (A) != tokenIn[2] (C)
        outerMpeSwap_.callData = abi.encode(innerSwaps_);

        vm.startPrank(address(caller));
        tokenA.approve(address(multiplePathsExecutor), AMOUNT_A);
        vm.expectRevert(
            abi.encodeWithSelector(
                MultiplePathsExecutor.InvalidPaths.selector,
                1,
                IERC20(address(tokenA)),
                IERC20(address(tokenC))
            )
        );
        multiplePathsExecutor.swap(outerMpeSwap_);
        vm.stopPrank();
    }

    function test_swap_revertIfAmountOutTooLow() public {
        (SwapParams[] memory innerSwaps_, SwapParams memory outerMpeSwap_, ) = _buildValidSwaps();
        innerSwaps_[0].amountOutMin = AMOUNT_B + 1; // executorMock produces exactly AMOUNT_B
        outerMpeSwap_.callData = abi.encode(innerSwaps_);

        vm.startPrank(address(caller));
        tokenA.approve(address(multiplePathsExecutor), AMOUNT_A);
        vm.expectRevert(
            abi.encodeWithSelector(MultiplePathsExecutor.AmountOutTooLow.selector, 0, AMOUNT_B + 1, AMOUNT_B)
        );
        multiplePathsExecutor.swap(outerMpeSwap_);
        vm.stopPrank();
    }

    function test_swap_revertIfAmountInTooLow() public {
        (SwapParams[] memory innerSwaps_, SwapParams memory outerMpeSwap_, ) = _buildValidSwaps();
        innerSwaps_[1].amountIn = AMOUNT_B + 1; // hop 0 only produces AMOUNT_B
        outerMpeSwap_.callData = abi.encode(innerSwaps_);

        vm.startPrank(address(caller));
        tokenA.approve(address(multiplePathsExecutor), AMOUNT_A);
        vm.expectRevert(
            abi.encodeWithSelector(MultiplePathsExecutor.AmountInTooLow.selector, 1, AMOUNT_B + 1, AMOUNT_B)
        );
        multiplePathsExecutor.swap(outerMpeSwap_);
        vm.stopPrank();
    }

    function test_swap_refundsPreExistingTokenIn() public {
        // given — use a dedicated refund receiver so the aggregator's amountIn check still passes
        (, SwapParams memory outerMpeSwap_, ) = _buildValidSwaps();
        outerMpeSwap_.refundAddress = REFUND_RECEIVER;

        SwapParams memory aggregatorSwap_ = SwapParams({
            executorIndex: 1,
            tokenIn: IERC20(address(tokenA)),
            tokenOut: IERC20(address(tokenD)),
            amountIn: AMOUNT_A,
            amountOutMin: AMOUNT_D,
            receiver: address(caller),
            refundAddress: address(caller),
            callData: abi.encodeCall(MultiplePathsExecutor.swap, (outerMpeSwap_))
        });

        // Simulate tokenA stuck on MPE from a previous interaction
        tokenA.mint(address(multiplePathsExecutor), EXTRA);

        // when
        caller.swap(aggregatorSwap_);

        // then — stuck tokenA swept to refundAddress, swap output unaffected
        assertEq(tokenA.balanceOf(REFUND_RECEIVER), EXTRA);
        assertEq(tokenA.balanceOf(address(multiplePathsExecutor)), 0);
        assertEq(tokenD.balanceOf(address(caller)), AMOUNT_D);
    }

    function test_swap_refundsPreExistingIntermediateToken() public {
        // given — same isolated refund receiver
        (, SwapParams memory outerMpeSwap_, ) = _buildValidSwaps();
        outerMpeSwap_.refundAddress = REFUND_RECEIVER;

        SwapParams memory aggregatorSwap_ = SwapParams({
            executorIndex: 1,
            tokenIn: IERC20(address(tokenA)),
            tokenOut: IERC20(address(tokenD)),
            amountIn: AMOUNT_A,
            amountOutMin: AMOUNT_D,
            receiver: address(caller),
            refundAddress: address(caller),
            callData: abi.encodeCall(MultiplePathsExecutor.swap, (outerMpeSwap_))
        });

        // Simulate tokenB stuck on MPE: after hop 0 produces AMOUNT_B, MPE holds AMOUNT_B + EXTRA.
        // The executor only pulls AMOUNT_B (its allowance), leaving EXTRA to be refunded.
        tokenB.mint(address(multiplePathsExecutor), EXTRA);

        // when
        caller.swap(aggregatorSwap_);

        // then — stuck tokenB swept to refundAddress, swap output unaffected
        assertEq(tokenB.balanceOf(REFUND_RECEIVER), EXTRA);
        assertEq(tokenB.balanceOf(address(multiplePathsExecutor)), 0);
        assertEq(tokenD.balanceOf(address(caller)), AMOUNT_D);
    }
}
