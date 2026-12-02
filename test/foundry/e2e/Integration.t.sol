// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {ApyTieredFeePolicy} from "src/fees/ApyTieredFeePolicy.sol";
import {SynthStrategy} from "src/strategies/SynthStrategy.sol";
import {IDepositToken, IDebtToken} from "src/interfaces/external/ISynth.sol";
import {Synth} from "src/components/Synth.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {Constants} from "../helpers/Constants.sol";
import {SwapAggregator} from "src/components/SwapAggregator.sol";

interface IDefaultOracle {
    function updateDefaultStalePeriod(uint256 stalePeriod_) external;

    function updateCustomStalePeriod(address token_, uint256 stalePeriod_) external;
}

contract Integration_Test is Test {
    IERC20 constant aDAI = IERC20(0x028171bCA77440897B824Ca71D1c56caC55b68A3);
    IDefaultOracle constant DEFAULT_ORACLE = IDefaultOracle(0x0C102819074dA01f30360676F36b86c8be68A3E7);
    address constant ORACLE_GOVERNOR = 0x9520b477Aa81180E6DdC006Fc09Fb6d3eb4e807A;

    address feeCollector = address(9876543210);
    address alice = address(0xA);

    PositionRegistry positionRegistry;
    ApyTieredFeePolicy apyTieredFeePolicy;
    SynthStrategy synth;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        SwapAggregator swapAggregator = new SwapAggregator(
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

        apyTieredFeePolicy = new ApyTieredFeePolicy();
        vm.store(address(apyTieredFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));

        ApyTieredFeePolicy.FeeTier[] memory tiers = new ApyTieredFeePolicy.FeeTier[](2);
        tiers[0] = ApyTieredFeePolicy.FeeTier({apy: 0.2e18, fee: 0.1e18});
        tiers[1] = ApyTieredFeePolicy.FeeTier({apy: 0.5e18, fee: 0.2e18});

        apyTieredFeePolicy.initialize({tiers_: tiers, depositFee_: 0, withdrawFee_: 0});

        uint256 synthId = positionRegistry.addStrategy(
            address(new SynthStrategy(new Synth(Addresses.SYNTH_POOL))),
            address(apyTieredFeePolicy)
        );

        synth = SynthStrategy(positionRegistry.deployPosition(alice, synthId, 0));

        deal(address(Addresses.vaUSDC), alice, 1_000_000e18);

        vm.startPrank(ORACLE_GOVERNOR);
        DEFAULT_ORACLE.updateDefaultStalePeriod(type(uint256).max);
        DEFAULT_ORACLE.updateCustomStalePeriod(address(Addresses.USDC), type(uint256).max);
        vm.stopPrank();
    }

    function testSynth() public {
        vm.startPrank(alice);

        // open
        uint256 _depositAmount = 100e18;
        uint256 _borrowAmount = 50e18;
        Addresses.vaUSDC.transfer((address(synth)), _depositAmount);
        synth.open({
            positionParams_: abi.encode(abi.encode(address(Addresses.vaUSDC)), abi.encode(Addresses.msUSD)),
            pushParams_: abi.encode(_depositAmount, _borrowAmount)
        });

        // profit
        vm.warp(block.timestamp + 180 days);
        IDepositToken _depositToken = Addresses.SYNTH_POOL.depositTokenOf(Addresses.vaUSDC);
        deal(address(_depositToken), address(synth), _depositToken.balanceOf(address(synth)) * 2);
        synth.updateSnapshot();
        synth.collectPendingFees();

        // push
        Addresses.vaUSDC.transfer((address(synth)), _depositAmount);
        synth.push({params_: abi.encode(_depositAmount, _borrowAmount)});
        synth.collectPendingFees();

        // close
        IDebtToken _debtToken = Addresses.SYNTH_POOL.debtTokenOf(Addresses.msUSD);
        (uint256 _repayAmount, ) = _debtToken.quoteRepayIn(_debtToken.balanceOf(address(synth)));

        deal(address(Addresses.msUSD), address(synth), _repayAmount);
        synth.close({pullParams_: abi.encode(_repayAmount, type(uint256).max)});
        synth.transferOut(Addresses.vaUSDC, type(uint256).max);

        // then
        assertGt(Addresses.vaUSDC.balanceOf(feeCollector), 0);
        assertEq(Addresses.vaUSDC.balanceOf(address(synth)), 0);

        vm.stopPrank();
    }
}
