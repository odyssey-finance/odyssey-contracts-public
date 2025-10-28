// SPDX-License-Identifier: MIT

pragma solidity ^0.8.9;

interface ILToken {
    function underlying() external view returns (address);

    function underlyingBalanceOf(address account) external view returns (uint256);

    function borrowBalanceOf(address account) external view returns (uint256);

    function _totalBorrow() external view returns (uint256);

    function totalReserve() external view returns (uint256);

    function exchangeRate() external view returns (uint256);

    function getCash() external view returns (uint256);

    function getRateModel() external view returns (IRateModel);

    function accruedBorrowBalanceOf(address account) external returns (uint256);

    function balanceOf(address account) external view returns (uint256);
}

interface ICore {
    struct MarketInfo {
        bool isListed;
        uint256 supplyCap;
        uint256 borrowCap;
        uint256 collateralFactor;
    }

    function labDistributor() external view returns (ILABDistributor);

    function marketListOf(address account) external view returns (address[] memory);

    function marketInfoOf(address lToken) external view returns (MarketInfo memory);

    function enterMarkets(address[] memory lTokens) external;

    function supply(address lToken, uint256 underlyingAmount) external payable returns (uint256);

    function redeemUnderlying(address lToken, uint256 underlyingAmount) external returns (uint256 redeemed);

    function borrow(address lToken, uint256 amount) external;

    function repayBorrow(address lToken, uint256 amount) external payable;

    function priceCalculator() external view returns (IPriceCalculator);

    function claimLab() external;
}

interface IPriceCalculator {
    struct ReferenceData {
        uint256 lastData;
        uint256 lastUpdated;
    }

    function priceOf(address asset) external view returns (uint256);

    function pricesOf(address[] memory assets) external view returns (uint256[] memory);

    function priceOfETH() external view returns (uint256);

    function getUnderlyingPrice(address lToken) external view returns (uint256);

    function getUnderlyingPrices(address[] memory lTokens) external view returns (uint256[] memory);
}

interface IRateModel {
    function getBorrowRate(uint256 cash, uint256 borrows, uint256 reserves) external view returns (uint256);

    function getSupplyRate(
        uint256 cash,
        uint256 borrows,
        uint256 reserves,
        uint256 reserveFactor
    ) external view returns (uint256);
}

interface ILABDistributor {
    function LAB() external view returns (address);

    function accuredLAB(address[] calldata markets, address account) external view returns (uint);
}
