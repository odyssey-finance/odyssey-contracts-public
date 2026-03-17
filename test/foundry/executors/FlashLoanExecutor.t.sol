// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Test, console} from "forge-std/Test.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {FlashLoanExecutorTestMock} from "src/mock/FlashLoanExecutorTestMock.sol";
import {SwapAggregator} from "src/components/SwapAggregator.sol";

contract FlashLoanExecutor_Test is Test {
    FlashLoanExecutorTestMock executor;
    SwapAggregator swapAggregator;

    address alice = address(0x123);
    address bob = address(0x456);

    function setUp() public {
        // Deploy swap aggregator (with dummy executors)
        swapAggregator = new SwapAggregator(
            address(0x1111111111111111111111111111111111111111),
            address(0),
            address(0),
            address(0),
            address(0)
        );

        // Deploy executor with empty lenders for basic tests
        FlashLoanExecutor.FlashLender[] memory lenders = new FlashLoanExecutor.FlashLender[](1);
        lenders[0] = FlashLoanExecutor.FlashLender({
            callbackSender: address(0x2222222222222222222222222222222222222222),
            component: address(0x3333333333333333333333333333333333333333)
        });

        executor = new FlashLoanExecutorTestMock(swapAggregator, lenders);
    }

    function test_receiveETH_duringFlashLoan() external {
        // Given: set alice as the active caller
        executor.setRefundAddress(alice);
        uint256 _balanceBefore = alice.balance;
        uint256 _ethAmount = 1 ether;

        // When: send ETH to executor
        (bool success, ) = address(executor).call{value: _ethAmount}("");
        assertTrue(success);

        // Then: ETH should be forwarded to alice
        assertEq(alice.balance, _balanceBefore + _ethAmount);
        assertEq(address(executor).balance, 0);
    }

    function test_receiveETH_revertsWhenNoActiveFlashLoan() external {
        // Given: no active flash loan (_caller is zero)
        assertEq(executor.getRefundAddress(), address(0));

        // When/Then: sending ETH should revert
        vm.expectRevert(FlashLoanExecutor.NativeTransferNotAllowed.selector);
        (bool success, ) = address(executor).call{value: 1 ether}("");
        // success would be false here, but vm.expectRevert already validated the revert
        // using assert here to satisfy the linter
        assertTrue(success);
    }
}
