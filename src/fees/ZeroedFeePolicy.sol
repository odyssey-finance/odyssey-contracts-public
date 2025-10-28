// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {FeePolicy} from "./FeePolicy.sol";

/// @notice No fee policy
contract ZeroedFeePolicy is FeePolicy {
    function initialize() external initializer {
        __FeePolicy_init(0, 0);
    }

    /// @inheritdoc FeePolicy
    /// @dev Overriding this function to save SLOAD gas
    function quoteAllocatedInFee(uint256 amount_) external view override returns (uint256 /*_fee*/) {}

    /// @inheritdoc FeePolicy
    /// @dev Overriding this function to save SLOAD gas
    function quoteAllocatedOutFee(uint256 amount_) external view override returns (uint256 /*_fee*/) {}
}
