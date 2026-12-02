// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {StrategyTestBase} from "./StrategyTestBase.t.sol";
import {CompoundV3BorrowStrategy} from "src/strategies/CompoundV3BorrowStrategy.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";

abstract contract CompoundV3BorrowStrategyTestBase is StrategyTestBase {
    bytes customParams;

    uint256 EXPECTED_CF;
    uint256 EXPECTED_IR;
    uint256 EXPECTED_HF;

    function _masterOracleDebtCalldata(uint256 debt_) internal view override returns (bytes memory) {
        return abi.encodeCall(IMasterOracle.quote, (address(BORROW_TOKEN), address(DEPOSIT_TOKEN), debt_));
    }

    function _open(uint256 amountIn_, uint256 borrowAmount_) internal override {
        bytes memory _positionParams = abi.encode(abi.encode(DEPOSIT_TOKEN), customParams);
        (uint256 _previewedCf, uint256 _previewedIr, uint256 _previewedMBA) = strategy.previewBorrowParams(
            _positionParams
        );

        vm.prank(smartAccount);
        position.open(address(DEPOSIT_TOKEN), customParams, amountIn_, borrowAmount_);
        uint256 _cf = position.collateralFactor();
        uint256 _ir = position.interestRate();
        uint256 _mba = CompoundV3BorrowStrategy(payable(address(position))).comet().baseBorrowMin();

        assertApproxEqRel(_cf, _previewedCf, 0.01e18);
        assertApproxEqRel(_ir, _previewedIr, 0.01e18);
        assertEq(_cf, EXPECTED_CF);
        assertApproxEqAbs(_ir, EXPECTED_IR, 0.001e18);
        assertApproxEqAbs(position.healthFactor(), EXPECTED_HF, 0.1e18);
        assertEq(_mba, _previewedMBA);
    }

    function _push(uint256 amountIn_, uint256 borrowAmount_) internal override {
        vm.prank(smartAccount);
        position.push(amountIn_, borrowAmount_);
    }

    function _pull(uint256 repayAmount_, uint256 withdrawAmount_) internal override {
        vm.prank(smartAccount);
        position.pull(repayAmount_, withdrawAmount_);
    }

    function _close() internal override {
        uint256 _repayAmount = type(uint256).max;
        uint256 _withdrawAmount = type(uint256).max;

        vm.prank(smartAccount);
        position.close(_repayAmount, _withdrawAmount);
    }

    function _open_leveraged(uint256 amountIn_, uint256 leverageX_) internal override {
        (
            uint256 _flashLoanAmount,
            uint256 _depositAmount,
            uint256 _borrowAmount,
            uint256 _transferOutAmount
        ) = _calculatePushFeatureWithFlashLoan(DEPOSIT_TOKEN, DEPOSIT_TOKEN, BORROW_TOKEN, amountIn_, leverageX_);

        bytes memory _featureCalldata = abi.encodeCall(
            IBorrowStrategy.open,
            (address(DEPOSIT_TOKEN), customParams, _depositAmount, _borrowAmount)
        );

        _callPushFeatureWithFlashLoan({
            flashLoanToken_: DEPOSIT_TOKEN,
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
            BORROW_TOKEN,
            DEPOSIT_TOKEN,
            BORROW_TOKEN,
            _repayAmount
        );

        bytes memory _featureCalldata = abi.encodeCall(IBorrowStrategy.close, (_repayAmount, _withdrawAmount));

        _callPullFeatureWithFlashLoan({
            flashLoanToken_: BORROW_TOKEN,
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
        ) = _calculatePushFeatureWithFlashLoan(DEPOSIT_TOKEN, DEPOSIT_TOKEN, BORROW_TOKEN, amountIn_, leverageX_);

        bytes memory _featureCalldata = abi.encodeCall(IBorrowStrategy.push, (_depositAmount, _borrowAmount));

        _callPushFeatureWithFlashLoan({
            flashLoanToken_: DEPOSIT_TOKEN,
            flashLoanAmount_: _flashLoanAmount,
            depositToken_: DEPOSIT_TOKEN,
            featureCalldata_: _featureCalldata,
            transferOutToken_: BORROW_TOKEN,
            transferOutAmount_: _transferOutAmount
        });
    }

    function _pull_leveraged(uint256 repayAmount_, uint256 withdrawAmount_) internal override {
        if (repayAmount_ == type(uint256).max) {
            repayAmount_ = position.borrowedAmount();
        }

        (uint256 _flashLoanAmount, uint256 _transferOutAmount) = _calculatePullFeatureWithFlashLoan(
            BORROW_TOKEN,
            DEPOSIT_TOKEN,
            BORROW_TOKEN,
            repayAmount_
        );

        bytes memory _featureCalldata = abi.encodeCall(
            IBorrowStrategy.pull,
            (repayAmount_, _transferOutAmount + withdrawAmount_)
        );

        _callPullFeatureWithFlashLoan({
            flashLoanToken_: BORROW_TOKEN,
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
