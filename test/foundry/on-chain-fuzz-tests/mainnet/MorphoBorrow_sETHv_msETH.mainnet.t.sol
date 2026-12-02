// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {MorphoBorrowLeverageTestBase} from "./MorphoBorrowLeverageTestBase.t.sol";

/// @notice Leverage + deleverage e2e test for the Morpho sETHv:msETH market on a mainnet fork,
///         driven through the real deployed FlashLoanExecutor. Nothing is mocked.
contract MorphoBorrow_sETHv_msETH_MainnetTest is MorphoBorrowLeverageTestBase {
    // Market collateral token (sETHv).
    address constant SETHV = 0x1E0cFbFA5BD27beC4e26b7fE6F4b55E83C2b4a2c;

    function setUp() public {
        // sETHv/msETH market on mainnet.
        MARKET_ID = 0x9607EADDD7BB0D0E529C5B6496E664D521C5BC82BB15E5D8236943C4A25B3724;

        STRATEGY_ID = 10; // MorphoBorrowStrategy
        AMOUNT_IN = 2e18; // ETH-scale margin; tune to market liquidity (Morpho holds only ~4 sETHv to flash loan)
        LEVERAGE_X = 2e18;

        _baseSetUp();

        // Guard: the provided market's collateral must be sETHv.
        assertEq(address(DEPOSIT_TOKEN), SETHV, "collateral != sETHv");
    }
}
