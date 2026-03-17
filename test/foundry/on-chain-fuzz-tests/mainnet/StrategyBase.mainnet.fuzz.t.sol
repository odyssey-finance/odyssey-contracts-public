// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {StrategyBaseFuzzTest} from "../StrategyBase.fuzz.t.sol";

abstract contract StrategyBaseMainnetFuzzTest is StrategyBaseFuzzTest {
    function _forkSetUp() internal virtual override {
        vm.createSelectFork(vm.envString("MAINNET_NODE_URL"));
    }
}
