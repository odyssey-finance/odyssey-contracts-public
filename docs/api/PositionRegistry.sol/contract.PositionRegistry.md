# PositionRegistry

Allow users to deploy new positions from a set of strategies

### deployPosition

Deploy new position

```solidity
function deployPosition(address owner_, uint256 strategyId_, uint256 salt_) external returns (address _position);
```

**Parameters**

| Name          | Type      | Description                                                                 |
| ------------- | --------- | --------------------------------------------------------------------------- |
| `owner_`      | `address` | The position's owner (i.e. smart account)                                   |
| `strategyId_` | `uint256` | The strategy's id                                                           |
| `salt_`       | `uint256` | The create2 salt (allows user to have many positions for the same strategy) |

### getPositionAddress

Get position's deterministic address

```solidity
function getPositionAddress(address owner_, uint256 strategyId_, uint256 salt_) public view returns (address);
```

**Parameters**

| Name          | Type      | Description                                                                 |
| ------------- | --------- | --------------------------------------------------------------------------- |
| `owner_`      | `address` | The position's owner (i.e. smart account)                                   |
| `strategyId_` | `uint256` | The strategy's id                                                           |
| `salt_`       | `uint256` | The create2 salt (allows user to have many positions for the same strategy) |

**Returns**

| Name     | Type      | Description                                       |
| -------- | --------- | ------------------------------------------------- |
| `<none>` | `address` | The deterministic address for the position params |

### feePolicyOf

Get the strategy's fee policy

```solidity
function feePolicyOf(uint256 strategyId_) external view returns (address);
```

**Parameters**

| Name          | Type      | Description       |
| ------------- | --------- | ----------------- |
| `strategyId_` | `uint256` | The strategy's id |

**Returns**

| Name     | Type      | Description               |
| -------- | --------- | ------------------------- |
| `<none>` | `address` | The fee policy's contract |

### implementationsOf

Get the strategy's implementation versions

```solidity
function implementationsOf(uint256 strategyId_) external view returns (address[] memory);
```

**Parameters**

| Name          | Type      | Description       |
| ------------- | --------- | ----------------- |
| `strategyId_` | `uint256` | The strategy's id |

**Returns**

| Name     | Type        | Description                                |
| -------- | ----------- | ------------------------------------------ |
| `<none>` | `address[]` | All the strategy's implementation versions |

### implementationOf

Get the strategy's latest implementation

```solidity
function implementationOf(uint256 strategyId_) public view returns (address);
```

**Parameters**

| Name          | Type      | Description       |
| ------------- | --------- | ----------------- |
| `strategyId_` | `uint256` | The strategy's id |

**Returns**

| Name     | Type      | Description                          |
| -------- | --------- | ------------------------------------ |
| `<none>` | `address` | The latest strategy's implementation |

### implementationIndexOf

Get the implementation's index

```solidity
function implementationIndexOf(uint256 strategyId_, address implementation_) external view returns (uint256 _index);
```

**Parameters**

| Name              | Type      | Description                          |
| ----------------- | --------- | ------------------------------------ |
| `strategyId_`     | `uint256` | The strategy's id                    |
| `implementation_` | `address` | A strategy's implementation contract |

**Returns**

| Name     | Type      | Description                                                                                   |
| -------- | --------- | --------------------------------------------------------------------------------------------- |
| `_index` | `uint256` | The implementation's versions array index (where `index == length - 1` is the latest version) |

### positionsOf

Get the positions of an account

_This function is gas-intensive and should be used off-chain only_

```solidity
function positionsOf(address account_) external view returns (address[] memory);
```

**Parameters**

| Name       | Type      | Description           |
| ---------- | --------- | --------------------- |
| `account_` | `address` | The position(s) owner |

**Returns**

| Name     | Type        | Description             |
| -------- | ----------- | ----------------------- |
| `<none>` | `address[]` | The account's positions |

### getPositions

Get all positions

_This function is gas-intensive and should be used off-chain only_

```solidity
function getPositions() external view returns (address[] memory);
```

**Returns**

| Name     | Type        | Description       |
| -------- | ----------- | ----------------- |
| `<none>` | `address[]` | All the positions |

### positionExists

Check if a position exists

```solidity
function positionExists(address position_) public view returns (bool);
```

**Returns**

| Name     | Type   | Description                               |
| -------- | ------ | ----------------------------------------- |
| `<none>` | `bool` | `true` if the address is a valid position |

### isStrategyActive

Check if a strategy is active

```solidity
function isStrategyActive(uint256 strategyId_) public view returns (bool);
```

**Parameters**

| Name          | Type      | Description       |
| ------------- | --------- | ----------------- |
| `strategyId_` | `uint256` | The strategy's id |

**Returns**

| Name     | Type   | Description                      |
| -------- | ------ | -------------------------------- |
| `<none>` | `bool` | `true` if the strategy is active |

### strategyExists

Check if a strategy exists

```solidity
function strategyExists(address implementation_, address feePolicy_) public view returns (bool);
```

**Parameters**

| Name              | Type      | Description                            |
| ----------------- | --------- | -------------------------------------- |
| `implementation_` | `address` | The strategy's implementation contract |
| `feePolicy_`      | `address` | The fee policy contract                |

**Returns**

| Name     | Type   | Description                                                   |
| -------- | ------ | ------------------------------------------------------------- |
| `<none>` | `bool` | `true` if there is a `implementation:feePolicy` strategy pair |

### getStrategyId

Get strategy's id

```solidity
function getStrategyId(address implementation_, address feePolicy_) external view returns (uint256);
```

**Parameters**

| Name              | Type      | Description                            |
| ----------------- | --------- | -------------------------------------- |
| `implementation_` | `address` | The strategy's implementation contract |
| `feePolicy_`      | `address` | The fee policy                         |

**Returns**

| Name     | Type      | Description       |
| -------- | --------- | ----------------- |
| `<none>` | `uint256` | The strategy's id |

### strategyExists

Check if a strategy exists

```solidity
function strategyExists(uint256 strategyId_) public view returns (bool);
```

**Parameters**

| Name          | Type      | Description       |
| ------------- | --------- | ----------------- |
| `strategyId_` | `uint256` | The strategy's id |

**Returns**

| Name     | Type   | Description                                      |
| -------- | ------ | ------------------------------------------------ |
| `<none>` | `bool` | `true` if the id corresponds to a valid strategy |

## Events

### StrategyAdded

Emitted when a strategy is added

```solidity
event StrategyAdded(uint256 indexed strategyId, address indexed implementation, address indexed feePolicy);
```

### PositionDeployed

Emitted when a position is deployed

```solidity
event PositionDeployed(address indexed owner, uint256 indexed strategyId, address indexed position);
```

### FeePolicyUpdated

Emitted when the strategy's fee policy is updated

```solidity
event FeePolicyUpdated(uint256 indexed strategyId, address newFeePolicy);
```

### ImplementationUpdated

Emitted when the strategy's implementation is updated

```solidity
event ImplementationUpdated(uint256 indexed strategyId, address newImplementation);
```

### IsActiveUpdated

Emitted when the strategy's active flag is updated

```solidity
event IsActiveUpdated(uint256 indexed strategyId, bool isActive);
```

### FeeCollectorUpdated

Emitted when the fee collector is updated

```solidity
event FeeCollectorUpdated(address indexed oldFeeCollector, address indexed newFeeCollector);
```

### PositionOwnerUpdated

Emitted when the position's owner is updated

```solidity
event PositionOwnerUpdated(address indexed position, address indexed oldOwner, address indexed newOwner);
```

## Errors

### AddressIsNull

```solidity
error AddressIsNull();
```

### StrategyAlreadyExists

```solidity
error StrategyAlreadyExists();
```

### StrategyDoesNotExist

```solidity
error StrategyDoesNotExist();
```

### StrategyIsNotActive

```solidity
error StrategyIsNotActive();
```

### SenderIsNotAValidPosition

```solidity
error SenderIsNotAValidPosition();
```

### PositionAlreadyCreated

```solidity
error PositionAlreadyCreated(address position);
```

### CouldNotSetNewOwner

```solidity
error CouldNotSetNewOwner();
```

### CouldNotUnsetCurrentOwner

```solidity
error CouldNotUnsetCurrentOwner();
```

### CouldNotAddNewPosition

```solidity
error CouldNotAddNewPosition();
```

### ImplementationAlreadyExists

```solidity
error ImplementationAlreadyExists(uint256 at);
```

### ImplementationDoesNotExist

```solidity
error ImplementationDoesNotExist();
```
