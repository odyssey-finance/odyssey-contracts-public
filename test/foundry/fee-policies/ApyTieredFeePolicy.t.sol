// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ProtocolMockStrategy} from "src/mock/ProtocolMockStrategy.sol";
import {ProtocolMock} from "src/mock/ProtocolMock.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {ApyTieredFeePolicy} from "src/fees/ApyTieredFeePolicy.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {Constants} from "../helpers/Constants.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {SwapAggregator, SwapParams} from "src/components/SwapAggregator.sol";
import {ud} from "@prb/math/UD60x18.sol";

contract ApyTieredFeePolicy_Test is Test {
    IERC20 constant aDAI = IERC20(0x028171bCA77440897B824Ca71D1c56caC55b68A3);

    address feeCollector = address(9876543210);
    address keeper = address(123456789);
    address alice = address(0xA);

    ProtocolMock protocol;

    PositionRegistry positionRegistry;
    ApyTieredFeePolicy apyTieredFeePolicy;
    ProtocolMockStrategy strategy;
    ProtocolMockStrategy position;
    SwapAggregator swapAggregator;

    uint256 strategyId;

    uint256 constant DEPOSIT_AMOUNT = 100e18;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        protocol = new ProtocolMock();
        swapAggregator = new SwapAggregator(
            address(Addresses.SWAPPER),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0),
            address(0)
        );

        PositionRegistry positionRegistryImpl = new PositionRegistry();
        ERC1967Proxy positionRegistryProxy = new ERC1967Proxy{salt: bytes32(0)}(
            address(positionRegistryImpl),
            abi.encodeWithSelector(PositionRegistry.initialize.selector, address(this), feeCollector)
        );
        positionRegistry = PositionRegistry(address(positionRegistryProxy));
        positionRegistry.updateFeeCollector(feeCollector);
        positionRegistry.updateSwapAggregator(swapAggregator);
        positionRegistry.addKeeper(keeper);

        apyTieredFeePolicy = new ApyTieredFeePolicy();
        vm.store(address(apyTieredFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));

        ApyTieredFeePolicy.FeeTier[] memory tiers = new ApyTieredFeePolicy.FeeTier[](2);
        tiers[0] = ApyTieredFeePolicy.FeeTier({apy: 0.2e18, fee: 0.1e18});
        tiers[1] = ApyTieredFeePolicy.FeeTier({apy: 0.5e18, fee: 0.2e18});

        apyTieredFeePolicy.initialize({tiers_: tiers, depositFee_: 0, withdrawFee_: 0});

        strategy = new ProtocolMockStrategy();

        strategyId = positionRegistry.addStrategy(address(strategy), address(apyTieredFeePolicy));

        position = ProtocolMockStrategy(positionRegistry.deployPosition(alice, strategyId, 0));

        deal(address(Addresses.vaUSDC), alice, 1_000_000 * 10 ** 18);
    }

    function testSimple() public {
        // given
        bytes memory _positionParams = abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol));
        bytes memory _pushParams = abi.encode(aDAI, DEPOSIT_AMOUNT, 2e18);
        vm.startPrank(alice);
        Addresses.vaUSDC.transfer((address(position)), DEPOSIT_AMOUNT);
        position.open(_positionParams, _pushParams);

        // when
        // ~40% APY
        vm.warp(block.timestamp + 180 days);
        deal(address(Addresses.vaUSDC), address(protocol), DEPOSIT_AMOUNT + 20e18);

        position.pull(bytes(""));
        position.collectPendingFees();
        position.transferOut(Addresses.vaUSDC, type(uint256).max);
        vm.stopPrank();

        // then
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 2e18, 1e18);
        assertEq(Addresses.vaUSDC.balanceOf(address(position)), 0);
    }

    function testComplex() public {
        vm.startPrank(alice);

        // push
        bytes memory _positionParams = abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol));
        bytes memory _pushParams = abi.encode(aDAI, 100e18, 2e18);
        Addresses.vaUSDC.transfer((address(position)), 100e18);
        position.open(_positionParams, _pushParams);

        // +20% APY
        vm.warp(block.timestamp + 365 days);
        deal(
            address(Addresses.vaUSDC),
            address(protocol),
            (Addresses.vaUSDC.balanceOf(address(protocol)) * 1.2e18) / 1e18
        );
        assertApproxEqAbs(position.totalAllocated(), 120e18, 0.1e18);
        uint256 price1 = position.pricePerShare();
        assertEq(price1, 1.2e18);

        // deposit
        Addresses.vaUSDC.transfer((address(position)), 50e18);
        position.deposit(abi.encode(50e18));
        position.collectPendingFees();
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 2e18, 0.1e18);
        assertApproxEqAbs(position.totalAllocated(), 168e18, 0.1e18);
        uint256 price2 = position.pricePerShare();
        assertApproxEqRel(price2, 1.18e18, 0.01e18);

        // +30% APY
        vm.warp(block.timestamp + 365 days);
        deal(
            address(Addresses.vaUSDC),
            address(protocol),
            (Addresses.vaUSDC.balanceOf(address(protocol)) * 1.3e18) / 1e18
        );
        assertApproxEqAbs(position.totalAllocated(), 218.4e18, 0.1e18);
        uint256 price3 = position.pricePerShare();
        assertApproxEqRel(price3, (price2 * 1.3e18) / 1e18, 0.01e18);

        // withdraw
        position.withdraw(abi.encode(20e18));
        position.collectPendingFees();
        position.transferOut(Addresses.vaUSDC, type(uint256).max);
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 7e18, 0.1e18); // + ~5e18
        assertApproxEqAbs(position.totalAllocated(), 198.4e18, 0.1e18);
        uint256 price4 = position.pricePerShare();
        assertApproxEqRel(price4, price3, 0.01e18);

        // +40% APY
        vm.warp(block.timestamp + 365 days);
        deal(
            address(Addresses.vaUSDC),
            address(protocol),
            (Addresses.vaUSDC.balanceOf(address(protocol)) * 1.4e18) / 1e18
        );
        assertApproxEqAbs(position.totalAllocated(), 277.8e18, 0.1e18);
        uint256 price5 = position.pricePerShare();
        assertApproxEqRel(price5, (price4 * 1.4e18) / 1e18, 0.01e18);

        // deposit
        Addresses.vaUSDC.transfer((address(position)), 100e18);
        position.deposit(abi.encode(100e18));
        position.collectPendingFees();
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 14.9e18, 0.1e18); // + ~7.9e18
        assertApproxEqAbs(position.totalAllocated(), 369.9e18, 0.1e18);
        uint256 price6 = position.pricePerShare();
        assertApproxEqRel(price6, 2.11e18, 0.01e18);

        // -90% APY
        vm.warp(block.timestamp + 365 days);
        deal(
            address(Addresses.vaUSDC),
            address(protocol),
            (Addresses.vaUSDC.balanceOf(address(protocol)) * 0.1e18) / 1e18
        );
        assertApproxEqAbs(position.totalAllocated(), 36.9e18, 0.1e18);
        uint256 price7 = position.pricePerShare();
        assertApproxEqRel(price7, (price6 * 0.1e18) / 1e18, 0.01e18);

        // 1 * 120% * 130% * 140% * 10% ~= 0.2184 => -79.16% APR in 4 years period
        // APY = ((1 + -0.7916) ** (1/4)) - 1 ~= -32.43% APY
        assertApproxEqAbs(price7, 0.2184e18, 0.05e18);

        // pull 50%
        position.withdraw(abi.encode(position.totalAllocated() / 2));
        position.transferOut(Addresses.vaUSDC, Addresses.vaUSDC.balanceOf(address(position)));
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 14.9e18, 0.1e18); // + ~7.9e18
        assertApproxEqAbs(position.totalAllocated(), 18.5e18, 0.1e18);

        // +40% APY
        vm.warp(block.timestamp + 365 days);
        deal(
            address(Addresses.vaUSDC),
            address(protocol),
            (Addresses.vaUSDC.balanceOf(address(protocol)) * 1.4e18) / 1e18
        );
        assertApproxEqAbs(position.totalAllocated(), 25.9e18, 0.1e18);
        uint256 price8 = position.pricePerShare();
        assertApproxEqRel(price8, (price7 * 1.4e18) / 1e18, 0.01e18);

        // close
        position.close(bytes(""));
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 15.64e18, 0.1e18); // + ~0.74e18
        assertEq(position.totalAllocated(), 0);

        vm.stopPrank();
    }

    function testInFeeGtAmountIn() public {
        // open
        uint256 _openAmount = 100e18;
        vm.startPrank(alice);
        Addresses.vaUSDC.transfer((address(position)), _openAmount);
        position.open({
            positionParams_: abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol)),
            pushParams_: abi.encode(aDAI, _openAmount, 2e18)
        });
        vm.stopPrank();

        // +100% APY
        vm.warp(block.timestamp + 365 days);
        deal(address(Addresses.vaUSDC), address(protocol), _openAmount * 2);
        assertEq(position.totalAllocated(), 200e18);

        // deposit
        uint256 _depositAmount = 1e18;
        vm.prank(address(position));
        uint256 _expectedFee = apyTieredFeePolicy.quoteAllocatedInFee(_depositAmount);
        assertGt(_expectedFee, _depositAmount);

        vm.startPrank(alice);
        Addresses.vaUSDC.transfer((address(position)), _depositAmount);
        position.deposit(abi.encode(_depositAmount));
        vm.stopPrank();
    }

    function testCollectFee() public {
        // given
        bytes memory _positionParams = abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol));
        bytes memory _pushParams = abi.encode(aDAI, DEPOSIT_AMOUNT, 2e18);
        vm.startPrank(alice);
        Addresses.vaUSDC.transfer((address(position)), DEPOSIT_AMOUNT);
        position.open(_positionParams, _pushParams);
        vm.stopPrank();

        // ~40% APY
        vm.warp(block.timestamp + 180 days);
        deal(address(Addresses.vaUSDC), address(protocol), DEPOSIT_AMOUNT + 20e18);

        // when
        position.updateSnapshot();
        vm.prank(keeper);
        position.collectPendingFees();

        // then
        (, uint256 _timestamp) = position.latest();
        assertEq(_timestamp, block.timestamp);
        assertEq(Addresses.vaUSDC.balanceOf(feeCollector), 2e18);
        assertEq(position.getUpdatedPendingFees(), 0);
    }

    function testCollectFeeFromReward() public {
        uint256 _rewardInUSDC = 30e6;
        deal(address(protocol.USDC()), address(protocol), _rewardInUSDC);

        vm.startPrank(alice);

        // given
        bytes memory _positionParams = abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol));
        bytes memory _pushParams = abi.encode(aDAI, DEPOSIT_AMOUNT, 2e18);
        Addresses.vaUSDC.transfer((address(position)), DEPOSIT_AMOUNT);
        position.open(_positionParams, _pushParams);
        vm.warp(block.timestamp + 365 days);
        uint256 _tvlBefore = position.totalAllocated();
        assertEq(_tvlBefore, DEPOSIT_AMOUNT);
        assertEq(position.pricePerShare(), 1e18);
        assertEq(Addresses.vaUSDC.balanceOf(feeCollector), 0);

        // when
        uint256 _expectedProfit = (_rewardInUSDC * 1e18) / Addresses.vaUSDC.pricePerShare();
        uint256 _expectedFee = _expectedProfit / 10;
        uint256 _totalSharesBefore = position.totalShares();

        (IERC20[] memory _tokens, uint256[] memory _claimable) = protocol.claimable();

        SwapParams[] memory _swapParams = new SwapParams[](_tokens.length);

        for (uint256 i; i < _tokens.length; ++i) {
            _swapParams[i] = SwapParams({
                executorIndex: 0,
                tokenIn: _tokens[i],
                tokenOut: position.asset(),
                amountIn: _claimable[i],
                amountOutMin: 0,
                receiver: address(position),
                refundAddress: address(position),
                callData: abi.encodeCall(
                    ISwapper.swapExactInput,
                    (address(_tokens[i]), address(position.asset()), _claimable[i], 0, address(position))
                )
            });
        }

        position.claim("");
        assertEq(position.totalShares(), _totalSharesBefore);
        position.swapAndAllocate(_swapParams);
        position.collectPendingFees();

        // then
        uint256 _tvlAfter = position.totalAllocated();
        uint256 _pricePerShareAfter = position.pricePerShare();
        assertApproxEqAbs(_tvlAfter, _tvlBefore + _expectedProfit - _expectedFee, 0.1e18);
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), _expectedFee, 0.1e18);
        assertApproxEqAbs(_pricePerShareAfter, (_tvlAfter * 1e18) / _tvlBefore, 0.01e18);
        assertEq(position.getUpdatedPendingFees(), 0);

        vm.stopPrank();
    }

    function testCombinedFees() public {
        apyTieredFeePolicy = new ApyTieredFeePolicy();
        vm.store(address(apyTieredFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));

        ApyTieredFeePolicy.FeeTier[] memory tiers = new ApyTieredFeePolicy.FeeTier[](1);
        tiers[0] = ApyTieredFeePolicy.FeeTier({apy: 0, fee: 0.1e18});

        apyTieredFeePolicy.initialize({tiers_: tiers, depositFee_: 0.01e18, withdrawFee_: 0.01e18});

        positionRegistry.updateFeePolicy(strategyId, address(apyTieredFeePolicy));

        position = ProtocolMockStrategy(positionRegistry.deployPosition(alice, strategyId, 1));

        // given
        vm.startPrank(alice);
        Addresses.vaUSDC.transfer((address(position)), DEPOSIT_AMOUNT);
        bytes memory _positionParams = abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol));
        bytes memory _pushParams = abi.encode(aDAI, DEPOSIT_AMOUNT, 2e18);
        position.open(_positionParams, _pushParams);
        assertEq(position.pendingFees(), 1e18);

        // when
        // ~40% APY
        vm.warp(block.timestamp + 180 days);
        deal(address(Addresses.vaUSDC), address(protocol), DEPOSIT_AMOUNT + 20e18);

        position.pull("");
        assertEq(position.pendingFees(), 4.2e18);

        position.collectPendingFees();

        position.transferOut(Addresses.vaUSDC, type(uint256).max);
        vm.stopPrank();

        // then
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), 4.2e18, 0);
        assertEq(Addresses.vaUSDC.balanceOf(address(position)), 0);
    }

    /// @dev Issue #780: a donation shortly after the snapshot must not freeze the position
    function testDonationAfterSnapshotDoesNotFreezePosition() public {
        // given
        vm.startPrank(alice);
        Addresses.vaUSDC.transfer((address(position)), DEPOSIT_AMOUNT);
        position.open({
            positionParams_: abi.encode(abi.encode(Addresses.vaUSDC), abi.encode(protocol)),
            pushParams_: abi.encode(aDAI, DEPOSIT_AMOUNT, 2e18)
        });
        vm.stopPrank();

        // when
        // 2% donation, 1 hour after the snapshot (exponent ~250 > exp2 max input)
        vm.warp(block.timestamp + 1 hours);
        uint256 _donation = (Addresses.vaUSDC.balanceOf(address(protocol)) * 0.02e18) / 1e18;
        deal(address(Addresses.vaUSDC), address(protocol), Addresses.vaUSDC.balanceOf(address(protocol)) + _donation);

        // then
        // top tier fee (20%) applies on the profit, no revert
        vm.prank(address(position));
        assertEq(apyTieredFeePolicy.quoteTimeBasedFee(), (_donation * 0.2e18) / 1e18);
        assertEq(position.getUpdatedPendingFees(), (_donation * 0.2e18) / 1e18);

        uint256 _expectedFee = (_donation * 0.2e18) / 1e18;
        uint256 _snapshot = vm.snapshotState();

        // pull + transferOut
        vm.startPrank(alice);
        position.pull(bytes(""));
        position.collectPendingFees();
        position.transferOut(Addresses.vaUSDC, type(uint256).max);
        vm.stopPrank();
        assertEq(position.totalAllocated(), 0);
        assertEq(Addresses.vaUSDC.balanceOf(address(position)), 0);
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), _expectedFee, 1e15);

        vm.revertToState(_snapshot);

        // partial withdraw + close + transferOut
        vm.startPrank(alice);
        position.withdraw(abi.encode(DEPOSIT_AMOUNT / 2));
        position.transferOut(Addresses.vaUSDC, Addresses.vaUSDC.balanceOf(address(position)) - position.pendingFees());
        position.close(bytes(""));
        position.collectPendingFees();
        position.transferOut(Addresses.vaUSDC, type(uint256).max);
        vm.stopPrank();
        assertEq(position.totalAllocated(), 0);
        assertEq(Addresses.vaUSDC.balanceOf(address(position)), 0);
        assertApproxEqAbs(Addresses.vaUSDC.balanceOf(feeCollector), _expectedFee, 1e15);
    }
}

contract ApyTieredFeePolicy_GetApy_Test is Test {
    ApyTieredFeePolicy policy;

    function setUp() public {
        policy = new ApyTieredFeePolicy();
    }

    function testGetApyRegularValues() public view {
        assertEq(policy._getApy(100e18, 10e18, 0, 365 days), 0.1e18);
        assertEq(policy._getApy(100e18, 0, 0, 1), 0);
        assertEq(policy._getApy(100e18, 1e18, 10, 10), 0);
        // (1.1 ^ 2) - 1 = 21%
        assertApproxEqAbs(policy._getApy(100e18, 10e18, 0, 365 days / 2), 0.21e18, 1e9);
    }

    function testGetApyHugeRorShortPeriodSaturates() public view {
        // 2% after 1 hour: exponent ~250
        assertEq(policy._getApy(100e18, 2e18, 0, 1 hours), type(uint256).max);
        // 1% after 10 minutes: exponent ~754
        assertEq(policy._getApy(100e18, 1e18, 0, 10 minutes), type(uint256).max);
        // 0.006% after 1 block (12s): exponent ~227
        assertEq(policy._getApy(100e18, 0.006e18, 0, 12), type(uint256).max);
        // 1000x after 1 second
        assertEq(policy._getApy(1, 1000, 0, 1), type(uint256).max);
    }

    function testGetApySaturatesOnlyWhenPowWouldRevert() public view {
        // RoR = 100% => log2(2) = 1, so the exponent is `365 days / period`
        // exponent ~191 (accepted by `exp2`)
        uint256 _period = uint256(365 days) / 191 + 1;
        uint256 _apy = policy._getApy(100e18, 100e18, 0, _period);
        assertLt(_apy, type(uint256).max);
        assertGt(_apy, 2 ** 190 * 1e18);

        // exponent ~192 (rejected by `exp2`)
        _period = uint256(365 days) / 192;
        assertEq(policy._getApy(100e18, 100e18, 0, _period), type(uint256).max);
    }

    function testFuzzGetApyNeverReverts(uint256 principal_, uint256 profit_, uint256 period_) public view {
        principal_ = bound(principal_, 1, 1e36);
        profit_ = bound(profit_, 0, 1e36);
        period_ = bound(period_, 1, 100 * 365 days);

        uint256 _apy = policy._getApy(principal_, profit_, 0, period_);

        if (_apy != type(uint256).max) {
            // when not saturated, result is the same as the original formula
            uint256 _expected = (ud(1e18).add(ud((profit_ * 1e18) / principal_)))
                .pow(ud(365 days * 1e18).div(ud(period_ * 1e18)))
                .sub(ud(1e18))
                .intoUint256();
            assertEq(_apy, _expected);
        }
    }
}
