// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {MessageHashUtils} from "@openzeppelin/contracts/utils/cryptography/MessageHashUtils.sol";
import {PackedUserOperation} from "kernel/interfaces/PackedUserOperation.sol";
import {IKernel, IKernelFactory} from "src/interfaces/external/IKernel.sol";
import {MODULE_TYPE_EXECUTOR} from "kernel/types/Constants.sol";
import {ValidatorLib} from "kernel/utils/ValidationTypeLib.sol";
import {Addresses} from "./Addresses.sol";

contract KernelHelper is Test {
    using MessageHashUtils for bytes32;

    bytes32 public constant WALLET_NONCE_KEY = 0;

    function signMessage(
        address smartAccount_,
        uint256 privateKey_,
        bytes32 hash_
    ) public view returns (bytes memory _signature) {
        bytes32 wrappedHash = keccak256(abi.encode(keccak256("Kernel(bytes32 hash)"), hash_));
        bytes32 _nameHash = keccak256(bytes("Kernel"));
        bytes32 _versionHash = keccak256(bytes("0.3.3"));
        bytes32 typeHash = keccak256(
            "EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"
        );

        bytes32 _kernelDomainSeparator = keccak256(
            abi.encode(typeHash, _nameHash, _versionHash, block.chainid, smartAccount_)
        );
        bytes32 _wrappedHash = keccak256(abi.encodePacked("\x19\x01", _kernelDomainSeparator, wrappedHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(privateKey_, _wrappedHash);
        _signature = abi.encodePacked(r, s, v);
        _signature = abi.encodePacked(hex"00", _signature);
    }

    function getNonce(address smartAccount_) external view returns (uint256) {
        return Addresses.ENTRYPOINT.getNonce(smartAccount_, 0);
    }

    function buildInitData(address owner_) public pure returns (bytes memory initData_) {
        return
            abi.encodeWithSelector(
                IKernel.initialize.selector,
                ValidatorLib.validatorToIdentifier(Addresses.ECDSA_VALIDATOR),
                address(0), // hook
                abi.encodePacked(owner_), // validatorData
                hex"", // hookData
                new bytes[](0)
            );
    }

    function getSmartAccount(address owner_) public view returns (address) {
        return Addresses.KERNEL_FACTORY.getAddress(buildInitData(owner_), WALLET_NONCE_KEY);
    }

    function buildOperation(
        address owner_,
        uint256 ownerPrivKey_,
        uint256 nonce_,
        bytes memory calldata_
    ) public view returns (PackedUserOperation memory _op) {
        address smartAccount = getSmartAccount(owner_);

        bytes memory _initCode = bytes("");

        if (nonce_ == 0 && smartAccount.code.length == 0) {
            _initCode = abi.encodePacked(
                Addresses.KERNEL_FACTORY,
                abi.encodeWithSelector(IKernelFactory.createAccount.selector, buildInitData(owner_), WALLET_NONCE_KEY)
            );
        }

        _op = PackedUserOperation({
            sender: smartAccount,
            nonce: nonce_,
            initCode: _initCode,
            callData: calldata_,
            accountGasLimits: bytes32(abi.encodePacked(uint128(1e6), uint128(2.2e6))), // verificationGasLimit+callGasLimit
            preVerificationGas: 1e6,
            gasFees: bytes32(abi.encodePacked(uint128(1), uint128(0))), // maxPriorityFeePerGas+maxFeePerGas
            paymasterAndData: bytes(""),
            signature: bytes("")
        });

        bytes32 _opHash = Addresses.ENTRYPOINT.getUserOpHash(_op).toEthSignedMessageHash();
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(ownerPrivKey_, _opHash);

        bytes memory signature = abi.encodePacked(r, s, v);
        _op.signature = signature;
    }

    function getInstallModuleCallData(address module_) public pure returns (bytes memory) {
        return
            abi.encodeWithSelector(
                IKernel.installModule.selector,
                MODULE_TYPE_EXECUTOR,
                address(module_),
                abi.encodePacked(address(0), abi.encode(abi.encodePacked("executorData"), abi.encodePacked("")))
            );
    }

    function installModule(address owner_, uint256 privateKey_, address module_) public {
        address smartAccount = getSmartAccount(owner_);

        bytes memory _installModuleCallData = getInstallModuleCallData(module_);

        PackedUserOperation memory _op = buildOperation({
            owner_: owner_,
            ownerPrivKey_: privateKey_,
            nonce_: Addresses.ENTRYPOINT.getNonce(smartAccount, 0),
            calldata_: _installModuleCallData
        });

        PackedUserOperation[] memory ops = new PackedUserOperation[](1);
        ops[0] = _op;

        Addresses.ENTRYPOINT.handleOps(ops, payable(smartAccount));
    }
}
