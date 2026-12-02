// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {MorphoBorrowLeverageTestBase} from "./MorphoBorrowLeverageTestBase.t.sol";

/// @notice Leverage + deleverage e2e test for the Morpho vastETH:msETH market on a mainnet fork,
///         driven through the real deployed FlashLoanExecutor. Nothing is mocked.
contract MorphoBorrow_vastETH_msETH_MainnetTest is MorphoBorrowLeverageTestBase {
    // Market collateral token (vastETH / vaSTETH).
    address constant VASTETH = 0x4Dbe3f01aBe271D3E65432c74851625a8c30Aa7B;

    function setUp() public {
        // vastETH/msETH market on mainnet.
        MARKET_ID = 0x6988c7a5ad0a0a4f0bf3756a2ce242fe069bffcdd010f1a42f45ee5e8632adfc;

        STRATEGY_ID = 10; // MorphoBorrowStrategy
        AMOUNT_IN = 10e18; // ETH-scale margin; tune to market liquidity
        LEVERAGE_X = 2e18;

        _baseSetUp();

        // Guard: the provided market's collateral must be vastETH.
        assertEq(address(DEPOSIT_TOKEN), VASTETH, "collateral != vastETH");
    }
}
