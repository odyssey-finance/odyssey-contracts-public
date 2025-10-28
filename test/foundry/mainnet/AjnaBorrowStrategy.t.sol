// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IAjnaPool} from "src/interfaces/external/ajna/erc20/IAjnaPool.sol";
import {Ajna} from "src/components/Ajna.sol";
import {AjnaBorrowStrategy} from "src/strategies/AjnaBorrowStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {MainnetTestHelper} from "../helpers/MainnetTestHelper.sol";
import {AjnaBorrowStrategyTestBase} from "../strategies/AjnaBorrowStrategyTestBase.t.sol";

contract AjnaBorrowStrategyTest is AjnaBorrowStrategyTestBase {
    Ajna ajna;

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return MainnetTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        ajna = new Ajna();
        strategy = new AjnaBorrowStrategy(swapAggregator, ajna, oracle);
    }

    function _customSetUp() internal override {
        oracle = new MasterOracleMock();
        swapper = new SwapperMock(oracle);

        ajnaPool = IAjnaPool(
            Addresses.AJNA_POOL_FACTORY.deployPool(address(Addresses.vaUSDC), address(Addresses.USDC), 0.04e18)
        );

        uint256 _poolLiquidity = 1_000_000e6;
        deal(address(Addresses.USDC), address(this), _poolLiquidity);
        Addresses.USDC.approve(address(ajnaPool), _poolLiquidity);
        ajnaPool.addQuoteToken(500_000e18, 4129, block.timestamp + 1000);

        DEPOSIT_TOKEN = Addresses.vaUSDC;
        BORROW_TOKEN = Addresses.USDC;

        AMOUNT_IN = 20_000e18;
        LEVERAGE_X = 1.5e18;

        MasterOracleMock(address(oracle)).updatePrice(address(Addresses.USDC), 1.001e18);
        MasterOracleMock(address(oracle)).updatePrice(
            address(Addresses.vaUSDC),
            oracle.quoteTokenToUsd(address(Addresses.USDC), Addresses.vaUSDC.pricePerShare())
        );

        deal(address(Addresses.USDC), address(swapper), 1_000_000e6);
        deal(address(Addresses.vaUSDC), address(swapper), 1_000_000e18);
    }
}
