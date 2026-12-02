// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC3156FlashLender} from "@openzeppelin/contracts/interfaces/IERC3156FlashLender.sol";
import {IERC3156FlashBorrower} from "@openzeppelin/contracts/interfaces/IERC3156FlashBorrower.sol";
import {ERC3156Lib} from "src/libraries/ERC3156Lib.sol";

interface IMockFlashBorrower {
    function onMockFlashLoan(
        address /*receiver*/,
        address token,
        uint256 amount,
        uint256 fee,
        bytes calldata data
    ) external;
}

contract FlashLoanComponentMock is IERC3156FlashLender, IMockFlashBorrower {
    using Address for address payable;

    IERC3156FlashLender immutable lender;

    error CallbackFailed();

    constructor(IERC3156FlashLender lender_) {
        lender = lender_;
    }

    function maxFlashLoan(address token) public view returns (uint256) {
        return lender.maxFlashLoan(token);
    }

    function flashFee(address token, uint256 amount) public view returns (uint256) {
        return lender.flashFee(token, amount);
    }

    function flashLoan(
        IERC3156FlashBorrower receiver,
        address token,
        uint256 amount,
        bytes calldata data
    ) external returns (bool) {
        if (maxFlashLoan(address(token)) < amount) {
            return false;
        }

        lender.flashLoan(receiver, token, amount, data);

        return true;
    }

    function onMockFlashLoan(
        address /*receiver*/,
        address token,
        uint256 amount,
        uint256 fee,
        bytes calldata data
    ) external {
        if (
            IERC3156FlashBorrower(address(this)).onFlashLoan(address(this), address(token), amount, fee, data) !=
            ERC3156Lib.CALLBACK_SUCCESS
        ) revert CallbackFailed();

        IERC20(token).approve(address(lender), amount + fee);
    }
}
