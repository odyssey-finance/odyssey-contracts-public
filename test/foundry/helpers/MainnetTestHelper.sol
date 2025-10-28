// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {DyDxFlashLoan} from "src/components/flash-loan/DyDxFlashLoan.sol";
import {AaveV3FlashLoan} from "src/components/flash-loan/AaveV3FlashLoan.sol";
import {MorphoFlashLoan} from "src/components/flash-loan/MorphoFlashLoan.sol";
import {MainnetAddresses as Addresses} from "./MainnetAddresses.sol";

library MainnetTestHelper {
    // Prepare the flash lenders using addresses from MainnetAddresses
    function prepareFlashLenders() internal returns (FlashLoanExecutor.FlashLender[] memory) {
        DyDxFlashLoan dydxFlashLoan = new DyDxFlashLoan();
        AaveV3FlashLoan aaveV3FlashLoan = new AaveV3FlashLoan(address(Addresses.AAVE_V3_POOL_ADDRESS_PROVIDER));
        MorphoFlashLoan morphoFlashLoan = new MorphoFlashLoan(address(Addresses.MORPHO));

        FlashLoanExecutor.FlashLender[] memory _lenders = new FlashLoanExecutor.FlashLender[](3);
        _lenders[0] = FlashLoanExecutor.FlashLender(Addresses.DYDX_SOLO, address(dydxFlashLoan));
        _lenders[1] = FlashLoanExecutor.FlashLender(address(Addresses.AAVE_V3_POOL), address(aaveV3FlashLoan));
        _lenders[2] = FlashLoanExecutor.FlashLender(address(Addresses.MORPHO), address(morphoFlashLoan));

        return _lenders;
    }
}
