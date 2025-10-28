// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {Addresses} from "./Addresses.sol";
import {Delegation} from "src/dependencies/delegation-framework/utils/Types.sol";
import {EncoderLib} from "src/dependencies/delegation-framework/libraries/EncoderLib.sol";
import {Addresses} from "test/foundry/helpers/Addresses.sol";

contract DeleGatorHelper is Test {
    using MessageHashUtils for bytes32;

    function signHash(uint256 _privateKey, bytes32 _hash) public pure returns (bytes memory signature_) {
        (uint8 v_, bytes32 r_, bytes32 s_) = vm.sign(_privateKey, _hash);
        signature_ = abi.encodePacked(r_, s_, v_);
    }

    function signDelegation(
        uint256 privateKey_,
        Delegation memory delegation_
    ) public view returns (Delegation memory) {
        bytes32 _delegationHash = EncoderLib._getDelegationHash(delegation_);
        bytes32 _domainHash = Addresses.DELEGATION_MANAGER.getDomainHash();
        bytes32 _typedDataHash = MessageHashUtils.toTypedDataHash(_domainHash, _delegationHash);

        delegation_.signature = signHash(privateKey_, _typedDataHash);
        return delegation_;
    }
}
