# Strategy

## Functions

### open

Open feature

```solidity
function open(bytes memory positionParams_, bytes memory pushParams_) external override onlyOwner;
```

**Parameters**

| Name              | Type    | Description                                                                                                                                                                                                                                                                                                                                |
| ----------------- | ------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `positionParams_` | `bytes` | The positions' params (i.e., collateral asset and target protocol config). The `positionParams_` is encoded by `abi.encode(_genericParams, _customParams)` where `_genericParams` is `abi.encode(collateral)`, and `_customParams` is protocol-related encoded params (See: `_setCustomParams` from the target strategy's implementation). |
| `pushParams_`     | `bytes` | The push feature's params The `pushParams_` is protocol-related encoded params (See: `_push` from the target strategy's implementation).                                                                                                                                                                                                   |

### close

Close feature
This feature will claim any pending rewards, pull assets from yield routing, and, unset position's parameters.
Any pending fees will be collected during the closure process.

_It must pull all (or almost all) assets, otherwise it'll revert if the remaining value is > $1 worth_

```solidity
function close(bytes memory claimParams_, bytes memory pullParams_, bytes memory withdrawParams_)
    public
    override
    onlyOwner;
```

**Parameters**

| Name              | Type    | Description                                                                                                                                                                             |
| ----------------- | ------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `claimParams_`    | `bytes` | The claim's params The `claimParams_` is protocol-related encoded params (See: `_claimAllAndAllocate` from the target strategy's implementation).                                       |
| `pullParams_`     | `bytes` | The pull feature's params The `pullParams_` is protocol-related encoded params (See: `_pull` from the target strategy's implementation).                                                |
| `withdrawParams_` | `bytes` | To be used when the strategy requires (e.g. slippage param) The `withdrawParams_` is protocol-related encoded params (See: `_withdrawAsset` from the target strategy's implementation). |

### close

Close feature
This feature will claim any pending rewards, pull assets from yield routing, and, unset position's parameters.
Any pending fees will be collected during the closure process.

_It must pull all (or almost all) assets, otherwise it'll revert if the remaining value is > $1 worth_

```solidity
function close(bytes memory claimParams_, bytes memory pullParams_) external override onlyOwner;
```

**Parameters**

| Name           | Type    | Description                                                                                                                                       |
| -------------- | ------- | ------------------------------------------------------------------------------------------------------------------------------------------------- |
| `claimParams_` | `bytes` | The claim's params The `claimParams_` is protocol-related encoded params (See: `_claimAllAndAllocate` from the target strategy's implementation). |
| `pullParams_`  | `bytes` | The pull feature's params The `pullParams_` is protocol-related encoded params (See: `_pull` from the target strategy's implementation).          |

### claim

Claim feature

```solidity
function claim(bytes memory params_) external override onlyOwner returns (uint256 _claimed);
```

**Parameters**

| Name      | Type    | Description                                                                                                                                    |
| --------- | ------- | ---------------------------------------------------------------------------------------------------------------------------------------------- |
| `params_` | `bytes` | The claim parameters The `params_` is protocol-related encoded params (See: `_claimAllAndAllocate` from the target strategy's implementation). |

### swapAndAllocate

Swap and allocate feature This feature will swap tokens for `asset` and allocate resulting amount. It can be useful when there is non productive tokens sitting in the position.

```solidity
function swapAndAllocate(SwapParams[] memory swapParams_, bytes memory depositParams_) external isFeature;
```

**Parameters**

| Name             | Type                                                                                           | Description                                                                                                                                                 |
| ---------------- | ---------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `swapParams_`    | [SwapParams[]](/docs/api/components//SwapAggregator.sol/contract.SwapAggregator.md#swapparams) | The swap params                                                                                                                                             |
| `depositParams_` | `bytes`                                                                                        | The extra deposit params (if any) The `depositParams_` is protocol-related encoded params (See: `_depositAsset` from the target strategy's implementation). |

### push

Push feature This function will allocate the `asset` tokens following the strategy's yield routing

```solidity
function push(bytes memory params_) external override isFeature;
```

**Parameters**

| Name      | Type    | Description                                                                                                                          |
| --------- | ------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| `params_` | `bytes` | The push feature's params The `params_` is protocol-related encoded params (See: `_push` from the target strategy's implementation). |

### pull

Pull feature This function will deallocate assets from target protocol. It's the inversion operation of `push`.

```solidity
function pull(bytes memory params_) external override isFeature;
```

**Parameters**

| Name      | Type    | Description                                                                                                                          |
| --------- | ------- | ------------------------------------------------------------------------------------------------------------------------------------ |
| `params_` | `bytes` | The pull feature's params The `params_` is protocol-related encoded params (See: `_pull` from the target strategy's implementation). |

### totalAllocated

Get the net amount of `asset` allocated to the strategy

```solidity
function totalAllocated() public view returns (uint256 _assets);
```

**Returns**

| Name      | Type      | Description       |
| --------- | --------- | ----------------- |
| `_assets` | `uint256` | The assets amount |

### pricePerShare

Get price per share
This function is used to calculate the strategy's performance over time.
Position's shares are internal values used for accounting purposes only.

```solidity
function pricePerShare() external view returns (uint256 _pricePerShare);
```

**Returns**

| Name             | Type      | Description                                   |
| ---------------- | --------- | --------------------------------------------- |
| `_pricePerShare` | `uint256` | The `asset` amount represented for each share |

### transferOut

Transfer tokens out (with zap-out support)

```solidity
function transferOut(IERC20 token_, address to_, uint256 amountOut_, SwapParams memory zapOut_) external onlyOwner;
```

**Parameters**

| Name         | Type                                                                                         | Description                                                                     |
| ------------ | -------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------- |
| `token_`     | `IERC20`                                                                                     | The token to transfer                                                           |
| `to_`        | `address`                                                                                    | The transfer beneficiary                                                        |
| `amountOut_` | `uint256`                                                                                    | The amount to transfer (Use `MAX_UINT256` value to transfer the maximum amount) |
| `zapOut_`    | [SwapParams](/docs/api/components//SwapAggregator.sol/contract.SwapAggregator.md#swapparams) | The zap-out swap operation                                                      |

### transferOut

Transfer tokens out to the owner (with zap-out support)

```solidity
function transferOut(IERC20 token_, uint256 amountOut_, SwapParams memory zapOut_) external onlyOwner;
```

**Parameters**

| Name         | Type                                                                                         | Description                                                                     |
| ------------ | -------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------- |
| `token_`     | `IERC20`                                                                                     | The token to transfer                                                           |
| `amountOut_` | `uint256`                                                                                    | The amount to transfer (Use `MAX_UINT256` value to transfer the maximum amount) |
| `zapOut_`    | [SwapParams](/docs/api/components//SwapAggregator.sol/contract.SwapAggregator.md#swapparams) | The zap-out swap operation                                                      |

### transferOut

Transfer tokens out to the owner

```solidity
function transferOut(IERC20 token_, uint256 amountOut_) external onlyOwner;
```

**Parameters**

| Name         | Type      | Description                                                                     |
| ------------ | --------- | ------------------------------------------------------------------------------- |
| `token_`     | `IERC20`  | The token to transfer                                                           |
| `amountOut_` | `uint256` | The amount to transfer (Use `MAX_UINT256` value to transfer the maximum amount) |

### getUpdatedPendingFees

Get updated pending fee
This function returns stored pending fees amount plus accrued fee since latest snapshot (if the fee policy is time-based)

```solidity
function getUpdatedPendingFees() public view returns (uint256);
```

**Returns**

| Name     | Type      | Description                     |
| -------- | --------- | ------------------------------- |
| `<none>` | `uint256` | The updated pending fees amount |

### updateSnapshot

Update snapshot
This function avoid having outdated fees to collect for a dormant position.
Because of pending fee value are usually directly proportional to the total allocated, and assume some volatility condition,
the caller may advantageously call this function (between features executions) to store more or less fees.
To avoid this kind of behavior, this function can only be called after a cooldown period since the latest snapshot.

```solidity
function updateSnapshot() external;
```

### collectPendingFees

Collect pending fees
If the position hasn't enough assets balance, remaining amount will be withdrawn from the strategy

```solidity
function collectPendingFees(bytes memory withdrawParams_) public onlyIfCanCollectFees;
```

**Parameters**

| Name              | Type    | Description                                                                                                                                                                              |
| ----------------- | ------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `withdrawParams_` | `bytes` | To be used when the strategy requires (e.g., slippage param) The `withdrawParams_` is protocol-related encoded params (See: `_withdrawAsset` from the target strategy's implementation). |

### upgrade

Upgrade strategy with the latest implementation (if any)

```solidity
function upgrade() external onlyOwner;
```

### isOutdated

Check if there is a newer implementation for the strategy

```solidity
function isOutdated() external view returns (bool);
```

### updateFeePolicy

Update the fee policy with the latest version (if any)

```solidity
function updateFeePolicy() external onlyOwner;
```

### isOpen

Check if the position is open

```solidity
function isOpen() public view returns (bool);
```

**Returns**

| Name     | Type   | Description                    |
| -------- | ------ | ------------------------------ |
| `<none>` | `bool` | `true` if the position is open |

### positionRegistry

Get position registry

```solidity
function positionRegistry() public view returns (IPositionRegistry);
```

**Returns**

| Name     | Type                | Description                            |
| -------- | ------------------- | -------------------------------------- |
| `<none>` | `IPositionRegistry` | The position registry contract address |

### feePolicy

Get stored fee policy

```solidity
function feePolicy() public view returns (IFeePolicy);
```

**Returns**

| Name     | Type         | Description                     |
| -------- | ------------ | ------------------------------- |
| `<none>` | `IFeePolicy` | The fee policy contract address |

### strategyId

Get strategy's id

```solidity
function strategyId() public view returns (uint256);
```

**Returns**

| Name     | Type      | Description     |
| -------- | --------- | --------------- |
| `<none>` | `uint256` | The strategy id |

### asset

Get asset token

```solidity
function asset() public view override returns (IERC20);
```

**Returns**

| Name     | Type     | Description             |
| -------- | -------- | ----------------------- |
| `<none>` | `IERC20` | The asset token address |

### pendingFees

Get pending fees from the latest snapshot

```solidity
function pendingFees() public view returns (uint256);
```

**Returns**

| Name     | Type      | Description      |
| -------- | --------- | ---------------- |
| `<none>` | `uint256` | The pending fees |

### totalShares

Get total shares

```solidity
function totalShares() external view returns (uint256);
```

**Returns**

| Name     | Type      | Description             |
| -------- | --------- | ----------------------- |
| `<none>` | `uint256` | The total shares amount |

### latest

Get total allocated amount from the latest snapshot

```solidity
function latest() external view returns (uint256 _latestTotalAllocated, uint256 _latestTimestamp);
```

**Returns**

| Name                    | Type      | Description                          |
| ----------------------- | --------- | ------------------------------------ |
| `_latestTotalAllocated` | `uint256` | The latest total allocated stored    |
| `_latestTimestamp`      | `uint256` | The timestamp of the latest snapshot |

## Events

### FeatureCalled

Emitted when a feature is called

```solidity
event FeatureCalled(uint256 allocatedBefore, uint256 allocatedAfter);
```

### PositionOpened

Emitted when a position is opened

```solidity
event PositionOpened(IERC20 indexed asset, uint256 pushed);
```

### PositionClosed

Emitted when a position is closed

```solidity
event PositionClosed(IERC20 indexed asset, uint256 pulled);
```

### RewardsClaimed

Emitted when rewards are claimed

```solidity
event RewardsClaimed(IERC20 indexed asset, uint256 claimed);
```

### SnapshotUpdated

Emitted when a snapshot is taken

```solidity
event SnapshotUpdated(address indexed sender, uint256 timestamp, uint256 pendingFees, uint256 totalAllocated);
```

### FeesCollected

Emitted when fees are collected

```solidity
event FeesCollected(address indexed sender, IERC20 indexed asset, uint256 collected);
```

### FeePolicyUpdated

Emitted when the fee policy is updated

```solidity
event FeePolicyUpdated(IFeePolicy indexed oldFeePolicy, IFeePolicy indexed newFeePolicy);
```

## Errors

### PositionIsClosed

```solidity
error PositionIsClosed();
```

### PositionIsOpen

```solidity
error PositionIsOpen();
```

### InvalidStrategyId

```solidity
error InvalidStrategyId();
```

### AddressIsNull

```solidity
error AddressIsNull();
```

### AmountIsZero

```solidity
error AmountIsZero();
```

### DustTooHigh

```solidity
error DustTooHigh();
```

### TokenCanNotBeTransferred

```solidity
error TokenCanNotBeTransferred();
```

### AmountGreaterThanMax

```solidity
error AmountGreaterThanMax();
```

### TooEarlyToUpdateSnapshot

```solidity
error TooEarlyToUpdateSnapshot();
```

### SlippageTooHigh

```solidity
error SlippageTooHigh();
```

### NewOwnerIsSameAsCurrent

```solidity
error NewOwnerIsSameAsCurrent();
```

### ZapIsNotSupportedForETH

```solidity
error ZapIsNotSupportedForETH();
```

### SenderCanNotCollectFee

```solidity
error SenderCanNotCollectFee();
```

### InvalidSwapParams

```solidity
error InvalidSwapParams();
```

### SenderIsNotSelf

```solidity
error SenderIsNotSelf();
```

### ImplementationIsUpToDate

```solidity
error ImplementationIsUpToDate();
```
