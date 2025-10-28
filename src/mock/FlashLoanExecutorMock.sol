// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {IERC3156FlashBorrower} from "@openzeppelin/contracts/interfaces/IERC3156FlashBorrower.sol";
import {IERC3156FlashLender} from "@openzeppelin/contracts/interfaces/IERC3156FlashLender.sol";
import {ERC3156Lib} from "src/libraries/ERC3156Lib.sol";

contract FlashLoanExecutorMock is IERC3156FlashBorrower, Test {
    using Address for address;

    IERC3156FlashLender immutable LENDER;
    bool public executed;

    constructor(IERC3156FlashLender lender_) {
        LENDER = lender_;
    }

    function start(address token, uint amount) external {
        address(LENDER).functionDelegateCall(
            abi.encodeCall(IERC3156FlashLender.flashLoan, (this, token, amount, hex"00"))
        );
    }

    function onFlashLoan(
        address /*initiator*/,
        address token,
        uint256 amount,
        uint256 fee,
        bytes calldata /*data*/
    ) external returns (bytes32) {
        executed = true;
        if (fee > 0) {
            deal(token, address(this), amount + fee);
        }
        return ERC3156Lib.CALLBACK_SUCCESS;
    }

    /*//////////////////////////////////////////////////////////////
                                FALLBACK
    //////////////////////////////////////////////////////////////*/

    /// @dev Redirects flash loan callback data to the initiator component
    fallback() external virtual {
        _delegate(address(LENDER));
    }

    /// @dev Delegates the current call to `target_`.
    /// Note: Copied from `openzeppelin-contracts/contracts/proxy/Proxy.sol`
    function _delegate(address target_) internal virtual {
        assembly {
            // Copy msg.data. We take full control of memory in this inline assembly
            // block because it will not return to Solidity code. We overwrite the
            // Solidity scratch pad at memory position 0.
            calldatacopy(0, 0, calldatasize())

            // Call the target.
            // out and outsize are 0 because we don't know the size yet.
            let result := delegatecall(gas(), target_, 0, calldatasize(), 0, 0)

            // Copy the returned data.
            returndatacopy(0, 0, returndatasize())

            switch result
            // delegatecall returns 0 on error.
            case 0 {
                revert(0, returndatasize())
            }
            default {
                return(0, returndatasize())
            }
        }
    }
}
