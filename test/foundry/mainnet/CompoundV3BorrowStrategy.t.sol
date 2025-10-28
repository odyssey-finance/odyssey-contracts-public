// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {CompoundV3} from "src/components/CompoundV3.sol";
import {CompoundV3BorrowStrategy} from "src/strategies/CompoundV3BorrowStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {MainnetTestHelper} from "../helpers/MainnetTestHelper.sol";
import {CompoundV3BorrowStrategyTestBase} from "../strategies/CompoundV3BorrowStrategyTestBase.t.sol";

contract CompoundV3BorrowStrategyTest is CompoundV3BorrowStrategyTestBase {
    CompoundV3 compoundV3;

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return MainnetTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        compoundV3 = new CompoundV3(Addresses.REWARDS);

        strategy = new CompoundV3BorrowStrategy(swapAggregator, compoundV3);
    }

    function _customSetUp() internal override {
        DEPOSIT_TOKEN = Addresses.WBTC;
        BORROW_TOKEN = Addresses.USDC;

        positionParams = abi.encode(abi.encode(DEPOSIT_TOKEN), abi.encode(Addresses.COMET, BORROW_TOKEN));

        AMOUNT_IN = 2e8;
        LEVERAGE_X = 1.5e18;

        oracle = Addresses.MASTER_ORACLE;
        swapper = new SwapperMock(oracle);

        deal(address(Addresses.USDC), address(swapper), 1_000_000e6);
        deal(address(Addresses.WBTC), address(swapper), 1_000e8);
    }

    function test_oracle() external view {
        address usdc = address(Addresses.USDC);
        address wbtc = address(Addresses.WBTC);

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quote(usdc, wbtc, 20_000e6),
            compoundV3.quote(Addresses.COMET, usdc, wbtc, 20_000e6),
            0.01e18
        );

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quoteTokenToUsd(wbtc, 0.5e8),
            compoundV3.quoteTokenToUsd(Addresses.COMET, wbtc, 0.5e8),
            0.01e18
        );
    }
}
