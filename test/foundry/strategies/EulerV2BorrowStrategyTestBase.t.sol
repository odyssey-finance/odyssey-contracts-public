// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SwapParams} from "src/strategies/Strategy.sol";
import {IDistributor} from "src/interfaces/external/IMerkl.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {StrategyTestBase} from "./StrategyTestBase.t.sol";

abstract contract EulerV2BorrowStrategyTestBase is StrategyTestBase {
    address EUL;

    IDistributor _distributor;
    bytes positionParams;

    function _open(uint256 amountIn_, uint256 borrowAmount_) internal override {
        bytes memory _pushParams = abi.encode(amountIn_, borrowAmount_);
        (uint256 _previewedCf, uint256 _previewedIr) = strategy.previewBorrowParams(positionParams);

        vm.prank(smartAccount);
        position.open(positionParams, _pushParams);

        assertApproxEqRel(position.collateralFactor(), _previewedCf, 0.01e18);
        assertApproxEqRel(position.interestRate(), _previewedIr, 0.01e18);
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

        vm.prank(smartAccount);
        position.close(abi.encode(new SwapParams[](0), ""), _pullParams);
    }

    function _open_leveraged(uint256 amountIn_, uint256 leverageX_) internal override {
        (
            uint256 _flashLoanAmount,
            uint256 _depositAmount,
            uint256 _borrowAmount,
            uint256 _transferOutAmount
        ) = _calculatePushFeatureWithFlashLoan(DEPOSIT_TOKEN, DEPOSIT_TOKEN, BORROW_TOKEN, amountIn_, leverageX_);

        bytes memory _pushParams = abi.encode(_depositAmount, _borrowAmount);
        bytes memory _featureCalldata = abi.encodeWithSignature("open(bytes,bytes)", positionParams, _pushParams);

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

        bytes memory _pullParams = abi.encode(_repayAmount, _withdrawAmount);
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

    function test_claim() public virtual {
        // open position
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // reward swap setup
        address _rewardToken = EUL;
        uint256 _rewardAmount = 100e18;
        // deal reward token to distributor for claim
        deal(_rewardToken, address(_distributor), _rewardAmount);
        // deal reward token to swapper for swap
        deal(_rewardToken, address(swapper), _rewardAmount);

        // prepare swap params
        SwapParams[] memory _swapParams = new SwapParams[](1);
        _swapParams[0] = SwapParams({
            executorIndex: 0,
            tokenIn: IERC20(_rewardToken),
            tokenOut: position.asset(),
            amountIn: _rewardAmount,
            receiver: address(position),
            callData: abi.encodeCall(
                ISwapper.swapExactInput,
                (_rewardToken, address(position.asset()), _rewardAmount, 0, address(position))
            )
        });

        // prepare claim params
        address[] memory _tokens = new address[](1);
        uint256[] memory _amounts = new uint256[](1);
        bytes32[][] memory _proofs = new bytes32[][](1);
        _tokens[0] = _rewardToken;
        _amounts[0] = _rewardAmount;
        _proofs[0] = new bytes32[](0);
        bytes memory _claimParams = abi.encode(_tokens, _amounts, _proofs);

        uint256 _totalAllocatedBefore = position.totalAllocated();

        vm.prank(smartAccount);
        position.claim(abi.encode(_swapParams, _claimParams));
        // verify totalAllocated is increased due to reward
        assertGt(position.totalAllocated(), _totalAllocatedBefore);
    }
}
