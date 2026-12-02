// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Test, console2} from "forge-std/Test.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {SimplestStrategyMock} from "src/mock/SimplestStrategyMock.sol";
import {SimplestStrategyMockNew} from "src/mock/SimplestStrategyMockNew.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {FeePolicyMock} from "src/mock/FeePolicyMock.sol";
import {MainnetAddresses as Addresses} from "./helpers/MainnetAddresses.sol";
import {SwapAggregator} from "src/components/SwapAggregator.sol";

contract PositionRegistry_Test is Test {
    IERC20 constant aDAI = IERC20(0x028171bCA77440897B824Ca71D1c56caC55b68A3);

    SwapAggregator swapAggregator;

    PositionRegistry positionRegistry;
    FeePolicyMock feePolicyA;
    FeePolicyMock feePolicyB;
    FeePolicyMock feePolicyC;

    address feeCollector = address(9876543210);
    address alice = address(0xA);

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        swapAggregator = new SwapAggregator(
            address(Addresses.SWAPPER),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0)
        );

        // Contracts
        PositionRegistry positionRegistryImpl = new PositionRegistry();
        ERC1967Proxy positionRegistryProxy = new ERC1967Proxy{salt: bytes32(0)}(
            address(positionRegistryImpl),
            abi.encodeWithSelector(PositionRegistry.initialize.selector, address(this), feeCollector)
        );
        positionRegistry = PositionRegistry(address(positionRegistryProxy));
        positionRegistry.updateFeeCollector(feeCollector);
        positionRegistry.updateSwapAggregator(swapAggregator);

        feePolicyA = new FeePolicyMock();
        feePolicyB = new FeePolicyMock();
        feePolicyC = new FeePolicyMock();

        // Account setup
        deal(address(Addresses.vaUSDC), alice, 1_000_000 * 10 ** 18);
        deal(address(Addresses.vaETH), alice, 1_000_000 * 10 ** 18);
    }

    function testFeePolicies() public {
        // given
        uint256 salt;
        SimplestStrategyMock strategy = new SimplestStrategyMock();

        uint256 strategyId1 = positionRegistry.addStrategy(address(strategy), address(feePolicyA));
        uint256 strategyId2 = positionRegistry.addStrategy(address(strategy), address(feePolicyB));
        vm.expectRevert(PositionRegistry.StrategyAlreadyExists.selector);
        positionRegistry.addStrategy(address(strategy), address(feePolicyA));

        SimplestStrategyMock p1 = SimplestStrategyMock(positionRegistry.deployPosition(alice, strategyId1, salt++));
        SimplestStrategyMock p2 = SimplestStrategyMock(positionRegistry.deployPosition(alice, strategyId2, salt++));

        vm.startPrank(alice);
        p1.open(abi.encode(abi.encode(address(0)), bytes("")), abi.encode(0));
        p2.open(abi.encode(abi.encode(address(0)), bytes("")), abi.encode(0));
        vm.stopPrank();

        // when
        vm.expectRevert(PositionRegistry.StrategyAlreadyExists.selector);
        positionRegistry.updateFeePolicy(strategyId2, address(feePolicyA)); // revert if duplicating

        SimplestStrategyMock p3 = SimplestStrategyMock(positionRegistry.deployPosition(alice, strategyId1, salt++));
        positionRegistry.updateFeePolicy(strategyId1, address(feePolicyC)); // should get new policy when opening

        vm.prank(alice);
        p3.open(abi.encode(abi.encode(address(0)), bytes("")), abi.encode(0));

        // then
        assertEq(address(p1.feePolicy()), address(feePolicyA));
        assertEq(address(p2.feePolicy()), address(feePolicyB));
        assertEq(address(p3.feePolicy()), address(feePolicyC));
    }

    function testStrategies() public {
        // given
        SimplestStrategyMock strategyA = new SimplestStrategyMock();
        SimplestStrategyMock strategyB = new SimplestStrategyMock();

        uint256 strategyId1 = positionRegistry.addStrategy(address(strategyA), address(feePolicyA));
        uint256 strategyId2 = positionRegistry.addStrategy(address(strategyB), address(feePolicyA));

        // when-then
        vm.expectRevert(PositionRegistry.StrategyAlreadyExists.selector);
        positionRegistry.updateImplementation(strategyId2, address(strategyA));

        // verify that can not unrelated strategy via updateImplementation
        SimplestStrategyMockNew strategyC = new SimplestStrategyMockNew();
        vm.expectRevert(PositionRegistry.InvalidImplementation.selector);
        positionRegistry.updateImplementation(strategyId1, address(strategyC));

        // verify that adding new impl without NAME() will fail
        address fakeStrategy = address(feePolicyA);
        vm.expectRevert(PositionRegistry.InvalidImplementation.selector);
        positionRegistry.updateImplementation(strategyId2, fakeStrategy);

        // verify that updateImplementation skip name check when added strategy is missing NAME().
        uint256 strategyId3 = positionRegistry.addStrategy(fakeStrategy, address(feePolicyA));
        positionRegistry.updateImplementation(strategyId3, address(strategyC));
    }

    function testKeepers() public {
        // given
        assertFalse(positionRegistry.isKeeper(alice));
        positionRegistry.addKeeper(feeCollector);
        assertTrue(positionRegistry.isKeeper(feeCollector));

        // when
        vm.expectRevert(PositionRegistry.CouldNotAddKeeper.selector);
        positionRegistry.addKeeper(feeCollector);

        vm.expectRevert(PositionRegistry.CouldNotRemoveKeeper.selector);
        positionRegistry.removeKeeper(alice);

        positionRegistry.addKeeper(alice);
        positionRegistry.removeKeeper(feeCollector);

        // then
        assertTrue(positionRegistry.isKeeper(alice));
        assertFalse(positionRegistry.isKeeper(feeCollector));
    }

    function testCalldataWhitelist() public {
        // Test setup
        address target = address(0x1234567890123456789012345678901234567890);
        address to = address(0x4567890123456789012345678901234567890123);
        uint256 amount = 1000;

        // Test 1: Empty whitelist - should return false
        bytes memory transferCalldata = abi.encodeWithSignature("transfer(address,uint256)", to, amount);
        assertFalse(positionRegistry.isCalldataWhitelisted(target, transferCalldata));

        // Test 2: Add exact calldata to whitelist
        positionRegistry.addCalldataToWhitelist(target, transferCalldata);
        assertTrue(positionRegistry.isCalldataWhitelisted(target, transferCalldata));

        // Test 3: Different calldata should return false
        bytes memory differentCalldata = abi.encodeWithSignature("transfer(address,uint256)", to, 2000);
        assertFalse(positionRegistry.isCalldataWhitelisted(target, differentCalldata));

        // Test 4: Different target should return false
        address differentTarget = address(0x9999999999999999999999999999999999999999);
        assertFalse(positionRegistry.isCalldataWhitelisted(differentTarget, transferCalldata));

        // Test 5: Remove from whitelist
        positionRegistry.removeCalldataFromWhitelist(target, transferCalldata);
        assertFalse(positionRegistry.isCalldataWhitelisted(target, transferCalldata));
    }

    function testCalldataWhitelistWithEmptyCalldata() public {
        address target = address(0x1234567890123456789012345678901234567890);

        // Test with empty calldata (should whitelist any calldata for this target)
        bytes memory emptyCalldata = "";
        positionRegistry.addCalldataToWhitelist(target, emptyCalldata);

        // Any calldata should now be whitelisted for this target
        bytes memory transferCalldata = abi.encodeWithSignature("transfer(address,uint256)", address(0x1), 1000);
        assertTrue(positionRegistry.isCalldataWhitelisted(target, transferCalldata));

        bytes memory approveCalldata = abi.encodeWithSignature("approve(address,uint256)", address(0x2), 2000);
        assertTrue(positionRegistry.isCalldataWhitelisted(target, approveCalldata));
    }

    function testCalldataWhitelistFunctionSelector() public {
        address target = address(0x1234567890123456789012345678901234567890);

        // Test with function selector only (empty calldata after selector)
        bytes4 transferSelector = 0xa9059cbb; // transfer(address,uint256)
        bytes memory selectorOnlyCalldata = abi.encodePacked(transferSelector);

        positionRegistry.addCalldataToWhitelist(target, selectorOnlyCalldata);

        // Any transfer call should be whitelisted
        bytes memory transferCalldata1 = abi.encodeWithSignature("transfer(address,uint256)", address(0x1), 1000);
        bytes memory transferCalldata2 = abi.encodeWithSignature("transfer(address,uint256)", address(0x2), 2000);

        assertTrue(positionRegistry.isCalldataWhitelisted(target, transferCalldata1));
        assertTrue(positionRegistry.isCalldataWhitelisted(target, transferCalldata2));

        // But other function calls should not be whitelisted
        bytes memory approveCalldata = abi.encodeWithSignature("approve(address,uint256)", address(0x1), 1000);
        assertFalse(positionRegistry.isCalldataWhitelisted(target, approveCalldata));
    }

    function testCalldataWhitelistOnlyOwner() public {
        address target = address(0x1234567890123456789012345678901234567890);
        bytes memory transferCalldata = abi.encodeWithSignature("transfer(address,uint256)", address(0x1), 1000);

        // Test that only owner can add/remove from whitelist
        vm.prank(alice);
        vm.expectRevert();
        positionRegistry.addCalldataToWhitelist(target, transferCalldata);

        vm.prank(alice);
        vm.expectRevert();
        positionRegistry.removeCalldataFromWhitelist(target, transferCalldata);
    }

    function testCalldataWhitelistComplexScenarios() public {
        address target1 = address(0x1111111111111111111111111111111111111111);
        address target2 = address(0x2222222222222222222222222222222222222222);

        // Scenario 1: Multiple targets with different permissions
        bytes memory transferCalldata = abi.encodeWithSignature("transfer(address,uint256)", address(0x1), 1000);
        bytes memory approveCalldata = abi.encodeWithSignature("approve(address,uint256)", address(0x2), 2000);

        // Add specific permissions
        positionRegistry.addCalldataToWhitelist(target1, transferCalldata);
        positionRegistry.addCalldataToWhitelist(target2, approveCalldata);

        // Test permissions
        assertTrue(positionRegistry.isCalldataWhitelisted(target1, transferCalldata));
        assertFalse(positionRegistry.isCalldataWhitelisted(target1, approveCalldata));
        assertFalse(positionRegistry.isCalldataWhitelisted(target2, transferCalldata));
        assertTrue(positionRegistry.isCalldataWhitelisted(target2, approveCalldata));

        // Scenario 2: Same target (value is now ignored)
        positionRegistry.addCalldataToWhitelist(target1, transferCalldata);

        assertTrue(positionRegistry.isCalldataWhitelisted(target1, transferCalldata));
    }

    function testUpdateUsingMasterOracle() public {
        // given
        uint256 _strategyId = positionRegistry.addStrategy(address(new SimplestStrategyMock()), address(feePolicyA));
        address _token = address(Addresses.vaUSDC);
        assertFalse(positionRegistry.isUsingMasterOracle(_token, _strategyId));

        // when
        vm.expectEmit(address(positionRegistry));
        emit PositionRegistry.UsingMasterOracleUpdated(_token, _strategyId, true);
        positionRegistry.updateUsingMasterOracle(_token, _strategyId, true);

        // then
        assertTrue(positionRegistry.isUsingMasterOracle(_token, _strategyId));
        assertFalse(positionRegistry.isUsingMasterOracle(_token, _strategyId + 1));
        assertFalse(positionRegistry.isUsingMasterOracle(address(Addresses.vaETH), _strategyId));

        // when
        positionRegistry.updateUsingMasterOracle(_token, _strategyId, false);

        // then
        assertFalse(positionRegistry.isUsingMasterOracle(_token, _strategyId));
    }

    function testUpdateUsingMasterOracleReverts() public {
        uint256 _strategyId = positionRegistry.addStrategy(address(new SimplestStrategyMock()), address(feePolicyA));

        vm.prank(alice);
        vm.expectRevert();
        positionRegistry.updateUsingMasterOracle(address(Addresses.vaUSDC), _strategyId, true);

        vm.expectRevert(PositionRegistry.AddressIsNull.selector);
        positionRegistry.updateUsingMasterOracle(address(0), _strategyId, true);

        vm.expectRevert(PositionRegistry.StrategyDoesNotExist.selector);
        positionRegistry.updateUsingMasterOracle(address(Addresses.vaUSDC), _strategyId + 1, true);
    }
}
