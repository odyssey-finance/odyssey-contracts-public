// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {MorphoBorrowStrategyBaseFuzzTest} from "./MorphoBorrowStrategyBase.fuzz.t.sol";
import {IERC20Metadata} from "@openzeppelin/contracts/token/ERC20/extensions/IERC20Metadata.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SwapAggregator} from "../../helpers/SwapCalldata.sol";
import {Id, MarketParams} from "src/interfaces/external/IMorpho.sol";
import {console} from "forge-std/console.sol";

/// @dev Every run fetches several LiFi quotes, whose anonymous tier allows ~75 requests per 2 hours.
/// forge-config: default.fuzz.runs = 3
contract MorphoBorrow_sUSDe_msUSD_MainnetFuzzTest is MorphoBorrowStrategyBaseFuzzTest {
    function setUp() public override {
        // sUSDe/msUSD market on mainnet
        MARKET_ID = 0xc9098061d437a9dd53b0070cb33df6fca1a0a5ead288588c88699b0420c1c078;

        STRATEGY_ID = 10; // MorphoBorrowStrategy
        // 0x refuses sUSDe trades ("BUY_TOKEN_NOT_AUTHORIZED_FOR_TRADE")
        swapAggregator = SwapAggregator.LiFi;
        super.setUp();
        MarketParams memory _params = morpho.idToMarketParams(Id.wrap(MARKET_ID));
        DEPOSIT_TOKEN = IERC20(_params.collateralToken);
        BORROW_TOKEN = IERC20(_params.loanToken);
    }

    function testFuzz_open_leveraged(uint256 _marginDeposit, uint256 _leverageX) public virtual override {
        _marginDeposit = bound(_marginDeposit, 1000, 2000);
        _leverageX = bound(_leverageX, 2, 3) * 1e18;
        _marginDeposit = _marginDeposit * (10 ** IERC20Metadata(address(DEPOSIT_TOKEN)).decimals());
        _open_leveraged_and_assert(_marginDeposit, _leverageX);
    }

    /// @dev msUSD trades below its oracle price, so leveraged positions need extra debt; above 3x the
    ///      resulting LTV would exceed the market's LLTV (91.5%).
    function testFuzz_close_leveraged(uint256 _marginDeposit, uint256 _leverageX) public virtual override {
        _marginDeposit = bound(_marginDeposit, 1, 10);
        _leverageX = bound(_leverageX, 2, 3) * 1e18;
        _marginDeposit = _marginDeposit * (10 ** IERC20Metadata(address(DEPOSIT_TOKEN)).decimals());
        _open_leveraged(_marginDeposit, _leverageX);
        _close_leveraged();
        assertEq(position.borrowedAmount(), 0);
        assertEq(position.depositedAmount(), 0);
    }
}
