// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {StrategyTestBase} from "./StrategyTestBase.t.sol";

abstract contract SynthStrategyTestBase is StrategyTestBase {
    IERC20 FLASH_TOKEN;

    function _open(uint256, uint256) internal override {
        // N/A
    }

    function _close() internal override {
        // N/A
    }

    function _push(uint256, uint256) internal override {
        // N/A
    }

    function _pull(uint256, uint256) internal override {
        // N/A
    }

    function test_open() public override {
        // N/A
    }

    function test_close() public override {
        // N/A
    }

    function test_push() public override {
        // N/A
    }

    function test_pull() public override {
        // N/A
    }

    function _open_leveraged(uint256 depositAmount_, uint256 leverageX_) internal override {
        bytes memory _positionParams = abi.encode(abi.encode(DEPOSIT_TOKEN), abi.encode(BORROW_TOKEN));
        bytes memory _pushParams = abi.encode(depositAmount_, leverageX_, 0);
        (uint256 _previewedCf, uint256 _previewedIr) = strategy.previewBorrowParams(_positionParams);

        vm.startPrank(smartAccount);
        position.open(_positionParams, _pushParams);
        vm.stopPrank();
        uint256 _cf = position.collateralFactor();
        uint256 _ir = position.interestRate();

        assertApproxEqRel(_cf, _previewedCf, 0.01e18);
        assertApproxEqRel(_ir, _previewedIr, 0.01e18);
        assertEq(_cf, 0.82e18);
        assertEq(_ir, 0.04e18);
        assertApproxEqAbs(position.healthFactor(), 2.4e18, 0.1e18);
    }

    function _close_leveraged() internal override {
        uint256 _borrowedAmount = IBorrowStrategy(address(position)).borrowedAmount();
        uint256 _withdrawForRepayment = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), _borrowedAmount);
        uint256 _withdrawAmount = type(uint256).max;
        uint256 _repayAmountMin = 0;
        bytes memory _params = abi.encode(_withdrawForRepayment, _withdrawAmount, _repayAmountMin);

        vm.prank(smartAccount);
        position.close({claimParams_: abi.encode("", ""), pullParams_: _params});
    }

    function _push_leveraged(uint256 amountIn_, uint256 leverageX_) internal override {
        vm.prank(smartAccount);
        position.push(abi.encode(amountIn_, leverageX_, 0));
    }

    function test_increase_x() external override {
        // given
        assertEq(LEVERAGE_X, 1.5e18);
        uint256 openAmount = AMOUNT_IN;
        deal(address(DEPOSIT_TOKEN), address(position), openAmount);
        _open_leveraged(openAmount, LEVERAGE_X);

        uint256 collateralBefore = position.depositedAmount();
        uint256 debtBefore = (oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), position.borrowedAmount()));
        uint256 xBefore = (collateralBefore * 1e18) / (collateralBefore - debtBefore);
        assertApproxEqAbs(xBefore, 1.5e18, 0.02e18);

        // when
        uint256 newX = 1.75e18;
        uint256 leveragedAmount = ((newX * (collateralBefore - debtBefore)) / 1e18) - collateralBefore;

        (
            uint256 flashLoanAmount,
            uint256 borrowAmount,
            uint256 transferOutAmount
        ) = _calculatePushFeatureWithFlashLoanAndNoDeposit({
                flashToken_: FLASH_TOKEN,
                depositToken_: DEPOSIT_TOKEN,
                borrowToken_: BORROW_TOKEN,
                leveragedAmount_: leveragedAmount
            });

        bytes memory _params = abi.encode((leveragedAmount), borrowAmount);
        bytes memory _featureCalldata = abi.encodeWithSignature("depositAndBorrow(bytes)", _params);

        _callPushFeatureWithFlashLoan({
            flashLoanToken_: FLASH_TOKEN,
            flashLoanAmount_: flashLoanAmount,
            depositToken_: DEPOSIT_TOKEN,
            featureCalldata_: _featureCalldata,
            transferOutToken_: BORROW_TOKEN,
            transferOutAmount_: transferOutAmount
        });

        // then
        uint256 collateralAfter = position.depositedAmount();
        uint256 debtAfter = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), position.borrowedAmount());
        uint256 xAfter = (collateralAfter * 1e18) / (collateralAfter - debtAfter);
        assertApproxEqAbs(xAfter, 1.75e18, 0.05e18);
    }

    function test_decrease_x() external override {
        // given
        assertEq(LEVERAGE_X, 1.5e18);
        uint256 openAmount = AMOUNT_IN;
        deal(address(DEPOSIT_TOKEN), address(position), openAmount);
        _open_leveraged(openAmount, LEVERAGE_X);

        uint256 collateralBefore = position.depositedAmount();
        uint256 debtBefore = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), position.borrowedAmount());
        uint256 xBefore = (collateralBefore * 1e18) / (collateralBefore - debtBefore);
        assertApproxEqAbs(xBefore, 1.5e18, 0.01e18);

        // when
        uint256 newX = 1.25e18;
        // Note: When decreasing X, the A value will be negative
        int256 A = (int256(((newX * (collateralBefore - debtBefore)) / 1e18)) - int256(collateralBefore));
        uint256 repayAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), uint256(-A));

        (uint256 _flashLoanAmount, uint256 _transferOutAmount) = _calculatePullFeatureWithFlashLoan({
            flashToken_: FLASH_TOKEN,
            depositToken_: DEPOSIT_TOKEN,
            borrowToken_: BORROW_TOKEN,
            repayAmount_: (repayAmount * 100_50) / MAX_BPS
        });

        bytes memory _params = abi.encode(repayAmount, _transferOutAmount);
        bytes memory _featureCalldata = abi.encodeWithSignature("repayAndWithdraw(bytes)", _params);

        _callPullFeatureWithFlashLoan({
            flashLoanToken_: FLASH_TOKEN,
            flashLoanAmount_: _flashLoanAmount,
            positionBorrowToken_: BORROW_TOKEN,
            featureCalldata_: _featureCalldata,
            transferOutToken_: DEPOSIT_TOKEN,
            transferOutAmount_: _transferOutAmount
        });

        // then
        uint256 collateralAfter = position.depositedAmount();
        uint256 debtAfter = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), position.borrowedAmount());
        uint256 xAfter = (collateralAfter * 1e18) / (collateralAfter - debtAfter);
        assertApproxEqAbs(xAfter, 1.25e18, 0.01e18);
    }

    function _pull_leveraged(uint256 repayAmount_, uint256 withdrawAmount_) internal override {
        uint256 _withdrawForRepayment;
        uint256 _debt = IBorrowStrategy(address(position)).borrowedAmount();
        if (repayAmount_ == type(uint256).max) {
            _withdrawForRepayment = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), _debt);
        }
        uint256 _withdrawAmount = withdrawAmount_;
        uint256 _repayAmountMin = _debt;
        bytes memory _params = abi.encode(_withdrawForRepayment, _withdrawAmount, _repayAmountMin);

        vm.prank(smartAccount);
        position.pull(_params);
    }

    function _deposit(uint256 depositAmount_) internal override {
        vm.prank(smartAccount);
        position.deposit(abi.encode(depositAmount_));
    }

    function _withdraw(uint256 withdrawAmount_) internal override {
        vm.prank(smartAccount);
        position.withdraw(abi.encode(withdrawAmount_));
    }

    function _borrow(uint256 borrowAmount_) internal override {
        vm.prank(smartAccount);
        position.borrow(abi.encode(borrowAmount_));
    }

    function _repay(uint256 repayAmount_) internal override {
        vm.prank(smartAccount);
        position.repay(abi.encode(repayAmount_));
    }

    function _repayAndWithdraw(uint256 repayAmount_, uint256 withdrawAmount_) internal override {
        vm.prank(smartAccount);
        position.repayAndWithdraw(abi.encode(repayAmount_, withdrawAmount_));
    }

    function _depositAndBorrow(uint256 depositAmount_, uint256 borrowAmount_) internal override {
        vm.prank(smartAccount);
        position.depositAndBorrow(abi.encode(depositAmount_, borrowAmount_));
    }
}
