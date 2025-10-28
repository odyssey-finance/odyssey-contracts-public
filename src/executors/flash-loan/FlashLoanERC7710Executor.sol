// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Execution} from "kernel/types/Structs.sol";
import {SwapAggregator} from "src/components/SwapAggregator.sol";
import {FlashLoanExecutor} from "./FlashLoanExecutor.sol";
import {ERC7710Executor} from "src/executors/ERC7710Executor.sol";

/**
 * @title Flash-loan executor using ERC-7710 (Delegation Manager)
 */
contract FlashLoanERC7710Executor is FlashLoanExecutor, ERC7710Executor {
    using Address for address;
    using SafeERC20 for IERC20;

    constructor(
        address delegationManager_,
        SwapAggregator swapAggregator_,
        FlashLender[] memory lenders_
    ) ERC7710Executor(delegationManager_) FlashLoanExecutor(swapAggregator_, lenders_) {}

    /*//////////////////////////////////////////////////////////////
                               OVERRIDEN
    //////////////////////////////////////////////////////////////*/

    /// @inheritdoc FlashLoanExecutor
    function _revertIfNotAuthorized(address smartAccount_) internal view override(ERC7710Executor, FlashLoanExecutor) {
        ERC7710Executor._revertIfNotAuthorized(smartAccount_);
    }

    /// @inheritdoc FlashLoanExecutor
    function _executeOnBehalf(
        address smartAccount_,
        Execution[] memory executions_
    ) internal override(ERC7710Executor, FlashLoanExecutor) {
        ERC7710Executor._executeOnBehalf(smartAccount_, executions_);
    }
}
