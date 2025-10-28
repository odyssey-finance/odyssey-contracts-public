// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {EulerV2} from "src/components/EulerV2.sol";
import {EulerV2BorrowStrategy} from "src/strategies/EulerV2BorrowStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {IMasterOracle} from "src/mock/MasterOracleMock.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {DistributorMock} from "src/mock/DistributorMock.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {MainnetTestHelper} from "../helpers/MainnetTestHelper.sol";
import {EulerV2BorrowStrategyTestBase} from "../strategies/EulerV2BorrowStrategyTestBase.t.sol";

contract EulerV2BorrowStrategy_Ethereum_WETH_USDC_Test is EulerV2BorrowStrategyTestBase {
    EulerV2 eulerV2;

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return MainnetTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        _distributor = new DistributorMock();
        eulerV2 = new EulerV2(_distributor);
        strategy = new EulerV2BorrowStrategy(swapAggregator, eulerV2);
    }

    function _customSetUp() internal override {
        EUL = Addresses.EUL;
        DEPOSIT_TOKEN = Addresses.WETH;
        BORROW_TOKEN = Addresses.USDC;
        positionParams = abi.encode(
            abi.encode(address(DEPOSIT_TOKEN)),
            abi.encode(Addresses.eWETH_prime, Addresses.eUSDC_prime)
        );

        AMOUNT_IN = 10e18;
        LEVERAGE_X = 1.5e18;

        oracle = Addresses.MASTER_ORACLE;
        swapper = new SwapperMock(oracle);

        // For testing purposes, this call is being made from `SwapperMock`
        vm.mockCall(
            address(Addresses.MASTER_ORACLE),
            abi.encodeWithSelector(IMasterOracle.quote.selector, Addresses.EUL, DEPOSIT_TOKEN),
            abi.encode(0.00008e8)
        );

        deal(address(DEPOSIT_TOKEN), address(swapper), 10_000e18);
        deal(address(BORROW_TOKEN), address(swapper), 1_000_000e6);
    }

    function _assertsAfterOpening() internal view override {
        assertEq(position.collateralFactor(), 0.83e18);
        assertApproxEqAbs(position.interestRate(), 0.05e18, 0.001e18);
        assertApproxEqAbs(position.healthFactor(), 4.15e18, 0.001e18);
    }

    function test_oracle() external view {
        address tokenIn = address(Addresses.USDC);
        address tokenOut = address(Addresses.WBTC);
        uint256 amountIn = 20_000e6;

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quote(tokenIn, tokenOut, amountIn),
            eulerV2.quote(Addresses.eUSDC_prime, tokenIn, tokenOut, amountIn),
            0.01e18
        );

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quoteTokenToUsd(tokenIn, amountIn),
            eulerV2.quoteTokenToUsd(Addresses.eUSDC_prime, tokenIn, amountIn),
            0.01e18
        );
    }
}

contract EulerV2BorrowStrategy_Ethereum_wstETH_WETH_Test is EulerV2BorrowStrategyTestBase {
    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return MainnetTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        _distributor = new DistributorMock();
        EulerV2 eulerV2 = new EulerV2(_distributor);
        strategy = new EulerV2BorrowStrategy(swapAggregator, eulerV2);
    }

    function _customSetUp() internal override {
        DEPOSIT_TOKEN = Addresses.wstETH;
        BORROW_TOKEN = Addresses.WETH;
        positionParams = abi.encode(
            abi.encode(address(DEPOSIT_TOKEN)),
            abi.encode(Addresses.ewstETH_prime, Addresses.eWETH_prime)
        );

        AMOUNT_IN = 0.1e18;
        LEVERAGE_X = 1.5e18;

        oracle = Addresses.MASTER_ORACLE;
        swapper = new SwapperMock(oracle);

        deal(address(DEPOSIT_TOKEN), address(swapper), 10_000e18);
        deal(address(BORROW_TOKEN), address(swapper), 10_000e18);
    }

    // Not testing claiming here to keep it simple
    // It is already being tested in `EulerV2BorrowStrategy_Ethereum_WETH_USDC_Test`
    function test_claim() public override {}
}
