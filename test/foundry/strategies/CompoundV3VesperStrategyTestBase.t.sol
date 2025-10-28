// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {SwapParams} from "src/strategies/Strategy.sol";
import {CompoundV3VesperStrategy} from "src/strategies/CompoundV3VesperStrategy.sol";

import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {BorrowToYieldStrategyTestBase} from "./BorrowToYieldStrategyTestBase.t.sol";

abstract contract CompoundV3VesperStrategyTestBase is BorrowToYieldStrategyTestBase {
    bytes positionParams;

    function _open(uint256 amountIn_, uint256 borrowAmount_) internal override {
        bytes memory _pushParams = abi.encode(amountIn_, borrowAmount_);
        (uint256 _previewedCf, uint256 _previewedIr) = strategy.previewBorrowParams(positionParams);

        vm.prank(smartAccount);
        position.open(positionParams, _pushParams);
        uint256 _cf = position.collateralFactor();
        uint256 _ir = position.interestRate();

        assertApproxEqRel(_cf, _previewedCf, 0.01e18);
        assertApproxEqRel(_ir, _previewedIr, 0.05e18);
        assertEq(_cf, 0.8e18);
        assertApproxEqAbs(_ir, 0.053e18, 0.01e18);
    }

    function _push(uint256 amountIn_, uint256 borrowAmount_) internal override {
        vm.prank(smartAccount);
        position.push(abi.encode(amountIn_, borrowAmount_));
    }

    function _pull(uint256 vPoolShares_, uint256 withdrawAmount_) internal override {
        vm.prank(smartAccount);
        position.pull(abi.encode(vPoolShares_, withdrawAmount_));
    }

    function _close() internal override {
        uint256 _vPoolShares = type(uint256).max;
        uint256 _withdrawAmount = type(uint256).max;

        vm.prank(smartAccount);
        position.close(abi.encode(new SwapParams[](0), ""), abi.encode(_vPoolShares, _withdrawAmount));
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

    function _depositToYield(uint256 amount_) internal override {
        vm.prank(smartAccount);
        position.depositToYield(abi.encode(amount_));
    }

    function _withdrawFromYield(uint256 amount_) internal override {
        vm.prank(smartAccount);
        position.withdrawFromYield(abi.encode(amount_));
    }

    function _claim() internal override {
        (address _rewardToken, uint256 _claimableRewards) = CompoundV3VesperStrategy(address(position))
            .claimableRewards();

        SwapParams memory _swap = SwapParams({
            executorIndex: 0,
            tokenIn: IERC20(_rewardToken),
            tokenOut: position.asset(),
            amountIn: _claimableRewards,
            receiver: address(position),
            callData: abi.encodeCall(
                ISwapper.swapExactInput,
                (
                    _rewardToken,
                    address(position.asset()),
                    _claimableRewards,
                    0, // amountOutMin
                    address(position)
                )
            )
        });

        SwapParams[] memory _swapParams = new SwapParams[](1);
        _swapParams[0] = _swap;

        vm.prank(smartAccount);
        position.claim(abi.encode(_swapParams, ""));
    }
}
