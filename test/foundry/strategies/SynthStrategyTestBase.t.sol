// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {StrategyTestBase} from "./StrategyTestBase.t.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";

abstract contract SynthStrategyTestBase is StrategyTestBase {
    IERC20 FLASH_TOKEN;

    function _open(uint256 amountIn_, uint256 borrowAmount_) internal override {
        bytes memory _customParams = abi.encode(BORROW_TOKEN);
        bytes memory _positionParams = abi.encode(abi.encode(DEPOSIT_TOKEN), _customParams);
        (uint256 _previewedCf, uint256 _previewedIr, ) = strategy.previewBorrowParams(_positionParams);

        vm.prank(smartAccount);
        position.open(address(DEPOSIT_TOKEN), _customParams, amountIn_, borrowAmount_);
        uint256 _cf = position.collateralFactor();
        uint256 _ir = position.interestRate();

        assertApproxEqRel(_cf, _previewedCf, 0.01e18);
        assertApproxEqRel(_ir, _previewedIr, 0.01e18);
        assertEq(_cf, 0.82e18);
        assertApproxEqAbs(_ir, 0.02e18, 0.01e18);
        assertApproxEqAbs(position.healthFactor(), 4.0e18, 0.1e18);
    }

    function _close() internal override {
        uint256 _repayAmount = type(uint256).max;
        uint256 _withdrawAmount = type(uint256).max;

        vm.prank(smartAccount);
        position.close(_repayAmount, _withdrawAmount);
    }

    function _push(uint256 amountIn_, uint256 borrowAmount_) internal override {
        vm.prank(smartAccount);
        position.push(amountIn_, borrowAmount_);
    }

    function _pull(uint256 repayAmount_, uint256 withdrawAmount_) internal override {
        vm.prank(smartAccount);
        position.pull(repayAmount_, withdrawAmount_);
    }

    function _open_leveraged(uint256 amountIn_, uint256 leverageX_) internal override {
        (
            uint256 _flashLoanAmount,
            uint256 _depositAmount,
            uint256 _borrowAmount,
            uint256 _transferOutAmount
        ) = _calculatePushFeatureWithFlashLoan(FLASH_TOKEN, DEPOSIT_TOKEN, BORROW_TOKEN, amountIn_, leverageX_);

        bytes memory _customParams = abi.encode(BORROW_TOKEN);
        bytes memory _featureCalldata = abi.encodeCall(
            IBorrowStrategy.open,
            (address(DEPOSIT_TOKEN), _customParams, _depositAmount, _borrowAmount)
        );

        _callPushFeatureWithFlashLoan({
            flashLoanToken_: FLASH_TOKEN,
            flashLoanAmount_: _flashLoanAmount,
            depositToken_: DEPOSIT_TOKEN,
            featureCalldata_: _featureCalldata,
            transferOutToken_: BORROW_TOKEN,
            transferOutAmount_: _transferOutAmount
        });
    }

    function _close_leveraged() internal override {
        uint256 _repayAmount = position.borrowedAmount();
        uint256 _withdrawAmount = type(uint256).max;

        (uint256 _flashLoanAmount, uint256 _transferOutAmount) = _calculatePullFeatureWithFlashLoan(
            FLASH_TOKEN,
            DEPOSIT_TOKEN,
            BORROW_TOKEN,
            _repayAmount
        );

        bytes memory _featureCalldata = abi.encodeCall(IBorrowStrategy.close, (_repayAmount, _withdrawAmount));

        _callPullFeatureWithFlashLoan({
            flashLoanToken_: FLASH_TOKEN,
            flashLoanAmount_: _flashLoanAmount,
            positionBorrowToken_: BORROW_TOKEN,
            featureCalldata_: _featureCalldata,
            transferOutToken_: DEPOSIT_TOKEN,
            transferOutAmount_: _transferOutAmount
        });
    }

    function _push_leveraged(uint256 amountIn_, uint256 leverageX_) internal override {
        (
            uint256 _flashLoanAmount,
            uint256 _depositAmount,
            uint256 _borrowAmount,
            uint256 _transferOutAmount
        ) = _calculatePushFeatureWithFlashLoan(FLASH_TOKEN, DEPOSIT_TOKEN, BORROW_TOKEN, amountIn_, leverageX_);

        bytes memory _featureCalldata = abi.encodeCall(IBorrowStrategy.push, (_depositAmount, _borrowAmount));

        _callPushFeatureWithFlashLoan({
            flashLoanToken_: FLASH_TOKEN,
            flashLoanAmount_: _flashLoanAmount,
            depositToken_: DEPOSIT_TOKEN,
            featureCalldata_: _featureCalldata,
            transferOutToken_: BORROW_TOKEN,
            transferOutAmount_: _transferOutAmount
        });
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

        bytes memory _featureCalldata = abi.encodeCall(
            IBorrowStrategy.depositAndBorrow,
            (leveragedAmount, borrowAmount)
        );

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

        bytes memory _featureCalldata = abi.encodeCall(
            IBorrowStrategy.repayAndWithdraw,
            (repayAmount, _transferOutAmount)
        );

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
        if (repayAmount_ == type(uint256).max) {
            repayAmount_ = position.borrowedAmount();
        }

        (uint256 _flashLoanAmount, uint256 _transferOutAmount) = _calculatePullFeatureWithFlashLoan(
            FLASH_TOKEN,
            DEPOSIT_TOKEN,
            BORROW_TOKEN,
            repayAmount_
        );

        bytes memory _featureCalldata = abi.encodeCall(
            IBorrowStrategy.pull,
            (repayAmount_, _transferOutAmount + withdrawAmount_)
        );

        _callPullFeatureWithFlashLoan({
            flashLoanToken_: FLASH_TOKEN,
            flashLoanAmount_: _flashLoanAmount,
            positionBorrowToken_: BORROW_TOKEN,
            featureCalldata_: _featureCalldata,
            transferOutToken_: DEPOSIT_TOKEN,
            transferOutAmount_: _transferOutAmount
        });
    }

    function _deposit(uint256 depositAmount_) internal override {
        vm.prank(smartAccount);
        position.deposit(depositAmount_);
    }

    function _withdraw(uint256 withdrawAmount_) internal override {
        vm.prank(smartAccount);
        position.withdraw(withdrawAmount_);
    }

    function _borrow(uint256 borrowAmount_) internal override {
        vm.prank(smartAccount);
        position.borrow(borrowAmount_);
    }

    function _repay(uint256 repayAmount_) internal override {
        vm.prank(smartAccount);
        position.repay(repayAmount_);
    }

    function _repayAndWithdraw(uint256 repayAmount_, uint256 withdrawAmount_) internal override {
        vm.prank(smartAccount);
        position.repayAndWithdraw(repayAmount_, withdrawAmount_);
    }

    function _depositAndBorrow(uint256 depositAmount_, uint256 borrowAmount_) internal override {
        vm.prank(smartAccount);
        position.depositAndBorrow(depositAmount_, borrowAmount_);
    }
}
