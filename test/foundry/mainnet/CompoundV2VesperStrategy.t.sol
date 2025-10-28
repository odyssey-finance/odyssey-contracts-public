// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {CompoundV2} from "src/components/CompoundV2.sol";
import {CompoundV2VesperStrategy} from "src/strategies/CompoundV2VesperStrategy.sol";
import {Vesper} from "src/components/Vesper.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {SwapperMock} from "src/mock/SwapperMock.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {MainnetTestHelper} from "../helpers/MainnetTestHelper.sol";
import {CompoundV2VesperStrategyTestBase} from "../strategies/CompoundV2VesperStrategyTestBase.t.sol";

contract CompoundV2VesperStrategyTest is CompoundV2VesperStrategyTestBase {
    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return MainnetTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        CompoundV2 compoundV2 = new CompoundV2(Addresses.WETH);
        Vesper vesper = new Vesper();
        strategy = new CompoundV2VesperStrategy(swapAggregator, compoundV2, vesper, oracle);
    }

    function _customSetUp() internal override {
        oracle = new MasterOracleMock();
        swapper = new SwapperMock(oracle);

        DEPOSIT_TOKEN = Addresses.WETH;
        BORROW_TOKEN = Addresses.USDC;

        positionParams = abi.encode(Addresses.cETH, Addresses.cUSDC, Addresses.vaUSDC);

        AMOUNT_IN = 10e18;

        MasterOracleMock(address(oracle)).updatePrice(address(Addresses.vaUSDC), 1.08e18);
        MasterOracleMock(address(oracle)).updatePrice(address(Addresses.USDC), 0.9926e18);
        MasterOracleMock(address(oracle)).updatePrice(address(Addresses.COMP), 53e18);
        MasterOracleMock(address(oracle)).updatePrice(address(Addresses.WETH), 3_000e18);

        deal(address(Addresses.USDC), address(swapper), 1_000_000e6);
        deal(address(Addresses.COMP), address(swapper), 1_000_000e18);
    }
}
