// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {EulerV2} from "src/components/EulerV2.sol";
import {EulerV2BorrowStrategy} from "src/strategies/EulerV2BorrowStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {DistributorMock} from "src/mock/DistributorMock.sol";
import {BaseAddresses as Addresses} from "../helpers/BaseAddresses.sol";
import {BaseTestHelper} from "../helpers/BaseTestHelper.sol";
import {EulerV2BorrowStrategyTestBase} from "../strategies/EulerV2BorrowStrategyTestBase.t.sol";

contract EulerV2BorrowStrategy_Base_WETH_USDC_Test is EulerV2BorrowStrategyTestBase {
    function _forkSetUp() internal override {
        vm.createSelectFork(vm.envString("BASE_FORK_NODE_URL"), vm.envUint("BASE_FORK_BLOCK_NUMBER"));
    }

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return BaseTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        _distributor = new DistributorMock();
        EulerV2 eulerV2 = new EulerV2(_distributor);
        strategy = new EulerV2BorrowStrategy(swapAggregator, eulerV2);
    }

    function _customSetUp() internal override {
        DEPOSIT_TOKEN = Addresses.WETH;
        BORROW_TOKEN = Addresses.USDC;
        positionParams = abi.encode(abi.encode(address(DEPOSIT_TOKEN)), abi.encode(Addresses.eWETH, Addresses.eUSDC));

        AMOUNT_IN = 10e18;
        LEVERAGE_X = 1.5e18;

        oracle = Addresses.MASTER_ORACLE;
        swapper = new SwapperMock(oracle);

        deal(address(DEPOSIT_TOKEN), address(swapper), 10_000e18);
        deal(address(BORROW_TOKEN), address(swapper), 1_000_000e6);
    }

    function _assertsAfterOpening() internal view override {
        uint256 _cf = position.collateralFactor();
        uint256 _ir = position.interestRate();

        assertEq(_cf, 0.85e18);
        assertApproxEqAbs(_ir, 0.04e18, 0.001e18);
        assertApproxEqAbs(position.healthFactor(), 4.25e18, 0.1e18);
    }

    // Not testing claiming here to keep it simple
    // It is already being tested in `EulerV2BorrowStrategy_Ethereum_WETH_USDC_Test`
    function test_claim() public override {}
}

contract EulerV2BorrowStrategy_Base_wstETH_WETH_Test is EulerV2BorrowStrategyTestBase {
    function _forkSetUp() internal override {
        vm.createSelectFork(vm.envString("BASE_FORK_NODE_URL"), vm.envUint("BASE_FORK_BLOCK_NUMBER"));
    }

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return BaseTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        _distributor = new DistributorMock();
        EulerV2 eulerV2 = new EulerV2(_distributor);
        strategy = new EulerV2BorrowStrategy(swapAggregator, eulerV2);
    }

    function _customSetUp() internal override {
        DEPOSIT_TOKEN = Addresses.wstETH;
        BORROW_TOKEN = Addresses.WETH;
        positionParams = abi.encode(abi.encode(address(DEPOSIT_TOKEN)), abi.encode(Addresses.ewstETH, Addresses.eWETH));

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
