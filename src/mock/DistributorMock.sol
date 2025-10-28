// SPDX-License-Identifier: MIT

pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IDistributor} from "../interfaces/external/IMerkl.sol";

contract DistributorMock is IDistributor {
    function claim(
        address[] calldata users,
        address[] calldata tokens,
        uint256[] calldata amounts,
        bytes32[][] calldata /*proofs*/
    ) external {
        for (uint256 i = 0; i < users.length; i++) {
            IERC20(tokens[i]).transfer(users[i], amounts[i]);
        }
    }
}
