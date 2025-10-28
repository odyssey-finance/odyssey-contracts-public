# AdvancedTransactionExecutor

## State Variables

### fee

```solidity
FeeConfig public fee;
```

### cancelled

```solidity
mapping(address owner => mapping(bytes32 orderHash => bool)) public cancelled;
```

## Functions

### cancel

Cancel an order
This function must be called from the order's smart account (a.k.a. owner) itself.

```solidity
function cancel(bytes32 orderHash_) external;
```

**Parameters**

| Name         | Type      | Description      |
| ------------ | --------- | ---------------- |
| `orderHash_` | `bytes32` | the order's hash |

### getOrderHash

Get order's hash

```solidity
function getOrderHash(Order memory order_) public view returns (bytes32);
```

**Parameters**

| Name     | Type              | Description      |
| -------- | ----------------- | ---------------- |
| `order_` | [`Order`](#order) | The order struct |

**Returns**

| Name     | Type      | Description      |
| -------- | --------- | ---------------- |
| `<none>` | `bytes32` | The order's hash |

### fill

Fill an order

```solidity
function fill(Order memory order_, bytes memory callbackData_) external;
```

**Parameters**

| Name            | Type              | Description                                                                     |
| --------------- | ----------------- | ------------------------------------------------------------------------------- |
| `order_`        | [`Order`](#order) | The order struct (with signature)                                               |
| `callbackData_` | `bytes`           | The data to be passed to callback (may be optional depending on the order type) |

### wasFilled

Check if an order was filled

```solidity
function wasFilled(Order memory order_) external view returns (bool);
```

**Parameters**

| Name     | Type              | Description      |
| -------- | ----------------- | ---------------- |
| `order_` | [`Order`](#order) | The order struct |

**Returns**

| Name     | Type   | Description                            |
| -------- | ------ | -------------------------------------- |
| `<none>` | `bool` | `true` if the order was filled already |

## Events

### OrderFilled

```solidity
event OrderFilled(address indexed smartAccount, address indexed caller, bytes32 orderHash);
```

### FeeConfigUpdated

```solidity
event FeeConfigUpdated(uint256 feeBps, address collector);
```

## Errors

### InvalidSignature

```solidity
error InvalidSignature();
```

### OrderCancelled

```solidity
error OrderCancelled();
```

### OrderAlreadyFilled

```solidity
error OrderAlreadyFilled();
```

### OutsideFillWindow

```solidity
error OutsideFillWindow();
```

### IncentiveTransferFailed

```solidity
error IncentiveTransferFailed();
```

### WrongExecutor

```solidity
error WrongExecutor();
```

## Structs

### FeeConfig

```solidity
struct FeeConfig {
    // Fee bps to charge
    uint16 feeBps;
    // The fee collector
    address collector;
}
```

### Incentive

```solidity
struct Incentive {
    // The token to pay to the filler as incentive
    IERC20 token;
    // The amount to pay
    uint256 amount;
}
```

### Order

```solidity
struct Order {
    // Order's owner
    address smartAccount;
    // The contract authorized to execute this order
    address executor;
    // The period where the order is valid to be filled
    uint256 validFrom;
    uint256 validTo;
    // The incentive params
    Incentive incentive;
    // The custom data depending on specific order type
    bytes additionalData;
    // Avoids having duplicated hash for order with exact same parameters
    uint256 nonce;
    // The smart account's signature
    bytes signature;
}
```
