# SwapAggregator

## Functions

### swap

Execute a swap The actual swap must correspond the metadata set in parameters otherwise the call will revert.

```solidity
function swap(SwapParams calldata swapParams_) external returns (uint256 _amountIn, uint256 _amountOut);
```

**Parameters**

| Name          | Type                        | Description     |
| ------------- | --------------------------- | --------------- |
| `swapParams_` | [`SwapParams`](#swapparams) | The swap params |

## Errors

### NoCallData

```solidity
error NoCallData();
```

### SwapWasNotExecuted

```solidity
error SwapWasNotExecuted();
```

### AddressIsNull

```solidity
error AddressIsNull();
```

## Structs

### SwapParams

```solidity
struct SwapParams {
    // The token to sell
    IERC20 tokenIn;
    // The token to buy
    IERC20 tokenOut;
    // The amount to sell
    uint256 amountIn;
    // The beneficiary of the swap
    address receiver;
    // The aggregator's call that will perform the swap.
    // Check `SwapAggregator.EXECUTOR` to see which swapper/aggregator contract will be called.
    bytes callData;
}
```
