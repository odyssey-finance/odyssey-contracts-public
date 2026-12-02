// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {StrategyTestBase} from "./StrategyTestBase.t.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {AaveV3BorrowStrategy} from "src/strategies/AaveV3BorrowStrategy.sol";
import {IBorrowStrategy} from "src/interfaces/IBorrowStrategy.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";

abstract contract AaveV3BorrowStrategyTestBase is StrategyTestBase {
    uint8 E_MODE_CATEGORY_ID;

    function _masterOracleDebtCalldata(uint256 debt_) internal view override returns (bytes memory) {
        // Note: The Aave oracle uses 8 decimals while the master oracle uses 18 decimals for USD
        uint256 _price = AaveV3BorrowStrategy(payable(address(position)))
            .aaveV3()
            .POOL_ADDRESSES_PROVIDER()
            .getPriceOracle()
            .getAssetPrice(address(BORROW_TOKEN));
        uint256 _debtInUsd = (debt_ * _price * 1e10) / 10 ** IERC20Metadata(address(BORROW_TOKEN)).decimals();
        return abi.encodeCall(IMasterOracle.quoteUsdToToken, (address(DEPOSIT_TOKEN), _debtInUsd));
    }

    function _open(uint256 amountIn_, uint256 borrowAmount_) internal virtual override {
        bytes memory _positionParams = abi.encode(
            abi.encode(DEPOSIT_TOKEN),
            abi.encode(BORROW_TOKEN, E_MODE_CATEGORY_ID)
        );
        (uint256 _previewedCf, uint256 _previewedIr, ) = strategy.previewBorrowParams(_positionParams);

        vm.prank(smartAccount);
        position.open(address(DEPOSIT_TOKEN), abi.encode(BORROW_TOKEN, E_MODE_CATEGORY_ID), amountIn_, borrowAmount_);
        uint256 _cf = position.collateralFactor();
        uint256 _ir = position.interestRate();

        assertApproxEqRel(_cf, _previewedCf, 0.01e18);
        assertApproxEqRel(_ir, _previewedIr, 0.01e18);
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

        bytes memory _customParams = abi.encode(BORROW_TOKEN, E_MODE_CATEGORY_ID);
        bytes memory _featureCalldata = abi.encodeCall(
            IBorrowStrategy.open,
            (address(DEPOSIT_TOKEN), _customParams, _depositAmount, _borrowAmount)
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
