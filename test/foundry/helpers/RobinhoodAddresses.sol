// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IWETH} from "src/interfaces/external/IWETH.sol";
import {IERC4626} from "@openzeppelin/contracts/interfaces/IERC4626.sol";
import {IMorpho} from "src/interfaces/external/IMorpho.sol";
import {PositionRegistry} from "src/PositionRegistry.sol";
import {SwapAggregator} from "src/components/SwapAggregator.sol";
import {FlashLoanExecutor} from "src/executors/flash-loan/FlashLoanExecutor.sol";

/// @dev Robinhood Chain (chainId 4663)
/// Note: this chain has no Metronome `MasterOracle` and no Vesper `Swapper` deployment,
/// so tests must use `MasterOracleMock` + `SwapperMock` instead.
library RobinhoodAddresses {
    address internal constant NATIVE_TOKEN = 0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE;

    // Tokens
    IWETH public constant WETH = IWETH(0x0Bd7D308f8E1639FAb988df18A8011f41EAcAD73);
    IERC20 public constant USDG = IERC20(0x5fc5360D0400a0Fd4f2af552ADD042D716F1d168); // 6 decimals
    IERC20 public constant USDe = IERC20(0x5d3a1Ff2b6BAb83b63cd9AD0787074081a52ef34); // 18 decimals
    IERC20 public constant syrupUSDG = IERC20(0x40858070814a57FdF33a613ae84fE0a8b4a874f7); // 6 decimals

    // Stock tokens (collateral for the tokenized-equity Morpho markets)
    IERC20 public constant TSLA = IERC20(0x322F0929c4625eD5bAd873c95208D54E1c003b2d);
    IERC20 public constant NVDA = IERC20(0xd0601CE157Db5bdC3162BbaC2a2C8aF5320D9EEC);
    IERC20 public constant SPY = IERC20(0x117cc2133c37B721F49dE2A7a74833232B3B4C0C);
    IERC20 public constant AAPL = IERC20(0xaF3D76f1834A1d425780943C99Ea8A608f8a93f9);

    // Morpho
    IMorpho constant MORPHO = IMorpho(0x9D53d5E3bd5E8d4Cbfa6DB1ca238AEA02E651010);
    address constant MORPHO_ADAPTIVE_CURVE_IRM = 0x2BD3d5965B26B51814AC95127B2b80dD6CcC0fa1;

    // Morpho market ids (all loaned in USDG)
    bytes32 constant MORPHO_MARKET_USDe_USDG = 0xc845da65a020ddca5f132efa8fea79676d8edfdea504226a4c01e7a9e34cddd6; // 91.5% lltv
    bytes32 constant MORPHO_MARKET_syrupUSDG_USDG =
        0x919a9b6b94dae7c86620eaf7a08e597aae8a4c3a9e9c7671771fbaf62b6b61c7; // 91.5% lltv
    bytes32 constant MORPHO_MARKET_WETH_USDG = 0x7c820d6a09502d63be80bb8025ec479d29d7c06e70f8df65a92aaeed23a366e2; // 77% lltv
    bytes32 constant MORPHO_MARKET_TSLA_USDG = 0xf4dff250826a86627545e5c6594b3b249db3ad2ec5eed56c02833d2a67acf445; // 77% lltv
    bytes32 constant MORPHO_MARKET_SPY_USDG = 0xe4f745e6620e169ee2664111e61e448d2e0d58ea0129fd5fb0db940f5e0f801b; // 86% lltv

    // ERC4626 vaults
    IERC4626 constant SPARK_SAVINGS_USDG = IERC4626(0xde770c84FE66E063336b31737cFE9790f18c4087); // spUSDG
    IERC4626 constant STEAKHOUSE_USDG = IERC4626(0xBeEff033F34C046626B8D0A041844C5d1A5409dd); // steakUSDG

    // Odyssey (deployed on Robinhood Chain)
    PositionRegistry constant POSITION_REGISTRY = PositionRegistry(0xeE156D8ea7b96a5524CcC3CF9283ab85E80E9534);
    SwapAggregator constant SWAP_AGGREGATOR = SwapAggregator(0x62B107f3327667Ee30e153a024e4000a454496A6);
    FlashLoanExecutor constant FLASH_LOAN_EXECUTOR =
        FlashLoanExecutor(payable(0xFc57085e4Af60bB7e0041B240D570B4750baa60d));
    address constant MORPHO_BORROW_STRATEGY = 0x276e97789376cC445CfE4a00D4839E66D002e439;
    address constant ERC4626_STRATEGY = 0x5b2529a30221A0af8C6A2Dc9412685Cb163C847c;
    address constant MORPHO_COMPONENT = 0x0C8f40b35ac91961162844cb5ab240bF64cb2311;
    address constant ERC4626_COMPONENT = 0x928f67791D6Ae82bCD8bB6a70a14E9928Af27424;
    address constant MORPHO_FLASH_LOAN = 0x688144b9432cEfd5Bc6fb10A6C5bA47C05CcCE71;
    address constant PERFORMANCE_FEE_POLICY_1000_0_0 = 0x1D4C8Fa4cEFc6AB508D636699e4887DC4F5ccC8B;
    address constant ODYSSEY_SAFE = 0xd44A3e93A256c445F17a12f35A0ffEf975ec6817;

    uint256 constant MORPHO_STRATEGY_ID = 1;
    uint256 constant ERC4626_STRATEGY_ID = 2;

    // Swap venues
    address constant ONE_INCH = 0x111111125421cA6dc452d289314280a0f8842A65;
    address constant MATCHA_ALLOWANCE_HOLDER = 0x0000000000001fF3684f28c67538d4D072C22734;
    address constant UNISWAP_UNIVERSAL_ROUTER = 0x66a9893cC07D91D95644AEDD05D03f95e1dBA8Af;
}
