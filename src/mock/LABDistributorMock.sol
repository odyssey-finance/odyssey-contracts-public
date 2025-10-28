// SPDX-License-Identifier: UNLICENSED

pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ILABDistributor} from "../interfaces/external/ILayerBank.sol";

contract LABDistributorMock is ILABDistributor {
    address public immutable LAB;

    constructor(address lab_) {
        LAB = lab_;
    }

    function claim(address[] calldata /*markets_*/, address receiver_) external {
        IERC20(LAB).transfer(receiver_, IERC20(LAB).balanceOf(address(this)));
    }

    function accuredLAB(address[] calldata /*markets*/, address /*account*/) external view returns (uint) {
        return IERC20(LAB).balanceOf(address(this));
    }

    function notifySupplyUpdated(address market, address user) external {}

    function notifyBorrowUpdated(address market, address user) external {}

    function notifyTransferred(address qToken, address sender, address receiver) external {}
}
