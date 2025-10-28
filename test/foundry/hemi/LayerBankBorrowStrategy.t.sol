// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {LayerBank} from "src/components/LayerBank.sol";
import {LayerBankBorrowStrategy} from "src/strategies/LayerBankBorrowStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {IMasterOracle} from "src/mock/MasterOracleMock.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {HemiAddresses as Addresses} from "../helpers/HemiAddresses.sol";
import {LayerBankBorrowStrategyTestBase} from "../strategies/LayerBankBorrowStrategyTestBase.t.sol";

contract LayerBankBorrowStrategyTest is LayerBankBorrowStrategyTestBase {
    LayerBank layerBank;

    function _forkSetUp() internal override {
        vm.createSelectFork(vm.envString("HEMI_FORK_NODE_URL"), vm.envUint("HEMI_FORK_BLOCK_NUMBER"));
    }

    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {}

    function _deployStrategyImpl() internal override {
        layerBank = new LayerBank(Addresses.WETH, Addresses.CORE);
        strategy = new LayerBankBorrowStrategy(swapAggregator, layerBank);
    }

    function _customSetUp() internal override {
        oracle = Addresses.MASTER_ORACLE;
        swapper = new SwapperMock(oracle);

        // For testing purposes, this call is being made from `SwapperMock`
        vm.mockCall(
            address(oracle),
            abi.encodeWithSelector(IMasterOracle.quote.selector, Addresses.LAB, Addresses.WETH),
            abi.encode(0.00001e8)
        );

        CORE = Addresses.CORE;
        LAB = Addresses.LAB;
        DEPOSIT_TOKEN = Addresses.WETH;
        BORROW_TOKEN = Addresses.WBTC;
        address layerBankDepositToken = address(Addresses.lETH);
        address layerBankBorrowToken = address(Addresses.lWBTC);
        positionParams = abi.encode(abi.encode(DEPOSIT_TOKEN), abi.encode(layerBankDepositToken, layerBankBorrowToken));

        AMOUNT_IN = 10e18;
        LEVERAGE_X = 1.5e18; // NOTE: There is no flashloan on Hemi at the time of writing this test

        deal(address(DEPOSIT_TOKEN), address(swapper), 1_000_000e18);
        deal(address(BORROW_TOKEN), address(swapper), 1_000_000e8);

        // Raise market caps
        uint256 _depositTokenCap = 100_000e18;
        uint256 _borrowTokenCap = 100e8;
        address _owner = CORE.owner();

        address[] memory _markets = new address[](2);
        _markets[0] = layerBankDepositToken;
        _markets[1] = layerBankBorrowToken;

        uint256[] memory _caps = new uint256[](2);
        _caps[0] = _depositTokenCap;
        _caps[1] = _borrowTokenCap;

        vm.startPrank(_owner);
        CORE.setMarketSupplyCaps(_markets, _caps);
        CORE.setMarketBorrowCaps(_markets, _caps);
        CORE.setCollateralFactor(layerBankDepositToken, 0.70e18);
        CORE.setCollateralFactor(layerBankBorrowToken, 0.70e18);
        vm.stopPrank();

        // Add liquidity in LayerBank
        uint256 _supplyAmount = _borrowTokenCap / 2;
        deal(address(BORROW_TOKEN), address(this), _supplyAmount);
        BORROW_TOKEN.approve(layerBankBorrowToken, _supplyAmount);
        CORE.supply(layerBankBorrowToken, _supplyAmount);
    }

    function test_oracle() external view {
        address WETH = address(Addresses.WETH);
        address WBTC = address(Addresses.WBTC);
        address msBTC = address(Addresses.msBTC);
        address msETH = address(Addresses.msETH);

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quote(msETH, msBTC, 10e18) / 1e10, // Adjusting decimals because msBTC has 18 decimals instead of 8
            layerBank.quote(WETH, WBTC, 10e18),
            0.01e18
        );

        assertApproxEqRel(
            Addresses.MASTER_ORACLE.quoteTokenToUsd(msETH, 0.5e18),
            layerBank.quoteTokenToUsd(WETH, 0.5e18),
            0.01e18
        );
    }
}
