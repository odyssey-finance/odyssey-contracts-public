// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

interface ISwapAggregator {
    function getExecutor(uint256 index_) external view returns (address _executor);
}
