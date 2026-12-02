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

        strategy = new CompoundV3BorrowStrategy(compoundV3);
    }

    function _customSetUp() internal override {
        DEPOSIT_TOKEN = Addresses.WBTC;
        BORROW_TOKEN = Addresses.USDC;

        customParams = abi.encode(Addresses.COMET, BORROW_TOKEN);

        AMOUNT_IN = 2e8;
        LEVERAGE_X = 1.5e18;

        EXPECTED_CF = 0.8e18;
        EXPECTED_IR = 0.035e18;
        EXPECTED_HF = 4.0e18;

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
    }
}

/// @dev Non-USD comet (cWETHv3): both lending and master oracle quotes are WETH <-> wstETH
contract CompoundV3BorrowStrategyWethCometTest is CompoundV3BorrowStrategyTestBase {
    CompoundV3 compoundV3;

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return MainnetTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        compoundV3 = new CompoundV3(Addresses.REWARDS);

        strategy = new CompoundV3BorrowStrategy(compoundV3);
    }

    function _customSetUp() internal override {
        DEPOSIT_TOKEN = Addresses.wstETH;
        BORROW_TOKEN = Addresses.WETH;

        customParams = abi.encode(Addresses.COMET_WETH, BORROW_TOKEN);

        AMOUNT_IN = 10e18;
        LEVERAGE_X = 1.5e18;

        EXPECTED_CF = 0.9e18;
        EXPECTED_IR = 0.0226e18;
        EXPECTED_HF = 4.5e18;

        oracle = Addresses.MASTER_ORACLE;
        swapper = new SwapperMock(oracle);

        deal(address(Addresses.WETH), address(swapper), 1_000e18);
        deal(address(Addresses.wstETH), address(swapper), 1_000e18);
    }

    function test_oracle() external view {
        address weth = address(Addresses.WETH);
        address wsteth = address(Addresses.wstETH);

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quote(weth, wsteth, 10e18),
            compoundV3.quote(Addresses.COMET_WETH, weth, wsteth, 10e18),
            0.01e18
        );
    }

    function test_totalAllocated_usingRealMasterOracle() external {
        // given
        masterOracle = address(Addresses.MASTER_ORACLE);
        _mockUsingMasterOracle(true);

        // when
        _openWithDebt();

        // then
        uint256 _debt = position.borrowedAmount();
        uint256 _marketDebtInAssets = Addresses.MASTER_ORACLE.quote(
            address(BORROW_TOKEN),
            address(DEPOSIT_TOKEN),
            _debt
        );
        uint256 _lendingDebtInAssets = compoundV3.quote(
            Addresses.COMET_WETH,
            address(BORROW_TOKEN),
            address(DEPOSIT_TOKEN),
            _debt
        );
        // Sanity check: the oracles must diverge for the assertions below to discriminate the paths
        assertNotEq(_marketDebtInAssets, _lendingDebtInAssets);

        assertEq(position.totalAllocated(), position.depositedAmount() - _marketDebtInAssets);
        assertApproxEqRel(position.totalAllocated(), (AMOUNT_IN * 80_00) / MAX_BPS, 0.01e18);
        // Lending views keep using the comet's (ETH-denominated) price feeds
        assertEq(position.ltv(), (_lendingDebtInAssets * 1e18) / position.depositedAmount());
    }
}
