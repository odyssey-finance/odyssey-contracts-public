// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {SwapParams} from "src/components/SwapAggregator.sol";

contract SwapAggregatorMock {
    using Address for address;

    address public immutable executor;

    constructor(address executor_) {
        executor = executor_;
    }

    function swap(SwapParams calldata swapParams_) external returns (uint256 _amountIn, uint256 _amountOut) {
        executor.functionCall(swapParams_.callData);
    }
}
