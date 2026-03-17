// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IWETH} from "src/interfaces/external/IWETH.sol";
import {IVPool} from "src/interfaces/external/IVPool.sol";
import {ISmartFarmingManager, IPool, ISyntheticToken} from "src/interfaces/external/ISynth.sol";
import {IPool as IAaveV3Pool, IPoolAddressesProvider, IPoolDataProvider, IIncentivesController} from "src/interfaces/external/IAaveV3.sol";
import {ICToken} from "src/interfaces/external/ICompoundV2.sol";
import {IComet, IRewards} from "src/interfaces/external/ICompoundV3.sol";
import {IEVault} from "src/interfaces/external/euler/evk/IEVault.sol";
import {ISwapper} from "src/interfaces/external/ISwapper.sol";
import {IMasterOracle} from "src/interfaces/external/IMasterOracle.sol";
import {IMorpho} from "src/interfaces/external/IMorpho.sol";
import {IAjnaPoolFactory} from "../interfaces/IAjnaPoolFactory.sol";

library MainnetAddresses {
    address internal constant NATIVE_TOKEN = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    address constant SWAP_AGGREGATOR = 0xC4662fC39688ec1646dEab76213ed41914C6Fac6;

    address constant FLASH_LOAN_ERC7579_EXECUTOR = 0x59a9f10497856765201E51d3f7E967Ab0769a6cd;

    // AAVE V3
    IPoolAddressesProvider constant AAVE_V3_POOL_ADDRESS_PROVIDER =
        IPoolAddressesProvider(0x2f39d218133AFaB8F2B819B1066c7E434Ad94E9e);
    IAaveV3Pool constant AAVE_V3_POOL = IAaveV3Pool(0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2);

    // ZeroLend
    address constant ZERO_LEND_POOL_ADDRESS_PROVIDER = 0xFD856E1a33225B86f70D686f9280435E3fF75FCF;
    IAaveV3Pool constant ZERO_LEND_POOL = IAaveV3Pool(0x3BC3D34C32cc98bf098D832364Df8A222bBaB4c0);
    IPoolDataProvider constant ZERO_LEND_POOL_DATA_PROVIDER =
        IPoolDataProvider(0x47223D4eA966a93b2cC96FFB4D42c22651FADFcf);
    IIncentivesController constant ZERO_LEND_INCENTIVES_CONTROLLER =
        IIncentivesController(0x854138f891FE0A86270f6F153A06fBfabF69E0Ad);

    // Compound V2
    ICToken constant cETH = ICToken(0x4Ddc2D193948926D02f9B1fE9e1daa0718270ED5);
    ICToken constant cUSDC = ICToken(0x39AA39c021dfbaE8faC545936693aC917d5E7563);
    IERC20 constant COMP = IERC20(0xc00e94Cb662C3520282E6f5717214004A7f26888);

    // Compound V3
    IComet constant COMET = IComet(0xc3d688B66703497DAA19211EEdff47f25384cdc3);
    IRewards constant REWARDS = IRewards(0x1B0e765F6224C21223AeA2af16c1C46E38885a40);

    // DyDx
    address constant DYDX_SOLO = 0x1E0447b19BB6EcFdAe1e4AE1694b0C3659614e4e;

    // Euler V2
    IEVault constant eUSDC_prime = IEVault(0x797DD80692c3b2dAdabCe8e30C07fDE5307D48a9);
    IEVault constant eWETH_prime = IEVault(0xD8b27CF359b7D15710a5BE299AF6e7Bf904984C2);
    IEVault constant ewstETH_prime = IEVault(0xbC4B4AC47582c3E38Ce5940B80Da65401F4628f1);

    address constant EUL = 0xd9Fcd98c322942075A5C3860693e9f4f03AAE07b;

    // AJNA
    address constant AJNA_POOL_WETH_USDC = 0xE4BfB9b344A0Ae89702184281F13A295F3D49e15;
    IAjnaPoolFactory constant AJNA_POOL_FACTORY = IAjnaPoolFactory(0x6146DD43C5622bB6D12A5240ab9CF4de14eDC625);
    address constant AJNA_POOL_UTILS = 0x30c5eF2997d6a882DE52c4ec01B6D0a5e5B4fAAE;

    // Synth
    address constant SYNTH_GOVERNOR = 0xd1DE3F9CD4AE2F23DA941a67cA4C739f8dD9Af33;
    IPool constant SYNTH_POOL = IPool(0x3364f53cB866762Aef66DeEF2a6b1a17C1F17f46); // Pool 1
    ISmartFarmingManager constant SMART_FARMING = ISmartFarmingManager(0xE0e7Ac2b0884BA8A05190fb6CEAFFaDc7c3AEDf1);
    ISyntheticToken constant msUSD = ISyntheticToken(0xab5eB14c09D416F0aC63661E57EDB7AEcDb9BEfA);

    // Morpho
    address constant MORPHO_USDC_VAULT = 0xd63070114470f685b75B74D60EEc7c1113d33a3D;
    IMorpho constant MORPHO = IMorpho(0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb);

    // Pendle
    address constant PENDLE_ROUTER = 0x888888888889758F76e7103c6CbF23ABbF58F946;

    // LiFi
    address constant LiFi_DIAMOND = 0x1231DEB6f5749EF6cE6943a275A1D3E7486F4EaE;

    // Tokens
    IERC20 constant PT_srUSDe_15JAN2026 = IERC20(0x1Fb3C5c35D95F48e48FFC8e36bCCe5CB5f29F57c);
    IERC20 constant USDC = IERC20(0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48);
    IVPool constant vaUSDC = IVPool(0xa8b607Aa09B6A2E306F93e74c282Fb13f6A80452);
    IVPool constant vaETH = IVPool(0xd1C117319B3595fbc39b471AB1fd485629eb05F2);
    IWETH constant WETH = IWETH(0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2);
    IERC20 constant WBTC = IERC20(0x2260FAC5E5542a773Aa44fBCfeDf7C193bc2C599);
    IERC20 constant DAI = IERC20(0x6B175474E89094C44Da98b954EedeAC495271d0F);
    IERC20 constant USDT = IERC20(0xdAC17F958D2ee523a2206206994597C13D831ec7);
    IERC20 constant weETH = IERC20(0xCd5fE23C85820F7B72D0926FC9b05b43E359b7ee);
    IERC20 constant rsETH = IERC20(0xA1290d69c65A6Fe4DF752f95823fae25cB99e5A7);
    IERC20 constant AAVE = IERC20(0x7Fc66500c84A76Ad7e9c93437bFc5Ac33E2DDaE9);
    IERC20 constant ynETHx = IERC20(0x657d9ABA1DBb59e53f9F3eCAA878447dCfC96dCb);
    IERC20 constant wstETH = IERC20(0x7f39C581F595B53c5cb19bD0b3f8dA6c935E2Ca0);
    IERC20 constant rETH = IERC20(0xae78736Cd615f374D3085123A210448E74Fc6393);
    IERC20 constant PT_stETH_25DEC2025 = IERC20(0xf99985822fb361117FCf3768D34a6353E6022F5F);
    IERC20 constant PT_reUSD_25JUN2026 = IERC20(0x3EAA0F0f0A5d3D595ae4e4b0D27f439d01c3E7b2);
    

    // Others
    address constant UNISWAP_V2_ROUTER = 0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D;
    address constant SUSHISWAP_ROUTER = 0xd9e1cE17f2641f24aE83637ab66a2cca9C378B9F; // UniV2 Fork
    ISwapper constant SWAPPER = ISwapper(0x229f19942612A8dbdec3643CB23F88685CCd56A5);
    IMasterOracle constant MASTER_ORACLE = IMasterOracle(0x80704Acdf97723963263c78F861F091ad04F46E2);
}
