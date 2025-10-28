// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {AaveV3} from "src/components/AaveV3.sol";
import {AaveV3BorrowStrategy} from "src/strategies/AaveV3BorrowStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {PlasmaAddresses as Addresses} from "../helpers/PlasmaAddresses.sol";
import {AaveV3BorrowStrategyTestBase} from "../strategies/AaveV3BorrowStrategyTestBase.t.sol";
import {PlasmaTestHelper} from "../helpers/PlasmaTestHelper.sol";

contract AaveV3BorrowStrategyTest is AaveV3BorrowStrategyTestBase {
    AaveV3 aaveV3;

    function _forkSetUp() internal override {
        vm.createSelectFork(vm.envString("PLASMA_FORK_NODE_URL"), vm.envUint("PLASMA_FORK_BLOCK_NUMBER"));
    }

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return PlasmaTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        aaveV3 = new AaveV3(Addresses.AAVE_V3_POOL_ADDRESS_PROVIDER);
        strategy = new AaveV3BorrowStrategy(swapAggregator, aaveV3);
    }

    function _customSetUp() internal override {
        DEPOSIT_TOKEN = Addresses.WETH;
        BORROW_TOKEN = Addresses.USDT0;

        AMOUNT_IN = 10e18;
        LEVERAGE_X = 1.5e18;

        oracle = Addresses.MASTER_ORACLE;
        swapper = new SwapperMock(oracle);

        deal(address(DEPOSIT_TOKEN), address(swapper), 100e18);
        deal(address(BORROW_TOKEN), address(swapper), 100_000e6);
    }

    function _assertsAfterOpening() internal view override {
        assertEq(position.collateralFactor(), 0.805e18, "CF");
        assertApproxEqAbs(position.interestRate(), 0.05e18, 0.01e18, "IR");
        assertApproxEqAbs(position.healthFactor(), 4.1e18, 0.1e18, "HF");
    }

    function test_oracle() external view {
        address usdt0 = address(Addresses.USDT0);
        address weth = address(Addresses.WETH);

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quote(usdt0, weth, 4_000e6),
            aaveV3.quote(usdt0, weth, 4_000e6),
            0.01e18
        );

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quoteTokenToUsd(weth, 2e8),
            aaveV3.quoteTokenToUsd(weth, 2e8),
            0.01e18
        );
    }
}
