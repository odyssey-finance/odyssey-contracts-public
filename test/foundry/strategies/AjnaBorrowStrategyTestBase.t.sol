// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {SwapParams} from "src/strategies/Strategy.sol";
import {IAjnaPool} from "src/interfaces/external/ajna/erc20/IAjnaPool.sol";
import {StrategyTestBase} from "./StrategyTestBase.t.sol";

abstract contract AjnaBorrowStrategyTestBase is StrategyTestBase {
    IAjnaPool ajnaPool;
    uint256 constant AJNA_LIMIT_INDEX = 7388;

    function _open(uint256 amountIn_, uint256 borrowAmount_) internal override {
        bytes memory _positionParams = abi.encode(abi.encode(DEPOSIT_TOKEN), abi.encode(ajnaPool));
        bytes memory _pushParams = abi.encode(amountIn_, borrowAmount_, AJNA_LIMIT_INDEX);
        vm.prank(smartAccount);
        position.open(_positionParams, _pushParams);

        assertApproxEqAbs(position.collateralFactor(), 0.91e18, 0.01e18);
        assertEq(position.interestRate(), 0.04e18);
        assertApproxEqAbs(position.healthFactor(), 4.4e18, 0.1e18);
    }

    function _push(uint256 amountIn_, uint256 borrowAmount_) internal override {
        bytes memory _pushParams = abi.encode(amountIn_, borrowAmount_, AJNA_LIMIT_INDEX);

        vm.prank(smartAccount);
        position.push(_pushParams);
    }

    function _pull(uint256 repayAmount_, uint256 withdrawAmount_) internal override {
        vm.prank(smartAccount);
        position.pull(abi.encode(repayAmount_, withdrawAmount_, AJNA_LIMIT_INDEX));
    }

    function _close() internal override {
        uint256 _repayAmount = UINT256_MAX;
        uint256 _withdrawAmount = UINT256_MAX;
        bytes memory _pullParams = abi.encode(_repayAmount, _withdrawAmount, AJNA_LIMIT_INDEX);
        vm.prank(smartAccount);
        position.close(abi.encode(new SwapParams[](0), ""), _pullParams);
    }

    function _open_leveraged(uint256 amountIn_, uint256 leverageX_) internal override {
        (
            uint256 _flashLoanAmount,
            uint256 _depositAmount,
            uint256 _borrowAmount,
            uint256 _transferOutAmount
        ) = _calculatePushFeatureWithFlashLoan(BORROW_TOKEN, DEPOSIT_TOKEN, BORROW_TOKEN, amountIn_, leverageX_);

        bytes memory _positionParams = abi.encode(abi.encode(DEPOSIT_TOKEN), abi.encode(ajnaPool));
        bytes memory _pushParams = abi.encode(_depositAmount, _borrowAmount, AJNA_LIMIT_INDEX);
        bytes memory _featureCalldata = abi.encodeWithSignature("open(bytes,bytes)", _positionParams, _pushParams);

        _callPushFeatureWithFlashLoan({
            flashLoanToken_: BORROW_TOKEN,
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
        uint256 debtBefore = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), position.borrowedAmount());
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
                flashToken_: BORROW_TOKEN,
                depositToken_: DEPOSIT_TOKEN,
                borrowToken_: BORROW_TOKEN,
                leveragedAmount_: leveragedAmount
            });

        bytes memory _params = abi.encode(leveragedAmount, borrowAmount, AJNA_LIMIT_INDEX);
        bytes memory _featureCalldata = abi.encodeWithSignature("depositAndBorrow(bytes)", _params);

        _callPushFeatureWithFlashLoan({
            flashLoanToken_: BORROW_TOKEN,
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
            flashToken_: BORROW_TOKEN,
            depositToken_: DEPOSIT_TOKEN,
            borrowToken_: BORROW_TOKEN,
            repayAmount_: repayAmount
        });

        bytes memory _params = abi.encode(repayAmount, _transferOutAmount, AJNA_LIMIT_INDEX);
        bytes memory _featureCalldata = abi.encodeWithSignature("repayAndWithdraw(bytes)", _params);

        _callPullFeatureWithFlashLoan({
            flashLoanToken_: BORROW_TOKEN,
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

    function _close_leveraged() internal override {
        uint256 _repayAmount = position.borrowedAmount();
        uint256 _withdrawAmount = position.depositedAmount();

        (uint256 _flashLoanAmount, uint256 _transferOutAmount) = _calculatePullFeatureWithFlashLoan(
            BORROW_TOKEN,
            DEPOSIT_TOKEN,
            BORROW_TOKEN,
            _repayAmount
        );

        bytes memory _pullParams = abi.encode(_repayAmount, _withdrawAmount, AJNA_LIMIT_INDEX);

        bytes memory _featureCalldata = abi.encodeWithSignature(
            "close(bytes,bytes)",
            abi.encode(new SwapParams[](0), ""),
            _pullParams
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

    function _push_leveraged(uint256 amountIn_, uint256 leverageX_) internal override {
        (
            uint256 _flashLoanAmount,
            uint256 _depositAmount,
            uint256 _borrowAmount,
            uint256 _transferOutAmount
        ) = _calculatePushFeatureWithFlashLoan(BORROW_TOKEN, DEPOSIT_TOKEN, BORROW_TOKEN, amountIn_, leverageX_);

        bytes memory _pushParams = abi.encode(_depositAmount, _borrowAmount, AJNA_LIMIT_INDEX);
        bytes memory _featureCalldata = abi.encodeWithSignature("push(bytes)", _pushParams);

        _callPushFeatureWithFlashLoan({
            flashLoanToken_: BORROW_TOKEN,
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

        bytes memory _pullParams = abi.encode(_flashLoanAmount, _transferOutAmount + withdrawAmount_, AJNA_LIMIT_INDEX);
        bytes memory _featureCalldata = abi.encodeWithSignature("pull(bytes)", _pullParams);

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
        position.deposit(abi.encode(depositAmount_, AJNA_LIMIT_INDEX));
    }

    function _withdraw(uint256 withdrawAmount_) internal override {
        vm.prank(smartAccount);
        position.withdraw(abi.encode(withdrawAmount_, AJNA_LIMIT_INDEX));
    }

    function _borrow(uint256 borrowAmount_) internal override {
        vm.prank(smartAccount);
        position.borrow(abi.encode(borrowAmount_, AJNA_LIMIT_INDEX));
    }

    function _repay(uint256 repayAmount_) internal override {
        vm.prank(smartAccount);
        position.repay(abi.encode(repayAmount_, AJNA_LIMIT_INDEX));
    }

    function _repayAndWithdraw(uint256 repayAmount_, uint256 withdrawAmount_) internal override {
        vm.prank(smartAccount);
        position.repayAndWithdraw(abi.encode(repayAmount_, withdrawAmount_, AJNA_LIMIT_INDEX));
    }

    function _depositAndBorrow(uint256 depositAmount_, uint256 borrowAmount_) internal override {
        vm.prank(smartAccount);
        position.depositAndBorrow(abi.encode(depositAmount_, borrowAmount_, AJNA_LIMIT_INDEX));
    }
}
