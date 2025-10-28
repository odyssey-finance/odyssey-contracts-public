// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {EulerV2} from "src/components/EulerV2.sol";
import {EulerV2BorrowStrategy} from "src/strategies/EulerV2BorrowStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {IMasterOracle} from "src/mock/MasterOracleMock.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {DistributorMock} from "src/mock/DistributorMock.sol";
import {PlasmaAddresses as Addresses} from "../helpers/PlasmaAddresses.sol";
import {PlasmaTestHelper} from "../helpers/PlasmaTestHelper.sol";
import {EulerV2BorrowStrategyTestBase} from "../strategies/EulerV2BorrowStrategyTestBase.t.sol";

contract EulerV2BorrowStrategy_Plasma_WETH_USDT0_Test is EulerV2BorrowStrategyTestBase {
    EulerV2 eulerV2;

    function _forkSetUp() internal override {
        vm.createSelectFork(vm.envString("PLASMA_FORK_NODE_URL"), vm.envUint("PLASMA_FORK_BLOCK_NUMBER"));
    }

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return PlasmaTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        _distributor = new DistributorMock();
        eulerV2 = new EulerV2(_distributor);
        strategy = new EulerV2BorrowStrategy(swapAggregator, eulerV2);
    }

    function _customSetUp() internal override {
        EUL = Addresses.EUL;
        DEPOSIT_TOKEN = Addresses.WETH;
        BORROW_TOKEN = Addresses.USDT0;
        positionParams = abi.encode(
            abi.encode(address(DEPOSIT_TOKEN)),
            abi.encode(Addresses.eWETH_VAULT, Addresses.eUSDT0_VAULT)
        );

        AMOUNT_IN = 0.5e18;
        LEVERAGE_X = 1.5e18;

        oracle = Addresses.MASTER_ORACLE;
        swapper = new SwapperMock(oracle);

        // For testing purposes, this call is being made from `SwapperMock`
        vm.mockCall(
            address(Addresses.MASTER_ORACLE),
            abi.encodeWithSelector(IMasterOracle.quote.selector, Addresses.EUL, DEPOSIT_TOKEN),
            abi.encode(0.00192e8)
        );

        deal(address(DEPOSIT_TOKEN), address(swapper), 10_000e18);
        deal(address(BORROW_TOKEN), address(swapper), 100_000e6);
    }

    function _assertsAfterOpening() internal view override {
        assertEq(position.collateralFactor(), 0.81e18);
        assertApproxEqAbs(position.interestRate(), 0.068e18, 0.001e18);
        assertApproxEqAbs(position.healthFactor(), 4.05e18, 0.001e18);
    }

    function test_oracle() external view {
        address tokenIn = address(Addresses.USDT0);
        address tokenOut = address(Addresses.WETH);
        uint256 amountIn = 5_000e6;

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quote(tokenIn, tokenOut, amountIn),
            eulerV2.quote(Addresses.eUSDT0_VAULT, tokenIn, tokenOut, amountIn),
            0.01e18
        );

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quoteTokenToUsd(tokenIn, amountIn),
            eulerV2.quoteTokenToUsd(Addresses.eUSDT0_VAULT, tokenIn, amountIn),
            0.01e18
        );
    }
}
