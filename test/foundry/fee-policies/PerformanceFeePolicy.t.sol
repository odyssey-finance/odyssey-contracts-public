// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ProtocolMockStrategy} from "src/mock/ProtocolMockStrategy.sol";
import {ProtocolMock} from "src/mock/ProtocolMock.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {PerformanceFeePolicy} from "src/fees/PerformanceFeePolicy.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {Constants} from "../helpers/Constants.sol";
import {SwapAggregator, SwapParams} from "src/components/SwapAggregator.sol";

contract PerformanceFeePolicy_Test is Test {
    IERC20 constant aDAI = IERC20(0x028171bCA77440897B824Ca71D1c56caC55b68A3);

    address feeCollector = address(9876543210);
    address keeper = address(123456789);
    address alice = address(0xA);

    ProtocolMock protocol;

    PositionRegistry positionRegistry;
    PerformanceFeePolicy performanceFeePolicy;
    ProtocolMockStrategy strategy;
    ProtocolMockStrategy position;
    SwapAggregator swapAggregator;

    uint256 strategyId;

    uint256 constant DEPOSIT_AMOUNT = 100e18;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        protocol = new ProtocolMock();

        swapAggregator = new SwapAggregator(address(Addresses.SWAPPER), address(0), address(0), address(0), address(0));

        PositionRegistry positionRegistryImpl = new PositionRegistry();
        ERC1967Proxy positionRegistryProxy = new ERC1967Proxy{salt: bytes32(0)}(
            address(positionRegistryImpl),
            abi.encodeWithSelector(PositionRegistry.initialize.selector, address(this), feeCollector, swapAggregator)
        );
        positionRegistry = PositionRegistry(address(positionRegistryProxy));
        positionRegistry.updateFeeCollector(feeCollector);
        positionRegistry.updateSwapAggregator(swapAggregator);
        positionRegistry.addKeeper(keeper);

        performanceFeePolicy = new PerformanceFeePolicy();
        vm.store(address(performanceFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));

        performanceFeePolicy.initialize({performanceFee_: 0.1e18, depositFee_: 0, withdrawFee_: 0});

        strategy = new ProtocolMockStrategy();

        strategyId = positionRegistry.addStrategy(address(strategy), address(performanceFeePolicy));

        position = ProtocolMockStrategy(positionRegistry.deployPosition(alice, strategyId, 0));

        deal(address(Addresses.vaUSDC), alice, 1_000_000e18);
    }

    function testSimple() public {
        // given
        bytes memory _positionParams = abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol));
        bytes memory _pushParams = abi.encode(aDAI, DEPOSIT_AMOUNT, 2e18);
        vm.startPrank(alice);
        Addresses.vaUSDC.transfer((address(position)), DEPOSIT_AMOUNT);
        position.open(_positionParams, _pushParams);

        // when
        vm.warp(block.timestamp + 180 days);
        deal(address(Addresses.vaUSDC), address(protocol), DEPOSIT_AMOUNT + 20e18);

        position.pull(bytes(""));
        position.collectPendingFees("");
        position.transferOut(Addresses.vaUSDC, type(uint256).max);
        vm.stopPrank();

        // then
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 2e18, 1e18);
        assertEq(Addresses.vaUSDC.balanceOf(address(position)), 0);
    }

    function testPerformanceFee() public {
        vm.startPrank(alice);

        // push
        bytes memory _positionParams = abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol));
        bytes memory _pushParams = abi.encode(aDAI, 100e18, 2e18);
        Addresses.vaUSDC.transfer((address(position)), 100e18);
        position.open(_positionParams, _pushParams);

        // 20e18 profit
        vm.warp(block.timestamp + 365 days);
        deal(address(Addresses.vaUSDC), address(protocol), Addresses.vaUSDC.balanceOf(address(protocol)) + 20e18);
        assertApproxEqAbs(position.totalAllocated(), 120e18, 0.1e18);

        // deposit 50e18
        Addresses.vaUSDC.transfer((address(position)), 50e18);
        position.deposit(abi.encode(50e18));
        position.collectPendingFees("");
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 2e18, 0.1e18);
        assertApproxEqAbs(position.totalAllocated(), 168e18, 0.1e18);

        // 50e18 profit
        vm.warp(block.timestamp + 365 days);
        deal(address(Addresses.vaUSDC), address(protocol), Addresses.vaUSDC.balanceOf(address(protocol)) + 50e18);
        assertApproxEqAbs(position.totalAllocated(), 218e18, 0.1e18);

        // withdraw
        position.withdraw(abi.encode(20e18));
        position.collectPendingFees("");
        position.transferOut(Addresses.vaUSDC, type(uint256).max);
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 7e18, 0.1e18);
        assertApproxEqAbs(position.totalAllocated(), 198e18, 0.1e18);

        // 80e18 profit
        vm.warp(block.timestamp + 365 days);
        deal(address(Addresses.vaUSDC), address(protocol), Addresses.vaUSDC.balanceOf(address(protocol)) + 80e18);
        assertApproxEqAbs(position.totalAllocated(), 278e18, 0.1e18);

        // deposit 100e18
        Addresses.vaUSDC.transfer((address(position)), 100e18);
        position.deposit(abi.encode(100e18));
        position.collectPendingFees("");
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 15e18, 0.1e18);
        assertApproxEqAbs(position.totalAllocated(), 370e18, 0.1e18);

        // 333e18 loss
        vm.warp(block.timestamp + 365 days);
        deal(address(Addresses.vaUSDC), address(protocol), Addresses.vaUSDC.balanceOf(address(protocol)) - 333e18);
        assertApproxEqAbs(position.totalAllocated(), 37e18, 0.1e18);

        // pull 18.5e18 (50%)
        position.withdraw(abi.encode(position.totalAllocated() / 2));
        position.transferOut(Addresses.vaUSDC, Addresses.vaUSDC.balanceOf(address(position)));
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 15e18, 0.1e18);
        assertApproxEqAbs(position.totalAllocated(), 18.5e18, 0.1e18);

        // 10e18 profit
        vm.warp(block.timestamp + 365 days);
        deal(address(Addresses.vaUSDC), address(protocol), Addresses.vaUSDC.balanceOf(address(protocol)) + 10e18);
        assertApproxEqAbs(position.totalAllocated(), 28.5e18, 0.1e18);

        // close

        // Note: Sending an empty array because there is no amount to claim
        (IERC20[] memory _tokens, ) = protocol.claimable();
        position.close(abi.encode(new SwapParams[](_tokens.length), bytes("")), bytes(""));
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 16e18, 0.1e18);
        assertEq(position.totalAllocated(), 0);

        vm.stopPrank();
    }

    function testCombinedFees() public {
        performanceFeePolicy = new PerformanceFeePolicy();
        vm.store(address(performanceFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));

        performanceFeePolicy.initialize({performanceFee_: 0.1e18, depositFee_: 0.01e18, withdrawFee_: 0.01e18});

        positionRegistry.updateFeePolicy(strategyId, address(performanceFeePolicy));
        position = ProtocolMockStrategy(positionRegistry.deployPosition(alice, strategyId, 1));

        // deposit 100
        vm.startPrank(alice);
        Addresses.vaUSDC.transfer((address(position)), 100e18);
        bytes memory _positionParams = abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol));
        bytes memory _pushParams = abi.encode(aDAI, 100e18, 2e18);
        position.open(_positionParams, _pushParams);

        // profit 20
        vm.warp(block.timestamp + 180 days);
        deal(address(Addresses.vaUSDC), address(protocol), 120e18);

        // withdraw 120
        position.pull("");
        assertEq(position.pendingFees(), 4.2e18); // 100*1% deposit fee + 20*10% performance fee + 120*1% withdraw fee

        vm.stopPrank();
    }

    function testPerformanceFeeWhenSnapshoting() public {
        // given performance fee = flat 10%, in fee = 1%, out fee = 1%
        performanceFeePolicy = new PerformanceFeePolicy();
        vm.store(address(performanceFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));
        performanceFeePolicy.initialize({performanceFee_: 0.1e18, depositFee_: 0.01e18, withdrawFee_: 0.01e18});
        positionRegistry.updateFeePolicy(strategyId, address(performanceFeePolicy));
        position = ProtocolMockStrategy(positionRegistry.deployPosition(alice, strategyId, 1));
        IERC20 _asset = Addresses.vaUSDC;

        vm.startPrank(alice);

        // open a position
        uint256 _openAmount = 100e18;
        uint256 _depositFee1 = _openAmount / 100; // 1% in fee
        _asset.transfer((address(position)), _openAmount);
        bytes memory _positionParams = abi.encode(abi.encode(_asset), abi.encode(protocol));
        bytes memory _pushParams = abi.encode(aDAI, _openAmount, 2e18);
        position.open(_positionParams, _pushParams);
        assertEq(position.pendingFees(), _depositFee1, "should store fee from openning");

        // accrues 40% APY
        uint256 _profit1 = _accrueYield({apy_: 0.4e18});
        assertEq(
            position.getUpdatedPendingFees() - position.pendingFees(),
            _profit1 / 10, // 10% performance fee
            "should calculate both stored and performance fees"
        );

        // collect pending fees
        position.collectPendingFees("");
        assertEq(position.pendingFees(), 0);
        assertEq(position.getUpdatedPendingFees(), 0);

        // deposit
        uint256 _depositAmount = 50e18;
        uint256 _depositFee2 = _depositAmount / 100; // 1% out fee
        _asset.transfer((address(position)), _depositAmount);
        position.deposit(abi.encode(_depositAmount));
        assertEq(position.pendingFees(), _depositFee2, "should store fee from deposit");

        // accrues yield
        uint256 _profit2 = _accrueYield({apy_: 0.2e18});
        uint256 _performanceFee2 = _profit2 / 10; // 10% performance fee
        assertEq(
            position.getUpdatedPendingFees() - position.pendingFees(),
            _performanceFee2,
            "should calculate both stored and performance fees"
        );

        // withdraw
        uint256 _withdrawAmount = position.getUpdatedPendingFees() * 5;
        uint256 _withdrawFee = _withdrawAmount / 100; // 1% out fee
        position.withdraw(abi.encode(_withdrawAmount));
        assertEq(
            position.pendingFees(),
            _depositFee2 + _performanceFee2 + _withdrawFee,
            "should have updated fee stored"
        );
        assertEq(position.getUpdatedPendingFees() - position.pendingFees(), 0, "did not accrue yield");

        // accrues yield
        uint256 _profit3 = _accrueYield({apy_: 0.5e18});
        assertEq(
            position.getUpdatedPendingFees() - position.pendingFees(),
            _profit3 / 10, // 10% performance fee
            "only performance fee accrued"
        );

        // transfer out
        uint256 _transferOutAmount = _withdrawAmount / 20; // keep enough balance to pay all pending fees and save new snapshot
        position.transferOut(_asset, _transferOutAmount);
        assertEq(position.pendingFees(), 0, "should store performance fee");
        assertEq(position.getUpdatedPendingFees(), 0, "no performance fee accrued");

        vm.stopPrank();
    }

    function _accrueYield(uint256 apy_) internal returns (uint256 _profit) {
        _profit = (position.totalAllocated() * apy_) / 1e18;
        vm.warp(block.timestamp + 365.25 days);
        deal(address(Addresses.vaUSDC), address(protocol), Addresses.vaUSDC.balanceOf(address(protocol)) + _profit);
    }
}
