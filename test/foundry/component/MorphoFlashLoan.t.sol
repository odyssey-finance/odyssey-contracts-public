// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {FlashLoanExecutorMock} from "src/mock/FlashLoanExecutorMock.sol";
import {MorphoFlashLoan} from "src/components/flash-loan/MorphoFlashLoan.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";

contract MorphoFlashLoan_Test is Test {
    FlashLoanExecutorMock borrower;
    MorphoFlashLoan morphoLender;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        morphoLender = new MorphoFlashLoan(address(Addresses.MORPHO));
        borrower = new FlashLoanExecutorMock(morphoLender);
    }

    function test_usdc() public {
        assertFalse(borrower.executed());
        borrower.start(address(Addresses.USDC), 100e6);
        assertTrue(borrower.executed());
    }
}
