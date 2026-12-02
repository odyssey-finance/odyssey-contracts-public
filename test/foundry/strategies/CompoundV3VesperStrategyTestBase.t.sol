// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

import {SwapParams} from "src/strategies/Strategy.sol";
import {CompoundV3VesperStrategy} from "src/strategies/CompoundV3VesperStrategy.sol";

import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {IPositionRegistry} from "src/interfaces/IPositionRegistry.sol";
import {BorrowToYieldStrategyTestBase} from "./BorrowToYieldStrategyTestBase.t.sol";

abstract contract CompoundV3VesperStrategyTestBase is BorrowToYieldStrategyTestBase {
    bytes positionParams;
    address masterOracle = makeAddr("masterOracle");

    function _open(uint256 amountIn_, uint256 borrowAmount_) internal override {
        bytes memory _pushParams = abi.encode(amountIn_, borrowAmount_);
        (uint256 _previewedCf, uint256 _previewedIr, uint256 _previewedMBA) = strategy.previewBorrowParams(
            positionParams
        );

        vm.prank(smartAccount);
        position.open(positionParams, _pushParams);
        uint256 _cf = position.collateralFactor();
        uint256 _ir = position.interestRate();
        uint256 _mba = CompoundV3VesperStrategy(address(position)).comet().baseBorrowMin();

        assertApproxEqRel(_cf, _previewedCf, 0.01e18);
        assertApproxEqRel(_ir, _previewedIr, 0.05e18);
        assertEq(_cf, 0.8e18);
        assertApproxEqAbs(_ir, 0.035e18, 0.01e18);
        assertEq(_mba, _previewedMBA);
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
        position.close(abi.encode(_vPoolShares, _withdrawAmount));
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
            amountOutMin: 0,
            receiver: address(position),
            refundAddress: address(position),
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

        vm.startPrank(smartAccount);
        position.claim("");
        position.swapAndAllocate(_swapParams);
        vm.stopPrank();
    }

    /*//////////////////////////////////////////////////////////////
                             MASTER ORACLE
    //////////////////////////////////////////////////////////////*/

    /// @dev Only matches when the position queries the registry with its collateral and strategy id
    function _mockUsingMasterOracle(bool enabled_) internal {
        vm.mockCall(positionRegistry, abi.encodeWithSignature("masterOracle()"), abi.encode(masterOracle));
        vm.mockCall(
            positionRegistry,
            abi.encodeCall(IPositionRegistry.isUsingMasterOracle, (address(DEPOSIT_TOKEN), STRATEGY_ID)),
            abi.encode(enabled_)
        );
    }

    /// @dev Opens with 20% LTV and pulls all borrowed funds from the yield pool,
    /// so the net borrow position (debt - yield deposit) is roughly the whole debt
    function _openWithNetDebt() internal {
        uint256 _borrowAmount = oracle.quote(
            address(DEPOSIT_TOKEN),
            address(BORROW_TOKEN),
            (AMOUNT_IN * 20_00) / MAX_BPS
        );

        deal(address(DEPOSIT_TOKEN), address(position), AMOUNT_IN);
        _open(AMOUNT_IN, _borrowAmount);

        IERC20 _vPool = IERC20(address(CompoundV3VesperStrategy(address(position)).vPool()));
        _withdrawFromYield(_vPool.balanceOf(address(position)));
    }

    function _masterOracleDebtCalldata() internal view returns (bytes memory) {
        return abi.encodeWithSelector(IMasterOracle.quote.selector, address(BORROW_TOKEN), address(DEPOSIT_TOKEN));
    }

    function _openUsingMasterOracleWithNetDebt() internal {
        vm.etch(masterOracle, hex"00");
        _mockUsingMasterOracle(true);
        _openWithNetDebt();
    }

    function test_totalAllocated_usingMasterOracle() public {
        // given
        // Market pricing: net debt worth 18% of the deposit (instead of ~20% using the protocol's pricing)
        uint256 _marketDebtInAssets = (AMOUNT_IN * 18_00) / MAX_BPS;
        vm.mockCall(
            masterOracle,
            _masterOracleDebtCalldata(),
            abi.encode(_marketDebtInAssets)
        );

        // when
        _openUsingMasterOracleWithNetDebt();

        // then
        assertEq(position.totalAllocated(), position.depositedAmount() - _marketDebtInAssets);
        // Lending views keep using the protocol's oracle
        assertApproxEqAbs(position.ltv(), 0.2e18, 0.005e18);
    }

    function test_totalAllocated_masterOracleReverts() public {
        // given
        vm.mockCall(masterOracle, _masterOracleDebtCalldata(), abi.encode(0));
        _openUsingMasterOracleWithNetDebt();

        // when
        vm.mockCallRevert(masterOracle, _masterOracleDebtCalldata(), "oracle-failure");

        // then
        vm.expectRevert("oracle-failure");
        position.totalAllocated();
    }

    function test_totalAllocated_masterOracleDisabled_usesProtocolOracle() public {
        // given
        vm.mockCall(masterOracle, _masterOracleDebtCalldata(), abi.encode(0));
        _openUsingMasterOracleWithNetDebt();

        // when
        _mockUsingMasterOracle(false);

        // then
        assertApproxEqRel(position.totalAllocated(), (AMOUNT_IN * 80_00) / MAX_BPS, 0.005e18);
    }

    function test_totalAllocated_masterOracle_debtWorthMoreThanDeposit() public {
        // given
        vm.mockCall(masterOracle, _masterOracleDebtCalldata(), abi.encode(0));
        _openUsingMasterOracleWithNetDebt();

        // when
        vm.mockCall(masterOracle, _masterOracleDebtCalldata(), abi.encode(AMOUNT_IN * 2));

        // then
        assertEq(position.totalAllocated(), 0);
    }
}
