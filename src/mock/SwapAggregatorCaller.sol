// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {SwapParams, SwapAggregator, SwapAggregatorDelegateCalls} from "src/components/SwapAggregator.sol";

contract SwapAggregatorCaller {
    using SwapAggregatorDelegateCalls for SwapAggregator;

    SwapAggregator public swapAggregator;

    constructor(SwapAggregator swapAggregator_) {
        swapAggregator = swapAggregator_;
    }

    /// @dev Equivalent to Strategy._swap(): delegate-calls SwapAggregator.swap() in this contract's context
    function swap(SwapParams memory swapParams_) external returns (uint256 _amountIn, uint256 _amountOut) {
        return swapAggregator.delegateSwap(swapParams_);
    }
}
