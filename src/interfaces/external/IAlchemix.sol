// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

interface IAlchemix {
    function accounts(address owner) external view returns (int256 debt, address[] memory depositedTokens);

    function convertYieldTokensToUnderlying(address yieldToken, uint256 amount) external view returns (uint256);

    function convertUnderlyingTokensToShares(address yieldToken, uint256 amount) external view returns (uint256);

    function convertSharesToYieldTokens(address yieldToken, uint256 amount) external returns (uint256);

    function convertSharesToUnderlyingTokens(address yieldToken, uint256 amount) external returns (uint256);

    function deposit(address yieldToken, uint256 amount, address recipient) external returns (uint256);

    function depositUnderlying(
        address yieldToken,
        uint256 amount,
        address recipient,
        uint256 minimumAmountOut
    ) external returns (uint256);

    function minimumCollateralization() external view returns (uint256);

    function mint(uint256 amount, address recipient) external;

    function positions(
        address owner,
        address yieldToken
    ) external view returns (uint256 shares, uint256 lastAccruedWeight);

    function repay(address underlyingToken, uint256 amount, address recipient) external returns (uint256);

    function totalValue(address owner) external view returns (uint256);

    function withdraw(address yieldToken, uint256 shares, address recipient) external returns (uint256);

    function getYieldTokensPerShare(address yieldToken) external returns (uint256 shares);

    function withdrawUnderlying(
        address yieldToken,
        uint256 shares,
        address recipient,
        uint256 minimumAmountOut
    ) external returns (uint256);

    function debtToken() external view returns (address);

    function getYieldTokenParams(
        address yieldTokens
    )
        external
        view
        returns (
            uint8 decimals,
            address underlyingToken,
            address adapter,
            uint256 maximumLoss,
            uint256 maximumExpectedValue,
            uint256 creditUnlockRate,
            uint256 activeBalance,
            uint256 harvestableBalance,
            uint256 totalShares,
            uint256 expectedValue,
            uint256 pendingCredit,
            uint256 distributedCredit,
            uint256 lastDistributionBlock,
            uint256 accruedWeight,
            bool enabled
        );
}
