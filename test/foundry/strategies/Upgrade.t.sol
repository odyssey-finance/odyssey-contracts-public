// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {Synth} from "src/components/Synth.sol";
import {SwapAggregator} from "src/components/SwapAggregator.sol";
import {SynthStrategy} from "src/strategies/SynthStrategy.sol";
import {IStrategy as IStrategyBase} from "src/interfaces/IStrategy.sol";
import {IPositionRegistry as IPositionRegistryBase} from "src/interfaces/IPositionRegistry.sol";

interface IStrategy is IStrategyBase {
    function upgrade() external;

    function owner() external view returns (address);
}

interface IPositionRegistry is IPositionRegistryBase {
    function owner() external view returns (address);

    function updateImplementation(uint256 strategyId_, address newImplementation_) external;
}

contract StrategyUpgrade_Test is Test {
    IStrategy position = IStrategy(0x60D1e4E11D44ab977Be8C540a32C462c7d1f7CbC);
    IPositionRegistry positionRegistry = IPositionRegistry(0xeE156D8ea7b96a5524CcC3CF9283ab85E80E9534);
    SynthStrategy newVersion;
    SwapAggregator swapAggregator = SwapAggregator(0xC4662fC39688ec1646dEab76213ed41914C6Fac6);
    Synth synth = Synth(0xB5F80BF7A44e1f470CdD6aE76728B7f270774Da1);

    function setUp() public {
        // Note: Block just after the v1.1.1 release
        vm.createSelectFork(vm.envString("BASE_FORK_NODE_URL"), 36658450);

        newVersion = new SynthStrategy(swapAggregator, synth);
    }

    function test_upgrade() public {
        assertEq(position.isOpen(), true);

        // List new version (with migrate logic)
        vm.startPrank(positionRegistry.owner());
        positionRegistry.updateImplementation(position.strategyId(), address(newVersion));
        vm.stopPrank();

        // Upgrade position
        vm.startPrank(position.owner());
        position.upgrade();
        vm.stopPrank();

        assertEq(position.isOpen(), true);
    }
}
