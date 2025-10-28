// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {FeePolicy} from "../fees/FeePolicy.sol";

contract FeePolicyMock is FeePolicy {
    uint256 private MAX_BPS = 100_00;

    uint256 public allocatedInFeeBps;
    uint256 public allocatedOutFeeBps;
    uint256 public timeBasedFeeAmount;

    function initialize() external initializer {
        __FeePolicy_init(0, 0);
    }

    function quoteAllocatedInFee(uint256 amount_) external view override returns (uint256 _fee) {
        if (amount_ > 0) {
            _fee = (amount_ * allocatedInFeeBps) / MAX_BPS;
        }
    }

    function quoteAllocatedOutFee(uint256 amount_) external view override returns (uint256 _fee) {
        if (amount_ > 0) {
            _fee = (amount_ * allocatedOutFeeBps) / MAX_BPS;
        }
    }

    function quoteTimeBasedFee() external view override returns (uint256 _fee) {
        return timeBasedFeeAmount;
    }

    function updateAllocatedInFeeBps(uint256 allocatedInFeeBps_) external {
        allocatedInFeeBps = allocatedInFeeBps_;
    }

    function updateAllocatedOutFeeBps(uint256 allocatedOutFeeBps_) external {
        allocatedOutFeeBps = allocatedOutFeeBps_;
    }

    function updateTimeBasedFeeAmount(uint256 timeBasedFeeAmount_) external {
        timeBasedFeeAmount = timeBasedFeeAmount_;
    }
}
