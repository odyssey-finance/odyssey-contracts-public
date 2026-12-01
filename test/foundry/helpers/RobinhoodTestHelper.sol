// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {MorphoFlashLoan} from "src/components/flash-loan/MorphoFlashLoan.sol";
import {RobinhoodAddresses as Addresses} from "./RobinhoodAddresses.sol";

library RobinhoodTestHelper {
    /// @dev Morpho is the only flash-loan source on this chain (no Aave V3, Balancer or UniswapV2)
    function prepareFlashLenders() internal returns (FlashLoanExecutor.FlashLender[] memory) {
        MorphoFlashLoan morphoFlashLoan = new MorphoFlashLoan(address(Addresses.MORPHO));

        FlashLoanExecutor.FlashLender[] memory _lenders = new FlashLoanExecutor.FlashLender[](1);
        _lenders[0] = FlashLoanExecutor.FlashLender(address(Addresses.MORPHO), address(morphoFlashLoan));

        return _lenders;
    }
}
