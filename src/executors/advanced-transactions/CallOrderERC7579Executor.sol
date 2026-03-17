// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Execution} from "kernel/types/Structs.sol";
import {AdvancedTransactionExecutor} from "./AdvancedTransactionExecutor.sol";
import {CallOrderExecutor} from "./CallOrderExecutor.sol";
import {ERC7579Executor} from "src/executors/ERC7579Executor.sol";

contract CallOrderERC7579Executor is CallOrderExecutor, ERC7579Executor {
    constructor(address owner_) CallOrderExecutor(owner_) {}

    function _revertIfNotAuthorized(
        address smartAccount_
    ) internal view override(AdvancedTransactionExecutor, ERC7579Executor) {
        ERC7579Executor._revertIfNotAuthorized(smartAccount_);
    }

    function _executeOnBehalf(
        address smartAccount_,
        Execution[] memory executions_
    ) internal override(AdvancedTransactionExecutor, ERC7579Executor) {
        ERC7579Executor._executeOnBehalf(smartAccount_, executions_);
    }

    function _executeOnBehalf(
        address smartAccount_,
        Execution memory execution_
    ) internal override(AdvancedTransactionExecutor, ERC7579Executor) {
        ERC7579Executor._executeOnBehalf(smartAccount_, execution_);
    }

    /*//////////////////////////////////////////////////////////////////////////
                                     METADATA
    //////////////////////////////////////////////////////////////////////////*/

    /// @notice The name of the module
    function name() external pure returns (string memory) {
        return "CallOrderERC7579Executor";
    }

    /// @notice The version of the module
    function version() external pure returns (string memory) {
        return "0.0.1";
    }
}
