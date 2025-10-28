// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20, ERC20, ERC4626} from "@openzeppelin/contracts/token/ERC20/extensions/ERC4626.sol";

contract ERC4626ProtocolMock is ERC4626 {
    IERC20 public rewardToken;
    mapping(address account => uint256 amount) public claimable;

    constructor(IERC20 asset_, IERC20 rewardToken_) ERC20("protocol", "PROTOCOL") ERC4626(asset_) {
        rewardToken = rewardToken_;
    }

    function updateClaimable(address account_, uint256 amount_) external {
        claimable[account_] = amount_;
    }

    function claim() external {
        uint _amount = claimable[msg.sender];
        claimable[msg.sender] = 0;
        rewardToken.transfer(msg.sender, _amount);
    }
}
