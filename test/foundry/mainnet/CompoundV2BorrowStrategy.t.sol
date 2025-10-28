// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {CompoundV2} from "src/components/CompoundV2.sol";
import {CompoundV2BorrowStrategy} from "src/strategies/CompoundV2BorrowStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {MainnetTestHelper} from "../helpers/MainnetTestHelper.sol";
import {CompoundV2BorrowStrategyTestBase} from "../strategies/CompoundV2BorrowStrategyTestBase.t.sol";

contract CompoundV2BorrowStrategyTest is CompoundV2BorrowStrategyTestBase {
    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return MainnetTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        CompoundV2 compoundV2 = new CompoundV2(Addresses.WETH);
        strategy = new CompoundV2BorrowStrategy(swapAggregator, compoundV2, oracle);
    }

    function _customSetUp() internal override {
        oracle = new MasterOracleMock();
        swapper = new SwapperMock(oracle);

        DEPOSIT_TOKEN = Addresses.WETH;
        BORROW_TOKEN = Addresses.USDC;
        positionParams = abi.encode(abi.encode(DEPOSIT_TOKEN), abi.encode(Addresses.cETH, Addresses.cUSDC));

        AMOUNT_IN = 10e18;
        LEVERAGE_X = 1.5e18;

        MasterOracleMock(address(oracle)).updatePrice(address(DEPOSIT_TOKEN), 3_000e18);
        MasterOracleMock(address(oracle)).updatePrice(address(BORROW_TOKEN), 0.9926e18);

        deal(address(DEPOSIT_TOKEN), address(swapper), 1_000_000e18);
        deal(address(BORROW_TOKEN), address(swapper), 1_000_000e6);
    }
}
