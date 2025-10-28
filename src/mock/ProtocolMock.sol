// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

contract ProtocolMock {
    using SafeERC20 for IERC20;

    // Note: Using these tokens as reward because we already have msUSD->vaUSDC and USDC->vaUSDC swapper routings
    IERC20 public constant msUSD = IERC20(0xab5eB14c09D416F0aC63661E57EDB7AEcDb9BEfA);
    IERC20 public constant USDC = IERC20(0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48);

    address collateral;

    function deployPosition(
        address collateral_,
        address /*borrow_*/,
        uint amountIn_,
        uint /*x_*/
    ) external returns (uint _positionId) {
        IERC20(collateral_).safeTransferFrom(msg.sender, address(this), amountIn_);
        collateral = collateral_;
        return 1;
    }

    function closePosition(uint /*positionId_*/) external {
        IERC20(collateral).safeTransfer(msg.sender, IERC20(collateral).balanceOf(address(this)));
    }

    function deposit(uint /*positionId_*/, uint amountIn_) external {
        IERC20(collateral).safeTransferFrom(msg.sender, address(this), amountIn_);
    }

    function withdraw(uint /*positionId_*/, uint amountOut_) external {
        IERC20(collateral).safeTransfer(msg.sender, amountOut_);
    }

    function claimable() external view returns (IERC20[] memory tokens_, uint256[] memory amounts_) {
        tokens_ = new IERC20[](2);
        tokens_[0] = msUSD;
        tokens_[1] = USDC;

        amounts_ = new uint256[](2);
        amounts_[0] = msUSD.balanceOf(address(this));
        amounts_[1] = USDC.balanceOf(address(this));
    }

    function claim() external {
        msUSD.transfer(msg.sender, msUSD.balanceOf(address(this)));
        USDC.transfer(msg.sender, USDC.balanceOf(address(this)));
    }
}
