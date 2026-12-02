// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {MorphoBorrowLeverageTestBase} from "./MorphoBorrowLeverageTestBase.t.sol";

/// @notice Leverage + deleverage e2e test for the Morpho sUSDv:msUSD market on a mainnet fork,
///         driven through the real deployed FlashLoanExecutor. Nothing is mocked.
contract MorphoBorrow_sUSDv_msUSD_MainnetTest is MorphoBorrowLeverageTestBase {
    // Market collateral token (sUSDv).
    address constant SUSDV = 0x7473Da16F17abA0D920605e1F9560A99a6F6314A;

    function setUp() public {
        // sUSDv/msUSD market on mainnet.
        MARKET_ID = 0xac0ab81265f0e0fa1f0d304c43bf563569339e5a1564372680b6c8eb644793e4;

        STRATEGY_ID = 10; // MorphoBorrowStrategy
        AMOUNT_IN = 10e18; // USD-scale margin; tune to market liquidity
        LEVERAGE_X = 2e18;

        _baseSetUp();

        // Guard: the provided market's collateral must be sUSDv.
        assertEq(address(DEPOSIT_TOKEN), SUSDV, "collateral != sUSDv");
    }
}
