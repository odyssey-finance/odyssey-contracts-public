// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {EnumerableSet} from "@openzeppelin/contracts/utils/structs/EnumerableSet.sol";
import {ICreateX} from "src/interfaces/external/ICreateX.sol";

/// @title Odyssey create3 deployer contract
/// @dev Allows having createx permissioned addresses dissociated from an unique EOA
contract Deployer3 is Ownable {
    using EnumerableSet for EnumerableSet.AddressSet;

    ICreateX constant CREATEX = ICreateX(0xba5Ed099633D3B313e4D5F7bdc1305d3c28ba5Ed);

    EnumerableSet.AddressSet _callers;

    error InvalidCaller();
    error CouldNotAddCaller();
    error CouldNotRemoveCaller();

    modifier onlyCaller() {
        if (!_callers.contains(msg.sender)) revert InvalidCaller();
        _;
    }

    constructor(address safe_) Ownable(safe_) {}

    /// @notice Deploy a contract
    /// @param salt_ The salt
    /// @param initCode_ The target contract's init code
    /// @return the address of the deployed contract
    function deploy(string memory salt_, bytes memory initCode_) external payable onlyCaller returns (address) {
        bytes32 _salt = _toCreateXSalt(salt_);
        return CREATEX.deployCreate3{value: msg.value}(_salt, initCode_);
    }

    /// @notice Compute the create3 address for a given salt
    /// @param salt_ The salt
    /// @return the computed address
    function computeAddress(string memory salt_) external view returns (address) {
        bytes32 _salt = _toCreateXSalt(salt_);
        bytes32 _guardedSalt = _efficientHash({a: bytes32(uint256(uint160(address(this)))), b: _salt});
        return CREATEX.computeCreate3Address(_guardedSalt);
    }

    /// @notice Get the allowed callers list
    function callers() external view returns (address[] memory) {
        return _callers.values();
    }

    /// @notice Add an address as an allowed caller
    function addCaller(address caller_) external onlyOwner {
        if (!_callers.add(caller_)) revert CouldNotAddCaller();
    }

    /// @notice Remote an address from the allowed callers list
    function removeCaller(address caller_) external onlyOwner {
        if (!_callers.add(caller_)) revert CouldNotRemoveCaller();
    }

    /// @dev Parse string salt to CreateX's salt format
    /// @param salt_ The salt string
    /// @return _salt CreateX salt
    function _toCreateXSalt(string memory salt_) private view returns (bytes32 _salt) {
        // The actual CreateX's salt has 32 bytes and holds some setup
        // 20 bytes: if non-zero, introduces the sender's address to the actual salt (permissioned)
        //  1 byte : if true, the chainId will be added to the actual salt ensuring unique address per chain
        // 11 bytes: the first 11 bytes from the user's salt hash
        bytes memory _inBytes = abi.encodePacked(address(this), hex"00", bytes11(keccak256(abi.encodePacked(salt_))));

        assembly {
            _salt := mload(add(_inBytes, 32))
        }
    }

    /// @dev Returns the `keccak256` hash of `a` and `b` after concatenation.
    /// @param a The first 32-byte value to be concatenated and hashed.
    /// @param b The second 32-byte value to be concatenated and hashed.
    /// @return hash The 32-byte `keccak256` hash of `a` and `b`.
    function _efficientHash(bytes32 a, bytes32 b) private pure returns (bytes32 hash) {
        assembly ("memory-safe") {
            mstore(0x00, a)
            mstore(0x20, b)
            hash := keccak256(0x00, 0x40)
        }
    }
}
