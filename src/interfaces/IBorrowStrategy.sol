// SPDX-License-Identifier: MIT
pragma solidity 0.8.29;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IStrategy} from "./IStrategy.sol";

interface IBorrowStrategy is IStrategy {
    /// @notice Open a borrow position
    /// @param asset_ The collateral asset
    /// @param customParams_ Protocol-specific parameters (See: `_setCustomParams` from the target strategy's implementation)
    /// @param depositAmount_ The amount of collateral to deposit
    /// @param borrowAmount_ The amount to borrow
    function open(address asset_, bytes memory customParams_, uint256 depositAmount_, uint256 borrowAmount_) external;

    /// @notice Close a borrow position
    /// @param repayAmount_ The amount of debt to repay
    /// @param withdrawAmount_ The amount of collateral to withdraw
    function close(uint256 repayAmount_, uint256 withdrawAmount_) external;

    /// @notice Push assets into the position (deposit collateral and borrow)
    /// @param depositAmount_ The amount of collateral to deposit
    /// @param borrowAmount_ The amount to borrow
    function push(uint256 depositAmount_, uint256 borrowAmount_) external;

    /// @notice Pull assets from the position (repay debt and withdraw collateral)
    /// @param repayAmount_ The amount of debt to repay
    /// @param withdrawAmount_ The amount of collateral to withdraw
    function pull(uint256 repayAmount_, uint256 withdrawAmount_) external;

    /// @notice Get Loan-to-value
    /// @return _ltv The `debt/collateral` ratio (e.g., 50% == 0.5e18)
    function ltv() external view returns (uint256 _ltv);

    /// @notice Deposit collateral and borrow
    /// @param depositAmount_ The amount of collateral to deposit
    /// @param borrowAmount_ The amount to borrow
    function depositAndBorrow(uint256 depositAmount_, uint256 borrowAmount_) external;

    /// @notice Repay debt and withdraw collateral
    /// @param repayAmount_ The amount of debt to repay
    /// @param withdrawAmount_ The amount of collateral to withdraw
    function repayAndWithdraw(uint256 repayAmount_, uint256 withdrawAmount_) external;

    /// @notice Deposit collateral
    /// @param amount_ The amount of collateral to deposit
    function deposit(uint256 amount_) external;

    /// @notice Withdraw collateral
    /// @param amount_ The amount of collateral to withdraw
    function withdraw(uint256 amount_) external;

    /// @notice Borrow token
    /// @param amount_ The amount to borrow
    function borrow(uint256 amount_) external;

    /// @notice Repay debt
    /// @param amount_ The amount of debt to repay
    function repay(uint256 amount_) external;

    /// @notice Get borrow token
    /// @return The borrow token
    function borrowToken() external view returns (IERC20);

    /// @notice Get collateral balance
    /// @return The deposited amount (in `asset`)
    function depositedAmount() external view returns (uint256);

    /// @notice Debt balance
    /// @return The borrowed amount (in `borrowToken`)
    function borrowedAmount() external view returns (uint256);

    /// @notice Get collateral factor of the deposit token (e.g. 0.7e18 = 70%)
    /// @return The collateral factor
    function collateralFactor() external view returns (uint256);

    /// @notice Interest rate of the borrow token (e.g. 0.1e18 = 10%)
    /// @return The interest rate
    function interestRate() external view returns (uint256);

    /// @notice Health factor of the position (i.e., >= 1e18 means healthy position)
    /// @return The health factor
    function healthFactor() external view returns (uint256);

    /// @notice Preview position's borrow params
    /// This function is useful to calculate leverage and APY before opening a position
    /// @param positionParams_ The positions' params (i.e., collateral asset and target protocol config).
    /// The `positionParams_` is encoded by `abi.encode(_genericParams, _customParams)` where `_genericParams` is `abi.encode(collateral)`,
    /// and `_customParams` is protocol-related encoded params (See: `_setCustomParams` from the target strategy's implementation).
    /// @return _collateralFactor The collateral factor of the deposit token (e.g. 0.7e18 = 70%)
    /// @return _interestRate The interest rate of the borrow token (e.g. 0.1e18 = 10%)
    /// @return _minBorrowAmount The minimum amount allowed to borrow
    function previewBorrowParams(
        bytes memory positionParams_
    ) external view returns (uint256 _collateralFactor, uint256 _interestRate, uint256 _minBorrowAmount);
}
