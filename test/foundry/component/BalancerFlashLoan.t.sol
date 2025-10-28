// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {FlashLoanExecutorMock} from "src/mock/FlashLoanExecutorMock.sol";
import {BalancerFlashLoan} from "src/components/flash-loan/BalancerFlashLoan.sol";
import {PlasmaAddresses as Addresses} from "../helpers/PlasmaAddresses.sol";

contract BalancerFlashLoan_Test is Test {
    FlashLoanExecutorMock borrower;
    BalancerFlashLoan balancerLender;

    function setUp() public {
        vm.createSelectFork(vm.envString("PLASMA_FORK_NODE_URL"), vm.envUint("PLASMA_FORK_BLOCK_NUMBER"));

        balancerLender = new BalancerFlashLoan(address(Addresses.BALANCER_VAULT));
        borrower = new FlashLoanExecutorMock(balancerLender);
    }

    function test_usdc() public {
        assertFalse(borrower.executed());
        borrower.start(address(Addresses.USDT0), 100e6);
        assertTrue(borrower.executed());
    }
}
