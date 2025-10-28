// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {CompoundV3} from "src/components/CompoundV3.sol";
import {CompoundV3VesperStrategy} from "src/strategies/CompoundV3VesperStrategy.sol";
import {Vesper} from "src/components/Vesper.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {IMasterOracle} from "src/mock/MasterOracleMock.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {MainnetTestHelper} from "../helpers/MainnetTestHelper.sol";
import {CompoundV3VesperStrategyTestBase} from "../strategies/CompoundV3VesperStrategyTestBase.t.sol";

contract CompoundV3VesperStrategyTest is CompoundV3VesperStrategyTestBase {
    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return MainnetTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        CompoundV3 compoundV3 = new CompoundV3(Addresses.REWARDS);
        Vesper vesper = new Vesper();
        strategy = new CompoundV3VesperStrategy(swapAggregator, compoundV3, vesper);
    }

    function _customSetUp() internal override {
        DEPOSIT_TOKEN = Addresses.WBTC;
        BORROW_TOKEN = Addresses.USDC;
        REWARD_TOKEN = Addresses.COMP;

        AMOUNT_IN = 10e8;

        positionParams = abi.encode(
            abi.encode(DEPOSIT_TOKEN),
            abi.encode(BORROW_TOKEN, Addresses.vaUSDC, Addresses.COMET)
        );
        oracle = Addresses.MASTER_ORACLE;
        swapper = new SwapperMock(oracle);

        // For testing purposes, this call is being made from `SwapperMock`
        vm.mockCall(
            address(Addresses.MASTER_ORACLE),
            abi.encodeWithSelector(IMasterOracle.quote.selector, Addresses.COMP, DEPOSIT_TOKEN),
            abi.encode(0.0005e8)
        );

        deal(address(Addresses.WBTC), address(swapper), 1_000e8);
        deal(address(Addresses.USDC), address(swapper), 1_000_000e6);
        deal(address(Addresses.COMP), address(swapper), 1_000_000e18);
    }
}
