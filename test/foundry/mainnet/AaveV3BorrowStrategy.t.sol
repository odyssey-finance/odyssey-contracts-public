// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {AaveV3} from "src/components/AaveV3.sol";
import {AaveV3BorrowStrategy} from "src/strategies/AaveV3BorrowStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {MainnetTestHelper} from "../helpers/MainnetTestHelper.sol";
import {AaveV3BorrowStrategyTestBase} from "../strategies/AaveV3BorrowStrategyTestBase.t.sol";

contract AaveV3BorrowStrategyTest is AaveV3BorrowStrategyTestBase {
    AaveV3 aaveV3;

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return MainnetTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        aaveV3 = new AaveV3(Addresses.AAVE_V3_POOL_ADDRESS_PROVIDER);
        strategy = new AaveV3BorrowStrategy(swapAggregator, aaveV3);
    }

    function _customSetUp() internal override {
        DEPOSIT_TOKEN = Addresses.WBTC;
        BORROW_TOKEN = Addresses.USDC;

        AMOUNT_IN = 2.5e8;
        LEVERAGE_X = 1.5e18;

        oracle = Addresses.MASTER_ORACLE;
        swapper = new SwapperMock(oracle);

        deal(address(Addresses.USDC), address(swapper), 1_000_000e6);
        deal(address(Addresses.WBTC), address(swapper), 1_000e8);
    }

    function _assertsAfterOpening() internal view override {
        assertEq(position.collateralFactor(), 0.73e18, "CF");
        assertApproxEqAbs(position.interestRate(), 0.05e18, 0.01e18, "IR");
        assertApproxEqAbs(position.healthFactor(), 3.9e18, 0.1e18, "HF");
    }

    function test_oracle() external view {
        address usdc = address(Addresses.USDC);
        address wbtc = address(Addresses.WBTC);

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quote(usdc, wbtc, 20_000e6),
            aaveV3.quote(usdc, wbtc, 20_000e6),
            0.01e18
        );

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quoteTokenToUsd(wbtc, 2e8),
            aaveV3.quoteTokenToUsd(wbtc, 2e8),
            0.01e18
        );
    }
}
