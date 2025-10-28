# Definitions

- Operation: ERC-4337 operation
- Feature: A Strategy's meaningful operation (e.g. repay, leverage, deposit, withdraw, etc)
- Strategy: A yield routing that will be used by a position
- Position: A proxy contract that implements a strategy and has it own custom parameters (i.e., tokens to be used)

# Total Allocated (TVL)

We can break the value hold by a position in two categories:

1. Allocated: The "working capital" (e.g., `totalAllocated = deposits - debt` for a leverage strategy).
2. Transient tokens (or buffer): The token balances that aren't allocated and are temporarily sitting in the position.

For yield performance tracking purpose, we only consider the allocated amount. The `totalAllocated` uses `asset` unit.

Note: Claimable amounts aren't tracked and they will be consider as part of totalAllocated after the claiming.

![image](tvl.png)

# Transfers

None of the features will handle token transfers. The transfers will be executed separately. Examples:

## Push example

```
// op1
asset.transfer(position, 100)

// op2
position.push(100) // uses the balance from previous transfer
```

## Pull example

```
// op1
position.pull(50) // withdraw to the position itself

// op2
position.transferOut(50)
```

# Feature types

We can classify all features in one of these categories

1. Increases `totalAllocated` (e.g., push, deposit, repay, claim)
2. Decreases `totalAllocated` (e.g., pull, withdraw)
3. Doesn't change `totalAllocated`(e.g., withdrawCollateralAndRepay)

# Fees

Given the specifications above, we can generalize how fee is calculated by only looking for the `totalAllocated` amount. By looking the its delta after an feature we discover the amountIn/amountOut and use it for fee calculation.
This also means that token transfers (buffer-in/buffer-out) aren't considered events for fee incidence.

## Examples

### Push example

```
allocatedBefore = _totalAllocated()
push(params)
allocatedAfter = _totalAllocated()
amountIn = _allocatedAfter - _allocatedBefore;
pendingFees += feePolicy.quoteAllocatedInFee(amountIn)
```

### Pull example

```
allocatedBefore = _totalAllocated()
pull(params)
allocatedAfter = _totalAllocated()
amountOut = _allocatedBefore - _allocatedAfter;
pendingFees += feePolicy.quoteAllocatedOutFee(amountOut)
```

### Repay example

```
allocatedBefore = _totalAllocated()
repay(params)
allocatedAfter = _totalAllocated()
amountIn = _allocatedAfter - _allocatedBefore;
pendingFees += feePolicy.quoteAllocatedInFee(amountIn)
```

### Claim example

```
claimedInAssets = claimAndSwap()
allocate(claimedInAssets)
pendingFees += feePolicy.quoteTimeBasedFee()
```

**Notes**

- We don't want to consider claim in the same way as a deposit, it'll be treated as a profit (similar to yield-based `totalAllocated` expansion).
- We must allocate the claimed amount to increase the `totalAllocated` amount and allow APY/Time-based fee policy to consider the outcome profit.

## Generalize Fee Collection

As we can see from the examples above, we can apply the same logic for all strategy' custom features (push, pull, repay, etc) as follow:

```
allocatedBefore = _totalAllocated()
feature(params)
allocatedAfter = _totalAllocated()

if(_allocatedBefore < allocatedAfter) {
   amountIn = _allocatedAfter - _allocatedBefore;
   pendingFees += feePolicy.quoteAllocatedInFee(amountIn)
} else if (_allocatedBefore > allocatedAfter) {
   amountOut = _allocatedBefore - _allocatedAfter;
   pendingFees += feePolicy.quoteAllocatedOutFee(amountOut)
} else {
   pendingFees += feePolicy.quoteTimeBasedFee()
}

```

There are just a few exceptions that are `open()`, `close()` and `claim()` which are implemented at `Strategy` contract level.
