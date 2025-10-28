// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SwapParams} from "src/strategies/Strategy.sol";
import {AaveV3BorrowStrategy} from "src/strategies/AaveV3BorrowStrategy.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {StrategyTestBase} from "./StrategyTestBase.t.sol";

abstract contract ZeroLendBorrowStrategyTestBase is StrategyTestBase {
    function _open(uint256 amountIn_, uint256 borrowAmount_) internal override {
        bytes memory _positionParams = abi.encode(abi.encode(DEPOSIT_TOKEN), abi.encode(BORROW_TOKEN));
        bytes memory _pushParams = abi.encode(amountIn_, borrowAmount_);
        (uint256 _previewedCf, uint256 _previewedIr) = strategy.previewBorrowParams(_positionParams);

        vm.prank(smartAccount);
        position.open(_positionParams, _pushParams);
        uint256 _cf = position.collateralFactor();
        uint256 _ir = position.interestRate();
        assertApproxEqRel(_cf, _previewedCf, 0.01e18);
        assertApproxEqRel(_ir, _previewedIr, 0.01e18);
        assertEq(_cf, 0.80e18);
        assertApproxEqAbs(_ir, 0.068e18, 0.01e18);
        assertApproxEqAbs(position.healthFactor(), 4e18, 0.1e18);
    }

    function _push(uint256 amountIn_, uint256 borrowAmount_) internal override {
        bytes memory _pushParams = abi.encode(amountIn_, borrowAmount_);

        vm.prank(smartAccount);
        position.push(_pushParams);
    }

    function _pull(uint256 repayAmount_, uint256 withdrawAmount_) internal override {
        vm.prank(smartAccount);
        position.pull(abi.encode(repayAmount_, withdrawAmount_));
    }

    function _close() internal override {
        uint256 _repayAmount = type(uint256).max;
        uint256 _withdrawAmount = type(uint256).max;
        bytes memory _pullParams = abi.encode(_repayAmount, _withdrawAmount);

        (IERC20[] memory _rewardTokens, uint256[] memory _unclaimedAmounts) = AaveV3BorrowStrategy(address(position))
            .claimableRewards();

        SwapParams[] memory _swapParams = new SwapParams[](_rewardTokens.length);

        for (uint256 i; i < _rewardTokens.length; ++i) {
            _swapParams[i] = (_unclaimedAmounts[i] > 0)
                ? SwapParams({
                    executorIndex: 0,
                    tokenIn: _rewardTokens[i],
                    tokenOut: position.asset(),
                    amountIn: _unclaimedAmounts[i],
                    receiver: address(position),
                    callData: abi.encodeCall(
                        ISwapper.swapExactInput,
                        (
                            address(_rewardTokens[i]),
                            address(position.asset()),
                            _unclaimedAmounts[i],
                            0,
                            address(position)
                        )
                    )
                })
                : SwapParams({
                    executorIndex: 0,
                    tokenIn: IERC20(address(0)),
                    tokenOut: IERC20(address(0)),
                    amountIn: 0,
                    receiver: address(0),
                    callData: ""
                });
        }

        vm.prank(smartAccount);
        position.close(abi.encode(_swapParams, ""), _pullParams);
    }

    function _open_leveraged(uint256 amountIn_, uint256 leverageX_) internal override {
        (
            uint256 _flashLoanAmount,
            uint256 _depositAmount,
            uint256 _borrowAmount,
            uint256 _transferOutAmount
        ) = _calculatePushFeatureWithFlashLoan(DEPOSIT_TOKEN, DEPOSIT_TOKEN, BORROW_TOKEN, amountIn_, leverageX_);

        bytes memory _positionParams = abi.encode(abi.encode(DEPOSIT_TOKEN), abi.encode(BORROW_TOKEN));
        bytes memory _pushParams = abi.encode(_depositAmount, _borrowAmount);
        bytes memory _featureCalldata = abi.encodeWithSignature("open(bytes,bytes)", _positionParams, _pushParams);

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

        (IERC20[] memory _rewardTokens, uint256[] memory _unclaimedAmounts) = AaveV3BorrowStrategy(address(position))
            .claimableRewards();

        SwapParams[] memory _swapParams = new SwapParams[](_rewardTokens.length);

        for (uint256 i; i < _rewardTokens.length; ++i) {
            _swapParams[i] = (_unclaimedAmounts[i] > 0)
                ? SwapParams({
                    executorIndex: 0,
                    tokenIn: _rewardTokens[i],
                    tokenOut: position.asset(),
                    amountIn: _unclaimedAmounts[i],
                    receiver: address(position),
                    callData: abi.encodeCall(
                        ISwapper.swapExactInput,
                        (
                            address(_rewardTokens[i]),
                            address(position.asset()),
                            _unclaimedAmounts[i],
                            0,
                            address(position)
                        )
                    )
                })
                : SwapParams({
                    executorIndex: 0,
                    tokenIn: IERC20(address(0)),
                    tokenOut: IERC20(address(0)),
                    amountIn: 0,
                    receiver: address(0),
                    callData: ""
                });
        }

        bytes memory _pullParams = abi.encode(_repayAmount, _withdrawAmount);
        bytes memory _featureCalldata = abi.encodeWithSignature(
            "close(bytes,bytes)",
            abi.encode(_swapParams, ""),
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
        ) = _calculatePushFeatureWithFlashLoan(DEPOSIT_TOKEN, DEPOSIT_TOKEN, BORROW_TOKEN, amountIn_, leverageX_);

        bytes memory _pushParams = abi.encode(_depositAmount, _borrowAmount);
        bytes memory _featureCalldata = abi.encodeWithSignature("push(bytes)", _pushParams);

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

        bytes memory _pullParams = abi.encode(repayAmount_, _transferOutAmount + withdrawAmount_);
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
