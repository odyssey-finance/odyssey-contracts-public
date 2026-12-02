// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {MorphoBorrowStrategyBaseFuzzTest} from "./MorphoBorrowStrategyBase.fuzz.t.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SwapAggregator} from "../../helpers/SwapCalldata.sol";
import {Id, MarketParams} from "src/interfaces/external/IMorpho.sol";

/// @dev Every run fetches several 0x quotes; more runs get rate limited by the API.
/// forge-config: default.fuzz.runs = 3
contract MorphoBorrow_WstETH_WETH_MainnetFuzzTest is MorphoBorrowStrategyBaseFuzzTest {
    function setUp() public override {
        // wstETH/WETH market on mainnet
        MARKET_ID = 0xb8fc70e82bc5bb53e773626fcc6a23f7eefa036918d7ef216ecfb1950a94a85e;

        STRATEGY_ID = 10; // MorphoBorrowStrategy
        swapAggregator = SwapAggregator.Matcha0x;
        super.setUp();
        MarketParams memory _params = morpho.idToMarketParams(Id.wrap(MARKET_ID));
        DEPOSIT_TOKEN = IERC20(_params.collateralToken);
        BORROW_TOKEN = IERC20(_params.loanToken);
    }
}
