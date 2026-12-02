// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Synth} from "src/components/Synth.sol";
import {SynthStrategy} from "src/strategies/SynthStrategy.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {MainnetTestHelper} from "../helpers/MainnetTestHelper.sol";
import {SynthStrategyTestBase} from "../strategies/SynthStrategyTestBase.t.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";

contract SynthStrategyTest is SynthStrategyTestBase {
    function _getFlashLenders() internal override returns (FlashLoanExecutor.FlashLender[] memory) {
        return MainnetTestHelper.prepareFlashLenders();
    }

    function _deployStrategyImpl() internal override {
        Synth synth = new Synth(Addresses.SYNTH_POOL);
        strategy = new SynthStrategy(synth);
    }

    function _customSetUp() internal override {
        oracle = Addresses.MASTER_ORACLE;
        swapper = Addresses.SWAPPER;

        AMOUNT_IN = 100e18;
        LEVERAGE_X = 1.5e18;

        DEPOSIT_TOKEN = Addresses.vaUSDC;
        BORROW_TOKEN = Addresses.msUSD;
        FLASH_TOKEN = Addresses.USDC;
    }

    function _masterOracleDebtCalldata(uint256 debt_) internal view override returns (bytes memory) {
        uint256 _debtInUsd = Addresses.SYNTH_POOL.masterOracle().quoteTokenToUsd(address(BORROW_TOKEN), debt_);
        return abi.encodeCall(IMasterOracle.quoteUsdToToken, (address(DEPOSIT_TOKEN), _debtInUsd));
    }
}
