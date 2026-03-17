// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

interface ISwapAggregator {
    struct SwapParams {
        // The executor contract to use
        uint8 executorIndex;
        // The token to sell
        IERC20 tokenIn;
        // The token to buy
        IERC20 tokenOut;
        // The amount to sell
        uint256 amountIn;
        // The beneficiary of the swap
        address receiver;
        // The aggregator's call that will perform the swap.
        // Check `SwapAggregator.EXECUTOR` to see which swapper/aggregator contract will be called.
        bytes callData;
    }

    function swap(SwapParams calldata swapParams_) external returns (uint256 _amountIn, uint256 _amountOut);
}
