// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Test} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ISwapAggregator} from "src/interfaces/ISwapAggregator.sol";
import {SwapParams, SwapAggregator} from "src/components/SwapAggregator.sol";
import {TwoPathsExecutor} from "src/TwoPathsExecutor.sol";
import {SwapperMock, ISwapper} from "src/mock/SwapperMock.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {ERC20Mock} from "src/mock/ERC20Mock.sol";
import {SwapExecutorMock} from "src/mock/SwapExecutorMock.sol";
import {SwapAggregatorCaller} from "src/mock/SwapAggregatorCaller.sol";

contract TwoPathsExecutor_Test is Test {
    TwoPathsExecutor twoPathsExecutor;
    SwapAggregator swapAggregator;
    SwapAggregatorCaller caller;
    SwapperMock swapperMock;
    MasterOracleMock masterOracle;
    SwapExecutorMock executorMock;

    ERC20Mock tokenA;
    ERC20Mock tokenB;
    ERC20Mock tokenC;

    uint256 constant AMOUNT_A = 1000e18;
    uint256 constant AMOUNT_B = 1000e18;
    uint256 constant AMOUNT_C = 2000e18;

    function setUp() public {
        tokenA = new ERC20Mock();
        tokenB = new ERC20Mock();
        tokenC = new ERC20Mock();

        masterOracle = new MasterOracleMock();
        masterOracle.updatePrice(address(tokenB), 1e18);
        masterOracle.updatePrice(address(tokenC), 0.5e18);

        swapperMock = new SwapperMock(masterOracle);
        executorMock = new SwapExecutorMock();

        twoPathsExecutor = new TwoPathsExecutor({owner_: address(this)});

        // EXECUTOR_0 = mockExecutor (first hop), EXECUTOR_1 = swapperMock (second hop)
        swapAggregator = new SwapAggregator(
            address(executorMock),
            address(swapperMock),
            address(twoPathsExecutor),
            address(0),
            address(0),
            address(0),
            address(0)
        );

        twoPathsExecutor.updateSwapAggregator(ISwapAggregator(address(swapAggregator)));
        twoPathsExecutor.updateSwapper(ISwapper(address(swapperMock)));

        caller = new SwapAggregatorCaller(swapAggregator);

        tokenA.mint(address(caller), AMOUNT_A);
        tokenB.mint(address(executorMock), AMOUNT_B);
        tokenC.mint(address(swapperMock), AMOUNT_C);
    }

    function _buildValidSwaps() internal view returns (SwapParams[] memory swaps_, SwapParams memory _swapParams) {
        swaps_ = new SwapParams[](2);

        {
            // Executor Mock (1st hop)
            swaps_[0] = SwapParams({
                executorIndex: 0,
                tokenIn: IERC20(address(tokenA)),
                tokenOut: IERC20(address(tokenB)),
                amountIn: AMOUNT_A,
                amountOutMin: 0,
                receiver: address(twoPathsExecutor),
                refundAddress: address(twoPathsExecutor),
                callData: abi.encodeCall(
                    SwapExecutorMock.executeSwap,
                    (
                        IERC20(address(tokenA)), // tokenIn
                        address(twoPathsExecutor),
                        IERC20(address(tokenB)),
                        AMOUNT_B, // amountOut
                        address(twoPathsExecutor)
                    )
                )
            });

            // Swapper Executor (2nd hop)
            swaps_[1] = SwapParams({
                executorIndex: 1,
                tokenIn: IERC20(address(tokenB)),
                tokenOut: IERC20(address(tokenC)),
                amountIn: type(uint256).max,
                amountOutMin: AMOUNT_C,
                receiver: address(caller),
                refundAddress: address(caller),
                callData: ""
            });
        }

        // Multiple Swaps Executor
        _swapParams = SwapParams({
            executorIndex: 2, //
            tokenIn: IERC20(address(tokenA)),
            tokenOut: IERC20(address(tokenC)),
            amountIn: AMOUNT_A,
            amountOutMin: AMOUNT_C,
            receiver: address(caller),
            refundAddress: address(caller),
            callData: abi.encodeCall(TwoPathsExecutor.swap, (swaps_))
        });
    }

    function test_swap() public {
        // given
        (, SwapParams memory _swapParams) = _buildValidSwaps();

        assertEq(tokenA.balanceOf(address(caller)), AMOUNT_A);
        assertEq(tokenC.balanceOf(address(caller)), 0);

        // when
        caller.swap(_swapParams);

        // then
        assertEq(tokenA.balanceOf(address(caller)), 0);
        assertEq(tokenC.balanceOf(address(caller)), AMOUNT_C);
    }

    function test_swap_revertIfInvalidLength() public {
        SwapParams[] memory swaps = new SwapParams[](1);

        vm.expectRevert(TwoPathsExecutor.InvalidInnerSwapsLength.selector);
        twoPathsExecutor.swap(swaps);
    }

    function test_swap_revertIfInvalidExecutor() public {
        (SwapParams[] memory swaps, ) = _buildValidSwaps();
        swaps[0].executorIndex = 5; // EXECUTOR_5 = address(0)

        vm.prank(address(caller));
        vm.expectRevert(TwoPathsExecutor.InvalidExecutor.selector);
        twoPathsExecutor.swap(swaps);
    }

    function test_swap_revertIfNoCallData() public {
        (SwapParams[] memory swaps, ) = _buildValidSwaps();
        swaps[0].callData = "";

        vm.prank(address(caller));
        vm.expectRevert(TwoPathsExecutor.NoCallData.selector);
        twoPathsExecutor.swap(swaps);
    }

    function test_swap_revertIfInvalidReceiver_swap0() public {
        (SwapParams[] memory swaps, ) = _buildValidSwaps();
        swaps[0].receiver = address(0xDEAD);

        vm.prank(address(caller));
        vm.expectRevert(
            abi.encodeWithSelector(
                TwoPathsExecutor.InvalidReceiver.selector,
                address(twoPathsExecutor),
                address(0xDEAD)
            )
        );
        twoPathsExecutor.swap(swaps);
    }

    function test_swap_revertIfInvalidPaths() public {
        (SwapParams[] memory swaps, ) = _buildValidSwaps();
        swaps[0].tokenOut = IERC20(address(tokenC)); // tokenOut0 ≠ tokenIn1 (tokenB)

        vm.prank(address(caller));
        vm.expectRevert(
            abi.encodeWithSelector(
                TwoPathsExecutor.InvalidPaths.selector,
                IERC20(address(tokenC)),
                IERC20(address(tokenB))
            )
        );
        twoPathsExecutor.swap(swaps);
    }

    function test_swap_revertIfSwapperIsNotSecondExecutor() public {
        (SwapParams[] memory swaps, ) = _buildValidSwaps();
        swaps[1].executorIndex = 0; // executor0 = mockExecutor ≠ swapperMock

        vm.prank(address(caller));
        vm.expectRevert(TwoPathsExecutor.SwapperIsNotSecondExecutor.selector);
        twoPathsExecutor.swap(swaps);
    }

    function test_swap_revertIfInvalidSwapperAmountIn() public {
        (SwapParams[] memory swaps, ) = _buildValidSwaps();
        swaps[1].amountIn = 100; // not type(uint256).max

        vm.prank(address(caller));
        vm.expectRevert(TwoPathsExecutor.InvalidSwapperAmountIn.selector);
        twoPathsExecutor.swap(swaps);
    }

    function test_swap_revertIfInvalidReceiver_swap1() public {
        (SwapParams[] memory swaps, ) = _buildValidSwaps();
        swaps[1].receiver = address(0xDEAD); // not msg.sender (strategyMock)

        vm.prank(address(caller));
        vm.expectRevert(
            abi.encodeWithSelector(TwoPathsExecutor.InvalidReceiver.selector, address(caller), address(0xDEAD))
        );
        twoPathsExecutor.swap(swaps);
    }
}
