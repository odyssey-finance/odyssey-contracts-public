// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {AaveV3FlashLoan} from "src/components/flash-loan/AaveV3FlashLoan.sol";
import {PlasmaAddresses as Addresses} from "./PlasmaAddresses.sol";

library PlasmaTestHelper {
    function prepareFlashLenders() internal returns (FlashLoanExecutor.FlashLender[] memory) {
        AaveV3FlashLoan aaveV3FlashLoan = new AaveV3FlashLoan(address(Addresses.AAVE_V3_POOL_ADDRESS_PROVIDER));

        FlashLoanExecutor.FlashLender[] memory _lenders = new FlashLoanExecutor.FlashLender[](1);
        _lenders[0] = FlashLoanExecutor.FlashLender(address(Addresses.AAVE_V3_POOL), address(aaveV3FlashLoan));

        return _lenders;
    }
}
