// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {AaveV3} from "src/components/AaveV3.sol";
import {AaveV3BorrowStrategy} from "src/strategies/AaveV3BorrowStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {MainnetTestHelper} from "../helpers/MainnetTestHelper.sol";
import {AaveV3BorrowStrategyTestBase} from "../strategies/AaveV3BorrowStrategyTestBase.t.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";

interface IAaveV3BorrowStrategy is IBorrowStrategy {
    function setEMode(uint8 eModeCategoryId_) external;
}

contract AaveV3EModeTest is AaveV3BorrowStrategyTestBase {
    AaveV3 aaveV3;

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return MainnetTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        aaveV3 = new AaveV3(Addresses.AAVE_V3_POOL_ADDRESS_PROVIDER);
        strategy = new AaveV3BorrowStrategy(swapAggregator, aaveV3);
    }

    function _customSetUp() internal override {
        E_MODE_CATEGORY_ID = 1;

        DEPOSIT_TOKEN = Addresses.wstETH;
        BORROW_TOKEN = Addresses.WETH;

        AMOUNT_IN = 2.5e8;
        LEVERAGE_X = 1.5e18;

        oracle = Addresses.MASTER_ORACLE;
        swapper = new SwapperMock(oracle);

        deal(address(Addresses.wstETH), address(swapper), 100e18);
        deal(address(Addresses.WETH), address(swapper), 100e18);
    }

    function _assertsAfterOpening() internal view override {
        assertEq(position.collateralFactor(), 0.93e18, "CF");
        assertApproxEqAbs(position.interestRate(), 0.025e18, 0.01e18, "IR");
        assertApproxEqAbs(position.healthFactor(), 5e18, 0.1e18, "HF");
    }

    function test_setEMode() external {
        vm.prank(smartAccount);
        IAaveV3BorrowStrategy(address(position)).setEMode(E_MODE_CATEGORY_ID);
        uint256 eModeCategoryId = aaveV3.getUserEMode(address(position));
        assertEq(eModeCategoryId, E_MODE_CATEGORY_ID, "eModeCategoryId");

        vm.startPrank(smartAccount);
        vm.expectRevert(abi.encodeWithSelector(AaveV3.InvalidEModeCategory.selector));
        IAaveV3BorrowStrategy(address(position)).setEMode(100);
        vm.stopPrank();
    }

    function test_open_with_eMode() public virtual {
        // given
        assertFalse(position.isOpen());
        assertEq(position.totalAllocated(), 0);

        // when
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);
    }

    function test_switch_eMode() public virtual {
        // given
        assertFalse(position.isOpen());
        assertEq(position.totalAllocated(), 0);

        // when
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        uint256 _healthFactorBefore = position.healthFactor();

        vm.prank(smartAccount);
        IAaveV3BorrowStrategy(address(position)).setEMode(0);
        uint256 _healthFactorAfter = position.healthFactor();
        assertLt(_healthFactorAfter, _healthFactorBefore, "HF");
    }
}
