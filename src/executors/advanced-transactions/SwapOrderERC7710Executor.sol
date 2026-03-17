// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Execution} from "kernel/types/Structs.sol";
import {AdvancedTransactionExecutor} from "./AdvancedTransactionExecutor.sol";
import {SwapOrderExecutor} from "./SwapOrderExecutor.sol";
import {ERC7710Executor} from "src/executors/ERC7710Executor.sol";

contract SwapOrderERC7710Executor is SwapOrderExecutor, ERC7710Executor {
    constructor(
        address delegationManager_,
        address owner_
    ) ERC7710Executor(delegationManager_) SwapOrderExecutor(owner_) {}

    function _revertIfNotAuthorized(
        address smartAccount_
    ) internal view override(AdvancedTransactionExecutor, ERC7710Executor) {
        ERC7710Executor._revertIfNotAuthorized(smartAccount_);
    }

    function _executeOnBehalf(
        address smartAccount_,
        Execution[] memory executions_
    ) internal override(AdvancedTransactionExecutor, ERC7710Executor) {
        ERC7710Executor._executeOnBehalf(smartAccount_, executions_);
    }

    function _executeOnBehalf(
        address smartAccount_,
        Execution memory execution_
    ) internal override(AdvancedTransactionExecutor, ERC7710Executor) {
        ERC7710Executor._executeOnBehalf(smartAccount_, execution_);
    }
}
