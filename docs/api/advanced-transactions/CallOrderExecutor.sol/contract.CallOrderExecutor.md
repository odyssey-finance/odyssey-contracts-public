# CallOrderExecutor

**Inherits:**
[AdvancedTransactionExecutor](/docs/api/advanced-transactions/AdvancedTransactionExecutor.sol/abstract.AdvancedTransactionExecutor.md)

## Events

### CallOrderFilled

```solidity
event CallOrderFilled();
```

## Errors

### InvalidArrays

```solidity
error InvalidArrays();
```

### ReturnConditionFailed

```solidity
error ReturnConditionFailed(uint256 actual, Operator operator, uint256 expected);
```

## Structs

### ReturnCondition

```solidity
// Condition to considers an execution as valid based on its return
// E.g., The balance of a given token after the order execution must be `>= 1_000e18`
struct ReturnCondition {
    // The operator (e.g., `==`, `>`, `<`, etc)
    Operator operator;
    // The value for comparison
    uint256 expected;
}
```

### AdditionalData

```solidity
// The smart account executions and their validity conditions
struct AdditionalData {
    // The array of ERC-7579 execution/call objects
    Execution[] executions;
    // The array of validity conditions
    // The `conditions` array may be shorter than the `executions` length if only an initial subset of execution should be validated
    ReturnCondition[] conditions;
}
```

## Enums

### Operator

```solidity
enum Operator {
    NONE,
    EQ,
    NE,
    GT,
    LT,
    GE,
    LE
}
```
