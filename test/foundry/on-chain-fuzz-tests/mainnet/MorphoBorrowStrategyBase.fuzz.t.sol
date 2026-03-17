// SPDX-License-Identifier: UNLICENSED
pragma solidity 0.8.29;

import {StrategyBaseMainnetFuzzTest} from "./StrategyBase.mainnet.fuzz.t.sol";
import {IMorpho} from "src/interfaces/external/IMorpho.sol";
import {MainnetAddresses} from "../../helpers/MainnetAddresses.sol";
import {Id, MarketParams, IOracle} from "src/interfaces/external/IMorpho.sol";

abstract contract MorphoBorrowStrategyBaseFuzzTest is StrategyBaseMainnetFuzzTest {
    uint256 constant ORACLE_PRICE_SCALE = 1e36;

    IMorpho morpho = IMorpho(MainnetAddresses.MORPHO);
    bytes32 MARKET_ID;

    function _quoteCollateralInBorrow(uint256 amount_) internal view override returns (uint256 _amountOut) {
        MarketParams memory _marketParams = morpho.idToMarketParams(Id.wrap(MARKET_ID));
        uint256 _collateralPrice = IOracle(_marketParams.oracle).price(); // denominated in borrow token

        _amountOut = (amount_ * _collateralPrice) / ORACLE_PRICE_SCALE;

        _amountOut = (_amountOut * 100_50) / 100_00;
    }

    function _quoteBorrowInCollateral(uint256 amount_) internal view virtual override returns (uint256 _amountOut) {
        MarketParams memory _marketParams = morpho.idToMarketParams(Id.wrap(MARKET_ID));
        uint256 _collateralPrice = IOracle(_marketParams.oracle).price(); // denominated in deposit token

        _amountOut = (amount_ * ORACLE_PRICE_SCALE) / _collateralPrice;

        _amountOut = (_amountOut * 100_50) / 100_00;
    }

    function _getPositionParams() internal view override returns (bytes memory) {
        return abi.encode(abi.encode(address(DEPOSIT_TOKEN)), abi.encode(MARKET_ID));
    }
}
