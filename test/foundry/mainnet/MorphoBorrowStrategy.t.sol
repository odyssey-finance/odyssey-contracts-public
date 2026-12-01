// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Morpho} from "src/components/Morpho.sol";
import {MorphoBorrowStrategy} from "src/strategies/MorphoBorrowStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {MainnetTestHelper} from "../helpers/MainnetTestHelper.sol";
import {MorphoBorrowStrategyTestBase} from "../strategies/MorphoBorrowStrategyTestBase.t.sol";

contract MorphoBorrowStrategyTest is MorphoBorrowStrategyTestBase {
    function _deployStrategyImpl() internal override {
        Morpho morpho = new Morpho(Addresses.MORPHO);
        strategy = new MorphoBorrowStrategy(morpho);
    }

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return MainnetTestHelper.prepareFlashLenders();
    }

    function _assertMarketParams(uint256 collateralFactor_, uint256 interestRate_) internal view override {
        assertEq(collateralFactor_, 0.915e18);
        assertApproxEqAbs(interestRate_, 0.008e18, 0.001e18);
    }

    function _customSetUp() internal override {
        MARKET_ID = 0x3c16c2d107caade490b1d513ccc54cbd06a30f20ad6a9aaad8c744413872514a;

        DEPOSIT_TOKEN = Addresses.ynETHx;
        BORROW_TOKEN = Addresses.wstETH;

        AMOUNT_IN = 1e18;
        LEVERAGE_X = 1.5e18;

        oracle = Addresses.MASTER_ORACLE;
        swapper = new SwapperMock(oracle);

        deal(address(DEPOSIT_TOKEN), address(swapper), 10e18);
        deal(address(BORROW_TOKEN), address(swapper), 10e18);
    }
}
