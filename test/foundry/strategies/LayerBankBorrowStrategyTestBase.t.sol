// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {LayerBankBorrowStrategy} from "src/strategies/LayerBankBorrowStrategy.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {SwapParams} from "src/components/SwapAggregator.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {ICoreExt} from "../interfaces/ILayerBankCoreExt.sol";
import {LABDistributorMock} from "src/mock/LABDistributorMock.sol";
import {StrategyTestBase} from "./StrategyTestBase.t.sol";

abstract contract LayerBankBorrowStrategyTestBase is StrategyTestBase {
    ICoreExt public CORE;
    address public LAB;

    bytes customParams;

    function _masterOracleDebtCalldata(uint256 debt_) internal view override returns (bytes memory) {
        // Note: LayerBank uses 18 decimals for USD, same as the master oracle
        uint256 _price = LayerBankBorrowStrategy(payable(address(position)))
            .layerBank()
            .CORE()
            .priceCalculator()
            .priceOf(address(BORROW_TOKEN));
        uint256 _debtInUsd = (debt_ * _price) / 10 ** IERC20Metadata(address(BORROW_TOKEN)).decimals();
        return abi.encodeCall(IMasterOracle.quoteUsdToToken, (address(DEPOSIT_TOKEN), _debtInUsd));
    }

    function _open(uint256 amountIn_, uint256 borrowAmount_) internal override {
        bytes memory _positionParams = abi.encode(abi.encode(DEPOSIT_TOKEN), customParams);
        (uint256 _previewedCf, uint256 _previewedIr, ) = strategy.previewBorrowParams(_positionParams);

        vm.prank(smartAccount);
        position.open(address(DEPOSIT_TOKEN), customParams, amountIn_, borrowAmount_);
        uint256 _cf = position.collateralFactor();
        uint256 _ir = position.interestRate();

        assertApproxEqRel(_cf, _previewedCf, 0.01e18);
        assertGt(_ir, _previewedIr);
        assertEq(_cf, 0.70e18);
        assertApproxEqAbs(_ir, 0.0131e15, 0.01e15);
        assertApproxEqAbs(position.healthFactor(), 3.5e18, 0.1e18);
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

    // There is no flash loan support on Hemi
    function test_open_leveraged() public override {}

    function test_close_leveraged() public override {}

    function test_push_leveraged() public override {}

    function test_pull_leveraged() public override {}

    function test_increase_x() public override {}

    function test_decrease_x() public override {}

    function _open_leveraged(uint256 depositAmount_, uint256) internal override {}

    function _close_leveraged() internal override {}

    function _push_leveraged(uint256 depositAmount_, uint256 leverageX_) internal override {}

    function _pull_leveraged(uint256 repayAmount_, uint256 withdrawAmount_) internal override {}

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

    function test_deposit() public override {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        uint256 _borrowAmountInAssets = (AMOUNT_IN * 20_00) / MAX_BPS;
        uint256 _borrowAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _borrowAmountInAssets); // 20% of deposit amount
        _open(AMOUNT_IN, _borrowAmount);

        // when
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _deposit(AMOUNT_IN);

        // then
        uint256 _expectedLTV = (_borrowAmountInAssets * 1e18) / (2 * AMOUNT_IN);
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.depositedAmount(), 2 * AMOUNT_IN, 0.005e18);
        // deposit minus borrow
        assertApproxEqRel(position.totalAllocated(), (2 * AMOUNT_IN) - _borrowAmountInAssets, 0.0075e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqAbs(BORROW_TOKEN.balanceOf(address(position)), _borrowAmount, 5);
    }

    function test_withdraw() public override {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        uint256 _borrowAmountInAssets = (AMOUNT_IN * 20_00) / MAX_BPS;
        uint256 _borrowAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _borrowAmountInAssets); // 20% of deposit amount
        _open(AMOUNT_IN, _borrowAmount);

        // when
        uint256 _withdrawAmount = AMOUNT_IN / 10;
        _withdraw(_withdrawAmount);

        // then
        uint256 _expectedLTV = (_borrowAmountInAssets * 1e18) / (AMOUNT_IN - _withdrawAmount);
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.depositedAmount(), AMOUNT_IN - _withdrawAmount, 0.0075e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN - _withdrawAmount - _borrowAmountInAssets, 0.015e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), _withdrawAmount);
        assertApproxEqAbs(BORROW_TOKEN.balanceOf(address(position)), _borrowAmount, 5);
    }

    function test_borrow() public override {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        uint256 _borrowAmountInAssets = (AMOUNT_IN * 20_00) / MAX_BPS;
        uint256 _borrowAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _borrowAmountInAssets); // 20% of deposit amount
        _open(AMOUNT_IN, _borrowAmount);

        // when
        uint256 _newBorrowAmountInAssets = AMOUNT_IN / 10;
        uint256 _totalBorrowAmountInAssets = _borrowAmountInAssets + _newBorrowAmountInAssets;
        uint256 _newBorrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            _newBorrowAmountInAssets
        );
        _borrow(_newBorrowAmount);

        // then
        uint256 _expectedLTV = (_totalBorrowAmountInAssets * 1e18) / position.depositedAmount();
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.01e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN - _totalBorrowAmountInAssets, 0.015e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), _borrowAmount + _newBorrowAmount, 5);
    }

    function test_repay() public override {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        uint256 _borrowAmountInAssets = (AMOUNT_IN * 20_00) / MAX_BPS;
        uint256 _borrowAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _borrowAmountInAssets); // 20% of deposit amount
        _open(AMOUNT_IN, _borrowAmount);

        // when
        uint256 _repayAmount = position.borrowedAmount() / 2;
        uint256 _repayAmountInAssets = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), _repayAmount);
        _repay(_repayAmount);

        // then
        uint256 _expectedLTV = ((_borrowAmountInAssets - _repayAmountInAssets) * 1e18) / position.depositedAmount();
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), AMOUNT_IN + _repayAmountInAssets - _borrowAmountInAssets, 0.01e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), _borrowAmount - _repayAmount, 5);
    }

    function test_repayAndWithdraw() public override {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        uint256 _borrowAmountInAssets = (AMOUNT_IN * 20_00) / MAX_BPS;
        uint256 _borrowAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _borrowAmountInAssets); // 20% of deposit amount
        _open(AMOUNT_IN, _borrowAmount);

        uint256 depositedAmountBefore = position.depositedAmount();

        // when
        uint256 _repayAmount = position.borrowedAmount() / 2;
        uint256 _repayAmountInAssets = oracle.quote(address(BORROW_TOKEN), address(DEPOSIT_TOKEN), _repayAmount);
        uint256 _withdrawAmount = AMOUNT_IN / 10;
        _repayAndWithdraw(_repayAmount, _withdrawAmount);

        // then
        uint256 _expectedLTV = ((_borrowAmountInAssets - _repayAmountInAssets) * 1e18) /
            (depositedAmountBefore - _withdrawAmount);
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(
            position.totalAllocated(),
            AMOUNT_IN + _repayAmountInAssets - _withdrawAmount - _borrowAmountInAssets,
            0.01e18
        );
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), _withdrawAmount);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), _repayAmount, 0.00005e18);
    }

    function test_depositAndBorrow() public override {
        // given
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        uint256 _borrowAmountInAssets = (AMOUNT_IN * 20_00) / MAX_BPS;
        uint256 _borrowAmount = oracle.quote(address(DEPOSIT_TOKEN), address(BORROW_TOKEN), _borrowAmountInAssets); // 20% of deposit amount
        _open(AMOUNT_IN, _borrowAmount);

        // when
        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _depositAndBorrow(AMOUNT_IN, _borrowAmount);

        // then
        uint256 _expectedLTV = (2 * _borrowAmountInAssets * 1e18) / (2 * AMOUNT_IN);
        assertApproxEqAbs(position.ltv(), _expectedLTV, 0.005e18);
        assertApproxEqRel(position.totalAllocated(), (2 * AMOUNT_IN) - (2 * _borrowAmountInAssets), 0.0075e18);
        assertApproxEqRel(position.totalShares(), position.totalAllocated(), 0.01e18);
        assertEq(DEPOSIT_TOKEN.balanceOf(address(position)), 0);
        assertApproxEqRel(BORROW_TOKEN.balanceOf(address(position)), 2 * _borrowAmount, 0.001e18);
    }

    function test_claim() public {
        // open position
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        // prepare LABDistributor
        LABDistributorMock _labDistributor = new LABDistributorMock(LAB);
        vm.prank(CORE.owner());
        CORE.setLABDistributor(address(_labDistributor));

        address _rewardToken = LAB;
        uint256 _rewardAmount = 100e18;

        // deal reward token to distributor for claim
        deal(_rewardToken, address(_labDistributor), _rewardAmount);
        // deal reward token to swapper for swap
        deal(_rewardToken, address(swapper), _rewardAmount);
        // update reward token price
        // MasterOracleMock(address(oracle)).updatePrice(address(_rewardToken), 0.001e18);

        // prepare swap params
        SwapParams[] memory _swapParams = new SwapParams[](1);
        _swapParams[0] = SwapParams({
            executorIndex: 0,
            tokenIn: IERC20(_rewardToken),
            tokenOut: position.asset(),
            amountIn: _rewardAmount,
            amountOutMin: 0,
            receiver: address(position),
            refundAddress: address(position),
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

        vm.startPrank(smartAccount);
        position.claim(_claimParams);
        position.swapAndAllocate(_swapParams);
        vm.stopPrank();

        // verify totalAllocated is increased due to reward
        assertGt(position.totalAllocated(), _totalAllocatedBefore);
    }
}
