// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {AaveV3FlashLoan} from "src/components/flash-loan/AaveV3FlashLoan.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";

contract AaveV3FlashLoan_Test is Test {
    AaveV3FlashLoan aaveLender;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        aaveLender = new AaveV3FlashLoan(address(Addresses.AAVE_V3_POOL_ADDRESS_PROVIDER));
    }

    function test_fee() public {
        // Note: Test case from https://github.com/odyssey-finance/odyssey-contracts/issues/723
        uint256 fee = aaveLender.flashFee(address(Addresses.USDT), 13168246039848974632448);
        assertEq(fee, 6584123019924487317);
    }
}
