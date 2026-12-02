// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";

contract SwapAggregatorExecutorMock is Test {
    uint256 public nativeEthPositiveSlippageAmount;

    /// @dev The swap function does no action, just might refund native-ETH
    function swap() external payable returns (uint256 _amountIn, uint256 _amountOut) {
        if (nativeEthPositiveSlippageAmount > 0) {
            deal(address(this), nativeEthPositiveSlippageAmount);
            (bool sent, ) = msg.sender.call{value: nativeEthPositiveSlippageAmount}("");
            require(sent, "SwapAggregatorExecutorMock: eth transfer failed");
        }
    }

    function updateNativeEthPositiveSlippageAmount(uint256 nativeEthPositiveSlippageAmount_) public {
        nativeEthPositiveSlippageAmount = nativeEthPositiveSlippageAmount_;
    }
}
