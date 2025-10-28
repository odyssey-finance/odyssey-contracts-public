# FlashLoanExecutor

A ERC7579 module implementation to perform flash loan on behalf of the smart account

## Functions

### getRepayAmount

Get flash-loan repayment amount

```solidity
function getRepayAmount(address borrowToken_, uint256 borrowAmount_) external view returns (uint256);
```

**Parameters**

| Name            | Type      | Description          |
| --------------- | --------- | -------------------- |
| `borrowToken_`  | `address` | The borrow token     |
| `borrowAmount_` | `uint256` | The amount to borrow |

**Returns**

| Name     | Type      | Description         |
| -------- | --------- | ------------------- |
| `<none>` | `uint256` | The amount to repay |

### start

Do a flash-loan

```solidity
function start(
    IERC20 borrowToken_,
    uint256 borrowAmount_,
    address beneficiary_,
    SwapParams memory zapInParams_,
    Execution[] memory executions_
) external;
```

**Parameters**

| Name            | Type                                                                                         | Description                                                                                                                       |
| --------------- | -------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------- |
| `borrowToken_`  | `IERC20`                                                                                     | The token to flash borrow                                                                                                         |
| `borrowAmount_` | `uint256`                                                                                    | The amount to flash borrow                                                                                                        |
| `beneficiary_`  | `address`                                                                                    | The `borrowAmount_` receiver (i.e., position address)                                                                             |
| `zapInParams_`  | [SwapParams](/docs/api/components//SwapAggregator.sol/contract.SwapAggregator.md#swapparams) | Swap parameters for the case `beneficiary_` needs to receive a token other than the `borrowToken_`                                |
| `executions_`   | `Execution[]`                                                                                | The smart account executions with the flash loan logic (at some point the repay amount must be transferred back to this contract) |

## Errors

### AddressIsNull

```solidity
error AddressIsNull();
```

### CouldNotFillFlashLoan

```solidity
error CouldNotFillFlashLoan();
```

### CanNotRepayFlashLoan

```solidity
error CanNotRepayFlashLoan(uint256 expected, uint256 actual);
```

### SenderIsNotTheOwner

```solidity
error SenderIsNotTheOwner();
```

### LendersListIsEmpty

```solidity
error LendersListIsEmpty();
```

### SenderIsNotValidComponent

```solidity
error SenderIsNotValidComponent();
```

### InvalidSender

```solidity
error InvalidSender();
```

### InvalidInitiator

```solidity
error InvalidInitiator();
```

### TokenNotSupported

```solidity
error TokenNotSupported();
```

### InvalidSwapParams

```solidity
error InvalidSwapParams();
```
