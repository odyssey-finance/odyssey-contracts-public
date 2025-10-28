# SwapOrderExecutor

**Inherits:**
[AdvancedTransactionExecutor](/docs/api/advanced-transactions/AdvancedTransactionExecutor.sol/abstract.AdvancedTransactionExecutor.md)

## Events

### SwapOrderExecuted

```solidity
event SwapOrderExecuted(IERC20 tokenIn, uint256 amountIn, IERC20 tokenOut, uint256 amountOut);
```

## Errors

### InvalidToken

```solidity
error InvalidToken();
```

### InvalidAmount

```solidity
error InvalidAmount();
```

### AmountOutTooLow

```solidity
error AmountOutTooLow(uint256 min, uint256 actual);
```

## Structs

### AdditionalData

```solidity
struct AdditionalData {
    // The token to sell
    IERC20 tokenIn;
    // The amount to sell
    uint256 amountIn;
    // The token to buy
    IERC20 tokenOut;
    // The minimal accepted buy amount
    uint256 amountOutMin;
}
```
