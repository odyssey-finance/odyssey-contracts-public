// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {FeePolicy} from "./FeePolicy.sol";

/// @title Flat deposit fee policy
contract FlatDepositWithdrawFeePolicy is FeePolicy {
    function initialize(uint256 depositFee_, uint256 withdrawFee_) external initializer {
        __FeePolicy_init(depositFee_, withdrawFee_);
    }
}
