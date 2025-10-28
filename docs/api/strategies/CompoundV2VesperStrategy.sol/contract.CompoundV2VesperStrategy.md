# CompoundV2VesperStrategy

**Inherits:**
[Strategy](/src/strategies/Strategy.sol/abstract.Strategy.md)

## Functions

### previewBorrowParams

Preview position's borrow params
This function is useful to calculate leverage and APY before opening a position

```solidity
function previewBorrowParams(bytes memory positionParams_)
    external
    view
    returns (uint256 _collateralFactor, uint256 _interestRate);
```

**Parameters**

| Name              | Type    | Description                                                                                                                                                                                                                                                                                                                                |
| ----------------- | ------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `positionParams_` | `bytes` | The positions' params (i.e., collateral asset and target protocol config). The `positionParams_` is encoded by `abi.encode(_genericParams, _customParams)` where `_genericParams` is `abi.encode(collateral)`, and `_customParams` is protocol-related encoded params (See: `_setCustomParams` from the target strategy's implementation). |

**Returns**

| Name                | Type      | Description                                                    |
| ------------------- | --------- | -------------------------------------------------------------- |
| `_collateralFactor` | `uint256` | The collateral factor of the deposit token (e.g. 0.7e18 = 70%) |
| `_interestRate`     | `uint256` | The interest rate of the borrow token (e.g. 0.1e18 = 10%)      |

### ltv

Get Loan-to-value

```solidity
function ltv() external view override returns (uint256 _ltv);
```

**Returns**

| Name   | Type      | Description                                       |
| ------ | --------- | ------------------------------------------------- |
| `_ltv` | `uint256` | The `debt/collateral` ratio (e.g., 50% == 0.5e18) |

### collateralFactor

Get collateral factor of the deposit token (e.g. 0.7e18 = 70%)

```solidity
function collateralFactor() public view override returns (uint256);
```

**Returns**

| Name     | Type      | Description           |
| -------- | --------- | --------------------- |
| `<none>` | `uint256` | The collateral factor |

### interestRate

Interest rate of the borrow token (e.g. 0.1e18 = 10%)

```solidity
function interestRate() external view override returns (uint256);
```

**Returns**

| Name     | Type      | Description       |
| -------- | --------- | ----------------- |
| `<none>` | `uint256` | The interest rate |

### healthFactor

Health factor of the position (i.e., >= 1e18 means healthy position)

```solidity
function healthFactor() external view override returns (uint256);
```

**Returns**

| Name     | Type      | Description       |
| -------- | --------- | ----------------- |
| `<none>` | `uint256` | The health factor |

### depositAndBorrow

Deposit collateral and borrow

```solidity
function depositAndBorrow(bytes memory params_) external isFeature;
```

**Parameters**

| Name      | Type    | Description                                                                                                                                |
| --------- | ------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| `params_` | `bytes` | The feature's params The `params_` is protocol-related encoded params (See: `depositAndBorrow` from the target strategy's implementation). |

### repayAndWithdraw

Repay debt and withdraw collateral

```solidity
function repayAndWithdraw(bytes memory params_) external isFeature;
```

**Parameters**

| Name      | Type    | Description                                                                                                                                |
| --------- | ------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| `params_` | `bytes` | The feature's params The `params_` is protocol-related encoded params (See: `repayAndWithdraw` from the target strategy's implementation). |

### deposit

Deposit collateral

```solidity
function deposit(bytes memory params_) external isFeature;
```

**Parameters**

| Name      | Type    | Description                                                                                                                       |
| --------- | ------- | --------------------------------------------------------------------------------------------------------------------------------- |
| `params_` | `bytes` | The feature's params The `params_` is protocol-related encoded params (See: `deposit` from the target strategy's implementation). |

### borrow

Borrow token

```solidity
function borrow(bytes memory params_) external isFeature;
```

**Parameters**

| Name      | Type    | Description                                                                                                                      |
| --------- | ------- | -------------------------------------------------------------------------------------------------------------------------------- |
| `params_` | `bytes` | The feature's params The `params_` is protocol-related encoded params (See: `borrow` from the target strategy's implementation). |

### repay

Repay debt

```solidity
function repay(bytes memory params_) external isFeature;
```

**Parameters**

| Name      | Type    | Description                                                                                                                     |
| --------- | ------- | ------------------------------------------------------------------------------------------------------------------------------- |
| `params_` | `bytes` | The feature's params The `params_` is protocol-related encoded params (See: `repay` from the target strategy's implementation). |

### withdraw

Withdraw collateral

```solidity
function withdraw(bytes memory params_) external isFeature;
```

**Parameters**

| Name      | Type    | Description                                                                                                                        |
| --------- | ------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `params_` | `bytes` | The feature's params The `params_` is protocol-related encoded params (See: `withdraw` from the target strategy's implementation). |

### withdrawFromYield

Withdraw borrow token from yield protocol

```solidity
function withdrawFromYield(bytes memory params_) external isFeature;
```

**Parameters**

| Name      | Type    | Description                                                                                                                                 |
| --------- | ------- | ------------------------------------------------------------------------------------------------------------------------------------------- |
| `params_` | `bytes` | The feature's params The `params_` is protocol-related encoded params (See: `withdrawFromYield` from the target strategy's implementation). |

### depositToYield

Deposit borrowed token to yield protocol

```solidity
function depositToYield(bytes memory params_) external isFeature;
```

**Parameters**

| Name      | Type    | Description                                                                                                                              |
| --------- | ------- | ---------------------------------------------------------------------------------------------------------------------------------------- |
| `params_` | `bytes` | The feature's params The `params_` is protocol-related encoded params (See: `depositToYield` from the target strategy's implementation). |

### cTokenDeposit

```solidity
function cTokenDeposit() public view returns (ICToken);
```

### cTokenBorrow

```solidity
function cTokenBorrow() public view returns (ICToken);
```

### borrowToken

Get borrow token

```solidity
function borrowToken() public view returns (IERC20);
```

**Returns**

| Name     | Type     | Description      |
| -------- | -------- | ---------------- |
| `<none>` | `IERC20` | The borrow token |

### vPool

```solidity
function vPool() public view returns (IVPool);
```

### depositedAmount

Get collateral balance

```solidity
function depositedAmount() public view returns (uint256);
```

**Returns**

| Name     | Type      | Description                       |
| -------- | --------- | --------------------------------- |
| `<none>` | `uint256` | The deposited amount (in `asset`) |

### borrowedAmount

Debt balance

```solidity
function borrowedAmount() public view returns (uint256);
```

**Returns**

| Name     | Type      | Description                            |
| -------- | --------- | -------------------------------------- |
| `<none>` | `uint256` | The borrowed amount (in `borrowToken`) |

## Errors

### InvalidCompoundToken

```solidity
error InvalidCompoundToken();
```

### InvalidVesperPool

```solidity
error InvalidVesperPool();
```
