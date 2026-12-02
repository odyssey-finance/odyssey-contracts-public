// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

contract SwapExecutorMock {
    function executeSwap(IERC20 tokenIn_, address from_, IERC20 tokenOut_, uint256 amountOut_, address to_) external {
        tokenIn_.transferFrom(from_, address(this), tokenIn_.allowance(from_, address(this)));
        tokenOut_.transfer(to_, amountOut_);
    }
}
