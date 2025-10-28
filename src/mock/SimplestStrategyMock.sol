// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Strategy, SwapAggregator} from "../strategies/Strategy.sol";

contract SimplestStrategyMock is Strategy {
    uint256 public balance;

    constructor(SwapAggregator swapAggregator_) Strategy(swapAggregator_) {}

    function _setCustomParams(bytes memory customParams_) internal override {}

    function _push(bytes memory params_) internal override {
        balance += abi.decode(params_, (uint256));
    }

    function _depositAsset(uint256 _amount) internal override {}

    function _withdrawAsset(uint256 _amountOut) internal override returns (uint256 _withdrawn) {}

    function _pull(bytes memory params_) internal override {
        balance -= abi.decode(params_, (uint256));
    }

    function _totalAllocated() internal view override returns (uint256) {
        return balance;
    }
}
