// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Execution} from "kernel/types/Structs.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {SwapAggregator} from "src/components/SwapAggregator.sol";

/// @dev Mock for testing FlashLoanExecutor native token handling
contract FlashLoanExecutorTestMock is FlashLoanExecutor {
    constructor(
        SwapAggregator swapAggregator_,
        FlashLender[] memory lenders_
    ) FlashLoanExecutor(swapAggregator_, lenders_) {}

    function _revertIfNotAuthorized(address) internal pure override {
        // Allow all calls in tests
    }

    function _executeOnBehalf(address, Execution[] memory) internal pure override {
        // No-op for tests
    }

    // Expose refundAddress for testing
    function getRefundAddress() external view returns (address) {
        return refundAddress;
    }

    // Helper to set refundAddress for testing
    function setRefundAddress(address refundAddress_) external {
        refundAddress = refundAddress_;
    }
}
