// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC1271} from "@openzeppelin/contracts/interfaces/IERC1271.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {ExecLib} from "kernel/utils/ExecLib.sol";
import {Execution} from "kernel/types/Structs.sol";
import {ModeLib} from "@erc7579/lib/ModeLib.sol";
import {IDelegationManager} from "src/interfaces/external/IMetaMask.sol";
import {Delegation, ModeCode} from "src/dependencies/delegation-framework/utils/Types.sol";
import {EncoderLib} from "src/dependencies/delegation-framework/libraries/EncoderLib.sol";
import {ERC1271_MAGICVALUE} from "kernel/types/Constants.sol";

/**
 * @title Flash-loan executor using ERC-7710 (Delegation Manager)
 */
abstract contract ERC7710Executor {
    IDelegationManager immutable delegationManager;

    mapping(address delegator => Delegation) public delegations;

    error InvalidDelegator();
    error InvalidDelegate();
    error InvalidAuthority();
    error InvalidSigner();
    error DelegationNotFound();

    constructor(address delegationManager_) {
        delegationManager = IDelegationManager(delegationManager_);
    }

    /*//////////////////////////////////////////////////////////////
                          AUTHORIZATION LOGIC
    //////////////////////////////////////////////////////////////*/

    /// @notice Validate and store `Delegation`
    function authorize(Delegation calldata delegation_) external payable virtual {
        if (delegation_.delegator != msg.sender) revert InvalidDelegator();
        if (delegation_.delegate != address(this)) revert InvalidDelegate();
        if (delegation_.authority != delegationManager.ROOT_AUTHORITY()) revert InvalidAuthority();

        bytes32 _delegationHash = EncoderLib._getDelegationHash(delegation_);
        bytes32 _typedDataHash = MessageHashUtils.toTypedDataHash(delegationManager.getDomainHash(), _delegationHash);

        if (delegation_.delegator.code.length == 0) {
            // Validate delegation if it's an EOA
            address _signer = ECDSA.recover(_typedDataHash, delegation_.signature);
            if (_signer != delegation_.delegator) revert InvalidSigner();
        } else {
            // Validate delegation if it's a contract
            bytes32 result_ = IERC1271(delegation_.delegator).isValidSignature(_typedDataHash, delegation_.signature);
            if (result_ != ERC1271_MAGICVALUE) revert InvalidSigner();
        }

        delegations[delegation_.delegator] = delegation_;
    }

    /// @notice Revoke the `Delegation`
    function revoke() external payable virtual {
        address _delegator = msg.sender;
        delete delegations[_delegator];
    }

    /*//////////////////////////////////////////////////////////////
                               OVERRIDEN
    //////////////////////////////////////////////////////////////*/

    function _revertIfNotAuthorized(address smartAccount_) internal view virtual {
        Delegation memory _delegation = delegations[smartAccount_];
        if (_delegation.delegator == address(0)) revert DelegationNotFound();
    }

    /// @dev It'll revert if any execution fails
    function _executeOnBehalf(address smartAccount_, Execution[] memory executions_) internal virtual {
        Delegation[] memory _delegations = new Delegation[](1);
        _delegations[0] = delegations[address(smartAccount_)];

        bytes[] memory _permissionContexts = new bytes[](1);
        _permissionContexts[0] = abi.encode(_delegations);

        ModeCode[] memory simpleBatch = new ModeCode[](1);
        simpleBatch[0] = ModeLib.encodeSimpleBatch();

        bytes[] memory _executionCallDatas = new bytes[](1);
        _executionCallDatas[0] = ExecLib.encodeBatch(executions_);
        delegationManager.redeemDelegations(_permissionContexts, simpleBatch, _executionCallDatas);
    }

    /// @dev It'll revert if execution fails
    function _executeOnBehalf(address smartAccount_, Execution memory execution_) internal virtual {
        Delegation[] memory _delegations = new Delegation[](1);
        _delegations[0] = delegations[address(smartAccount_)];

        bytes[] memory _permissionContexts = new bytes[](1);
        _permissionContexts[0] = abi.encode(_delegations);

        ModeCode[] memory simpleSingle = new ModeCode[](1);
        simpleSingle[0] = ModeLib.encodeSimpleSingle();

        bytes[] memory _executionCallDatas = new bytes[](1);
        _executionCallDatas[0] = ExecLib.encodeSingle(execution_.target, execution_.value, execution_.callData);
        delegationManager.redeemDelegations(_permissionContexts, simpleSingle, _executionCallDatas);
    }

    /// @dev It'll revert if execution fails
    function _executeSingleOnBehalf(address smartAccount_, Execution memory execution_) internal virtual {
        Delegation[] memory _delegations = new Delegation[](1);
        _delegations[0] = delegations[address(smartAccount_)];

        bytes[] memory _permissionContexts = new bytes[](1);
        _permissionContexts[0] = abi.encode(_delegations);

        ModeCode[] memory simpleSingle = new ModeCode[](1);
        simpleSingle[0] = ModeLib.encodeSimpleSingle();

        bytes[] memory _executionCallDatas = new bytes[](1);
        _executionCallDatas[0] = ExecLib.encodeSingle(execution_.target, execution_.value, execution_.callData);
        delegationManager.redeemDelegations(_permissionContexts, simpleSingle, _executionCallDatas);
    }
}
