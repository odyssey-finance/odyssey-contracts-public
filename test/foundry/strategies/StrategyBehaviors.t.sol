// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {Test, console2} from "forge-std/Test.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {ProtocolMockStrategy} from "src/mock/ProtocolMockStrategy.sol";
import {ProtocolMock} from "src/mock/ProtocolMock.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {FeePolicyMock} from "src/mock/FeePolicyMock.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {MasterOracleMock} from "src/mock/MasterOracleMock.sol";
import {ITransparentUpgradeableProxy} from "@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol";
import {Strategy} from "src/strategies/Strategy.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {SwapParams, SwapAggregator} from "src/components/SwapAggregator.sol";

contract StrategyBehaviors_Test is Test {
    IERC20 constant aDAI = IERC20(0x028171bCA77440897B824Ca71D1c56caC55b68A3);

    PositionRegistry positionRegistry;
    FeePolicyMock feePolicy;

    MasterOracleMock oracle;
    ProtocolMock protocol;
    ProtocolMockStrategy strategy;
    uint256 strategyId;
    ProtocolMockStrategy position;

    address feeCollector = address(9876543210);
    address alice = address(0xA);
    address bob = address(0xB);
    SwapAggregator swapAggregator;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        oracle = new MasterOracleMock();
        protocol = new ProtocolMock();
        feePolicy = new FeePolicyMock();
        swapAggregator = new SwapAggregator(address(Addresses.SWAPPER), address(0), address(0), address(0), address(0));
        strategy = new ProtocolMockStrategy();

        // Contracts
        PositionRegistry positionRegistryImpl = new PositionRegistry();
        ERC1967Proxy positionRegistryProxy = new ERC1967Proxy{salt: bytes32(0)}(
            address(positionRegistryImpl),
            abi.encodeWithSelector(PositionRegistry.initialize.selector, address(this), feeCollector)
        );
        positionRegistry = PositionRegistry(address(positionRegistryProxy));
        positionRegistry.updateFeeCollector(feeCollector);
        positionRegistry.updateSwapAggregator(swapAggregator);

        strategyId = positionRegistry.addStrategy(address(strategy), address(feePolicy));

        position = ProtocolMockStrategy(positionRegistry.deployPosition(alice, strategyId, 0));

        // Account setup
        deal(address(Addresses.vaUSDC), alice, 1_000_000 * 10 ** 18);
        deal(address(Addresses.vaETH), alice, 1_000_000 * 10 ** 18);
    }

    function testReuse() private {
        vm.startPrank(alice);

        // given
        Addresses.vaUSDC.transfer((address(position)), 100e18);
        position.open({
            positionParams_: abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol)),
            pushParams_: abi.encode(aDAI, 100e18, 2e18)
        });

        (IERC20[] memory _tokens, uint256[] memory _claimable) = protocol.claimable();

        SwapParams[] memory _swapParams = new SwapParams[](_tokens.length);

        for (uint256 i; i < _tokens.length; ++i) {
            _swapParams[i] = SwapParams({
                executorIndex: 0,
                tokenIn: _tokens[i],
                tokenOut: position.asset(),
                amountIn: _claimable[i],
                receiver: address(position),
                callData: abi.encodeCall(
                    ISwapper.swapExactInput,
                    (address(_tokens[i]), address(position.asset()), _claimable[i], 0, address(position))
                )
            });
        }

        position.close(abi.encode(_swapParams, ""), bytes(""));
        assertEq(address(position.asset()), address(0));

        // when
        Addresses.vaETH.transfer(address(position), 1e18);
        position.open({
            positionParams_: abi.encode(abi.encode(Addresses.vaETH), abi.encode(protocol)),
            pushParams_: abi.encode(aDAI, 1e18, 2e18)
        });

        // then
        assertEq(address(position.asset()), address(Addresses.vaETH));
        assertApproxEqAbs(position.totalAllocated(), 1e18, 0.1e18);

        vm.stopPrank();
    }

    function testSameTransferUsage() external {
        vm.startPrank(alice);

        // given
        Addresses.vaUSDC.transfer((address(position)), 200e18);

        // when
        position.open({
            positionParams_: abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol)),
            pushParams_: abi.encode(aDAI, 100e18, 2e18)
        });
        position.deposit(abi.encode(50e18));

        // then
        assertApproxEqAbs(position.totalAllocated(), 150e18, 1e18);
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(address(position)), 50e18, 1e18);
        vm.stopPrank();
    }

    function testFeeCollection() external {
        vm.startPrank(alice);

        // given - user withdraw all (expect pending fee amount)
        feePolicy.updateAllocatedInFeeBps(1_00);
        Addresses.vaUSDC.transfer((address(position)), 100e18);
        position.open({
            positionParams_: abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol)),
            pushParams_: abi.encode(aDAI, 100e18, 2e18)
        });
        position.withdraw(abi.encode(99.5e18));
        position.transferOut(Addresses.vaUSDC, 99e18);
        assertEq(position.pendingFees(), 0.5e18);
        assertEq(position.totalAllocated(), 0.5e18);

        // when - profit
        deal(address(Addresses.vaUSDC), address(protocol), 1e18); // +0.5e18 profit
        assertEq(position.totalAllocated() + Addresses.vaUSDC.balanceOf(address(position)), 1e18);
        feePolicy.updateTimeBasedFeeAmount(0.1e18);
        assertEq(position.getUpdatedPendingFees(), 0.6e18);

        // then - should collect all available assets
        vm.warp(block.timestamp + 1 weeks);
        position.updateSnapshot();
        feePolicy.updateTimeBasedFeeAmount(0);
        assertEq(position.pendingFees(), 0.6e18);
        assertEq(position.getUpdatedPendingFees() - position.pendingFees(), 0);
        position.collectPendingFees("");
        assertEq(position.totalAllocated(), 0.4e18);
        assertEq(position.getUpdatedPendingFees(), 0);

        vm.stopPrank();
    }

    function testCollectFeeWhenTransferOut() external {
        vm.startPrank(alice);

        // given - user withdraw all (expect pending fee amount)
        feePolicy.updateAllocatedInFeeBps(1_00);
        Addresses.vaUSDC.transfer((address(position)), 100e18);
        position.open({
            positionParams_: abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol)),
            pushParams_: abi.encode(aDAI, 100e18, 2e18)
        });
        position.withdraw(abi.encode(99.5e18));

        assertEq(position.pendingFees(), 1e18);
        uint256 assetBalanceBefore = Addresses.vaUSDC.balanceOf(alice);
        position.transferOut(Addresses.vaUSDC, 90e18);
        assertEq(Addresses.vaUSDC.balanceOf(alice), assetBalanceBefore + 90e18);
        assertEq(position.pendingFees(), 0);

        vm.stopPrank();
    }

    function testCollectPartFeeWhenTransferOut() external {
        vm.startPrank(alice);

        // given - user withdraw all (expect pending fee amount)
        feePolicy.updateAllocatedInFeeBps(1_00);
        Addresses.vaUSDC.transfer((address(position)), 100e18);
        position.open({
            positionParams_: abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol)),
            pushParams_: abi.encode(aDAI, 100e18, 2e18)
        });
        position.withdraw(abi.encode(99.5e18));
        assertEq(position.pendingFees(), 1e18);
        uint256 assetBalanceBefore = Addresses.vaUSDC.balanceOf(alice);
        position.transferOut(Addresses.vaUSDC, 99e18);
        assertEq(Addresses.vaUSDC.balanceOf(alice), assetBalanceBefore + 99e18);
        assertEq(position.pendingFees(), 0.5e18);
        vm.stopPrank();
    }

    function testCollectPartFeeWhenTransferOutMax() external {
        vm.startPrank(alice);

        // given - user withdraw all (expect pending fee amount)
        feePolicy.updateAllocatedInFeeBps(1_00);
        Addresses.vaUSDC.transfer((address(position)), 100e18);
        position.open({
            positionParams_: abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol)),
            pushParams_: abi.encode(aDAI, 100e18, 2e18)
        });
        position.withdraw(abi.encode(99.5e18));
        assertEq(position.pendingFees(), 1e18);
        uint256 assetBalanceBefore = Addresses.vaUSDC.balanceOf(alice);
        position.transferOut(Addresses.vaUSDC, type(uint256).max);
        assertEq(Addresses.vaUSDC.balanceOf(alice), assetBalanceBefore + 99e18);
        assertEq(position.pendingFees(), 0.5e18);
        vm.stopPrank();
    }

    function testOwnership() external {
        // given
        assertEq(position.owner(), alice);
        assertEq(positionRegistry.positionsOf(alice).length, 1);
        assertEq(positionRegistry.positionsOf(alice)[0], address(position));
        assertEq(positionRegistry.getPositions().length, 1);
        assertEq(positionRegistry.getPositions()[0], address(position));

        // when
        vm.prank(alice);
        position.transferOwnership(bob);
        vm.prank(bob);
        position.acceptOwnership();

        // then
        assertEq(position.owner(), bob);
        assertEq(positionRegistry.positionsOf(alice).length, 0);
        assertEq(positionRegistry.positionsOf(bob).length, 1);
        assertEq(positionRegistry.positionsOf(bob)[0], address(position));
        assertEq(positionRegistry.getPositions().length, 1);
        assertEq(positionRegistry.getPositions()[0], address(position));
    }

    function testUpgrade() external {
        // given
        deal(address(Addresses.vaUSDC), address(position), 100e18);
        vm.prank(alice);
        position.open({
            positionParams_: abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol)),
            pushParams_: abi.encode(aDAI, 100e18, 2e18)
        });
        assertEq(position.positionId(), 1);

        // when
        ProtocolMockStrategy impl = new ProtocolMockStrategy();
        positionRegistry.updateImplementation(strategyId, address(impl));

        vm.expectRevert(abi.encodeWithSelector(Ownable.OwnableUnauthorizedAccount.selector, address(this)));
        position.upgrade();

        vm.expectRevert(abi.encodeWithSelector(Strategy.SenderIsNotSelf.selector));
        ITransparentUpgradeableProxy(address(position)).upgradeToAndCall(address(impl), "");

        vm.prank(alice);
        position.upgrade();

        vm.prank(alice);
        position.upgrade(); // is updated already

        // then
        assertEq(position.positionId(), 1);
    }
}
