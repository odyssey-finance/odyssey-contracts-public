// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {Strategy} from "./Strategy.sol";

/// @title BorrowStrategy
abstract contract BorrowStrategy is IBorrowStrategy, Strategy {
    /// @inheritdoc IBorrowStrategy
    function open(address asset_, bytes memory customParams_, uint256 depositAmount_, uint256 borrowAmount_) external {
        super.open(abi.encode(abi.encode(asset_), customParams_), abi.encode(depositAmount_, borrowAmount_));
    }

    /// @inheritdoc IBorrowStrategy
    function close(uint256 repayAmount_, uint256 withdrawAmount_) external {
        super.close(abi.encode(repayAmount_, withdrawAmount_));
    }

    /// @inheritdoc IBorrowStrategy
    function push(uint256 depositAmount_, uint256 borrowAmount_) external {
        super.push(abi.encode(depositAmount_, borrowAmount_));
    }

    /// @inheritdoc IBorrowStrategy
    function pull(uint256 repayAmount_, uint256 withdrawAmount_) external {
        super.pull(abi.encode(repayAmount_, withdrawAmount_));
    }
}
