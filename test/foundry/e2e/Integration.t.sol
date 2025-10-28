// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {ApyTieredFeePolicy} from "src/fees/ApyTieredFeePolicy.sol";
import {SynthStrategy} from "src/strategies/SynthStrategy.sol";
import {CompoundV2VesperStrategy} from "src/strategies/CompoundV2VesperStrategy.sol";
import {ICToken} from "src/interfaces/external/ICompoundV2.sol";
import {IDepositToken, IDebtToken} from "src/interfaces/external/ISynth.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {CompoundV2} from "src/components/CompoundV2.sol";
import {Synth} from "src/components/Synth.sol";
import {Vesper} from "src/components/Vesper.sol";
import {MainnetAddresses as Addresses} from "../helpers/MainnetAddresses.sol";
import {Constants} from "../helpers/Constants.sol";
import {SwapAggregator} from "src/components/SwapAggregator.sol";

interface IDefaultOracle {
    function updateDefaultStalePeriod(uint256 stalePeriod_) external;

    function updateCustomStalePeriod(address token_, uint256 stalePeriod_) external;
}

contract Integration_Test is Test {
    IERC20 constant aDAI = IERC20(0x028171bCA77440897B824Ca71D1c56caC55b68A3);
    IMasterOracle constant MASTER_ORACLE = IMasterOracle(0x80704Acdf97723963263c78F861F091ad04F46E2);
    ICToken constant cUSDC = ICToken(0x39AA39c021dfbaE8faC545936693aC917d5E7563);
    ICToken constant cWBTC = ICToken(0xccF4429DB6322D5C611ee964527D42E5d685DD6a);
    ICToken constant cETH = ICToken(0x4Ddc2D193948926D02f9B1fE9e1daa0718270ED5);
    IDefaultOracle constant DEFAULT_ORACLE = IDefaultOracle(0x0C102819074dA01f30360676F36b86c8be68A3E7);
    address constant ORACLE_GOVERNOR = 0x9520b477Aa81180E6DdC006Fc09Fb6d3eb4e807A;

    address feeCollector = address(9876543210);
    address alice = address(0xA);

    PositionRegistry positionRegistry;
    ApyTieredFeePolicy apyTieredFeePolicy;
    SynthStrategy synth;
    CompoundV2VesperStrategy compoundV2Vesper;

    function setUp() public {
        vm.createSelectFork(vm.envString("FORK_NODE_URL"), vm.envUint("FORK_BLOCK_NUMBER"));

        SwapAggregator swapAggregator = new SwapAggregator(
            address(Addresses.SWAPPER),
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

        apyTieredFeePolicy = new ApyTieredFeePolicy();
        vm.store(address(apyTieredFeePolicy), Constants.INITIALIZABLE_STORAGE, bytes32(uint256(0)));

        ApyTieredFeePolicy.FeeTier[] memory tiers = new ApyTieredFeePolicy.FeeTier[](2);
        tiers[0] = ApyTieredFeePolicy.FeeTier({apy: 0.2e18, fee: 0.1e18});
        tiers[1] = ApyTieredFeePolicy.FeeTier({apy: 0.5e18, fee: 0.2e18});

        apyTieredFeePolicy.initialize({tiers_: tiers, depositFee_: 0, withdrawFee_: 0});

        uint256 synthId = positionRegistry.addStrategy(
            address(new SynthStrategy(swapAggregator, new Synth(Addresses.SYNTH_POOL))),
            address(apyTieredFeePolicy)
        );
        uint256 compoundV2VesperId = positionRegistry.addStrategy(
            address(
                new CompoundV2VesperStrategy(
                    swapAggregator,
                    new CompoundV2(Addresses.WETH),
                    new Vesper(),
                    MASTER_ORACLE
                )
            ),
            address(apyTieredFeePolicy)
        );

        synth = SynthStrategy(positionRegistry.deployPosition(alice, synthId, 0));
        compoundV2Vesper = CompoundV2VesperStrategy(
            payable(positionRegistry.deployPosition(alice, compoundV2VesperId, 0))
        );

        deal(address(Addresses.vaUSDC), alice, 1_000_000e18);
        deal(address(Addresses.WBTC), alice, 1_000e8);
        deal(address(Addresses.USDC), alice, 1_000_000e6);
        deal(address(Addresses.WETH), alice, 100_000e18);

        vm.startPrank(ORACLE_GOVERNOR);
        DEFAULT_ORACLE.updateDefaultStalePeriod(type(uint256).max);
        DEFAULT_ORACLE.updateCustomStalePeriod(address(Addresses.USDC), type(uint256).max);
        vm.stopPrank();
    }

    function testSynth() public {
        vm.startPrank(alice);

        // open
        uint256 _depositAmount = 100e18;
        Addresses.vaUSDC.transfer((address(synth)), _depositAmount);
        synth.open({
            positionParams_: abi.encode(abi.encode(address(Addresses.vaUSDC)), abi.encode(Addresses.msUSD)),
            pushParams_: abi.encode(_depositAmount, 2e18, 0)
        });

        // profit
        vm.warp(block.timestamp + 180 days);
        IDepositToken _depositToken = Addresses.SYNTH_POOL.depositTokenOf(Addresses.vaUSDC);
        deal(address(_depositToken), address(synth), _depositToken.balanceOf(address(synth)) * 2);
        synth.updateSnapshot();
        synth.collectPendingFees("");

        // push
        Addresses.vaUSDC.transfer((address(synth)), _depositAmount);
        synth.push({params_: abi.encode(_depositAmount, 2e18, 0)});
        synth.collectPendingFees("");

        // close
        IDebtToken _debtToken = Addresses.SYNTH_POOL.debtTokenOf(Addresses.msUSD);
        (uint256 _repayAmount, ) = _debtToken.quoteRepayIn(_debtToken.balanceOf(address(synth)));
        uint256 _withdrawAmount = Addresses.SYNTH_POOL.masterOracle().quote(
            address(Addresses.msUSD),
            address(Addresses.vaUSDC),
            _repayAmount
        );
        synth.close({
            claimParams_: abi.encode(bytes(""), bytes("")),
            pullParams_: abi.encode(_withdrawAmount, type(uint256).max, 0)
        });
        synth.transferOut(Addresses.vaUSDC, type(uint256).max);

        // then
        assertGt(Addresses.vaUSDC.balanceOf(feeCollector), 0);
        assertEq(Addresses.vaUSDC.balanceOf(address(synth)), 0);

        vm.stopPrank();
    }

    function testCompoundV2Vesper() public {
        vm.startPrank(alice);

        // open
        uint256 _depositAmount = 10e8;
        uint256 _borrowAmount = 5_000e6;
        Addresses.WBTC.transfer((address(compoundV2Vesper)), _depositAmount);
        compoundV2Vesper.open({
            positionParams_: abi.encode(
                abi.encode(address(Addresses.WBTC)),
                abi.encode(cWBTC, cUSDC, Addresses.vaUSDC)
            ),
            pushParams_: abi.encode(_depositAmount, _borrowAmount)
        });

        // profit
        vm.warp(block.timestamp + 180 days);
        deal(address(cWBTC), address(compoundV2Vesper), cWBTC.balanceOf(address(compoundV2Vesper)) * 2);
        compoundV2Vesper.updateSnapshot();
        compoundV2Vesper.collectPendingFees("");

        // push
        Addresses.WBTC.transfer((address(compoundV2Vesper)), _depositAmount);
        compoundV2Vesper.push({params_: abi.encode(_depositAmount, _borrowAmount)});
        compoundV2Vesper.collectPendingFees("");

        // close
        uint256 _vPoolShares = type(uint256).max;
        uint256 _withdrawAmount = type(uint256).max;
        compoundV2Vesper.close({
            claimParams_: abi.encode(bytes(""), bytes("")),
            pullParams_: abi.encode(_vPoolShares, _withdrawAmount, 0)
        });
        compoundV2Vesper.transferOut(Addresses.WBTC, type(uint256).max);

        // then
        assertGt(Addresses.WBTC.balanceOf(feeCollector), 0);
        assertEq(Addresses.WBTC.balanceOf(address(compoundV2Vesper)), 0);

        vm.stopPrank();
    }
}
