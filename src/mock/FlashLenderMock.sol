// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC3156FlashLender} from "@openzeppelin/contracts/interfaces/IERC3156FlashLender.sol";
import {IERC3156FlashBorrower} from "@openzeppelin/contracts/interfaces/IERC3156FlashBorrower.sol";

interface IMockFlashBorrower {
    function onMockFlashLoan(
        address /*receiver*/,
        address token,
        uint256 amount,
        uint256 fee,
        bytes calldata data
    ) external;
}

contract FlashLenderMock is IERC3156FlashLender, Test {
    using Address for address payable;

    uint256 public feeBps;

    function maxFlashLoan(address token) public view returns (uint256) {
        return IERC20(token).balanceOf(address(this));
    }

    function flashFee(address /*token*/, uint256 amount) public view returns (uint256) {
        return (amount * feeBps) / 100_00;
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

        uint256 fee = flashFee(token, amount);

        IERC20(token).transfer(address(receiver), amount);

        IMockFlashBorrower(msg.sender).onMockFlashLoan(address(this), address(token), amount, fee, data);

        IERC20(token).transferFrom(address(receiver), address(this), amount + fee);

        return true;
    }

    function updateFeeBps(uint256 feeBps_) public {
        feeBps = feeBps_;
    }
}
