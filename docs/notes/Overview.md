# Overview

## Definitions

**Operation:** All components of ERC-4337 revolve around a pseudo-transaction object called a `UserOperation` which is used to execute actions through a smart contract account.  
**EntryPoint:** This contract verifies and executes the bundles of UserOperations sent to it.
**Strategy:** A yield routing that will be used by a position.
**Position:** A proxy contract that implements a strategy and has it own custom parameters (i.e., tokens to be used).

## Flow

The ERC-4337 unlocks the possibility of have many operation as needed bundled in the same atomic transaction. The diagram below show a generic flow which different paths can take place depending on the state of the contracts when user is interacting with them.

![image](BaseFlow.png)

### Example 1 - first interaction with Odyssey

A newcomer user possibly won't have a SW and surely won't have any position deployed.  
We can do all this in the same transaction, here are the operations we need to bundle together in order to achieve this:

```
// pre-condition
token.approve(SW, amount) // SW's deterministic address

// building user operations
op1 := SmartWalletFactory.createAccount() // deploys the SW contract
op2 := token.transferFrom(EOA, position, amount) // position's deterministic address
op3 := positionRegistry.createPosition()
op4 := position.open()

// executing ops
entryPoint.handleOps([op1, op2, op3, op4])
```

### Example 1 - first interaction with Odyssey (without approval)

From UX perspective, is better if the user use the SW as an actual wallet by holding some funds in it instead of use it only as an call executor. This example shows how to build operations assuming that Sw has enough funds.

```
// pre-condition
token.transfer(SW, amount * 10) // SW's deterministic address

// building user operations
op1 := SmartWalletFactory.createAccount() // deploys the SW contract
op2 := token.transfer(position, amount) // position's deterministic address
op3 := positionRegistry.createPosition()
op4 := position.open()

// executing ops
entryPoint.handleOps([op1, op2, op3, op4])
```

### Example 3 - pushing more tokens to an already existent position

Let's say after a while the user want's to push more token to his position. There is no need to deploy any more contracts.

```
// pre-condition
// SW has enough funds already

// building user operations
op1 := position.push(amount)

// executing ops
entryPoint.handleOps([op1])
```

## Position lifecycle

A position has two possible states `Open` and `Closed`. The `Open` state means that the position has assets allocated to its strategy. When user wants to withdraw all funds and terminate the position, he closes it.
A `Closed` position is a blank position without any setup nor assets.
Just after a position creation, its state is `Closed`.
This lifecycle allows position's reutilization. For example:

Alice creates a `CompoundV3Vesper` position and opens it setting collateral as `DAI` and borrow token as `USDC`.
After this position is closed, she can open again but using, for example, collateral as `WETH` and borrow token as `WBTC`, no need to deploy another position's contract for the same strategy. Each position contract may have many positions (one at a time).

## Features

![image](features.png)

The features are the functions that the user calls to interact with the position. The base features are:

- **open:** initializes the position by settings its params (i.e., tokens) and pushes the initial amount.
- **push:** deploys assets by follows the strategy's yield routing (e.g., CompoundVesper position:
  deposit asset to compound, borrow from compound, and deposit borrowed tokens to vesper)
- **pull:** push's inverse operation (e.g., CompoundVesper position: withdraw borrowed tokens from vesper repay to compound, and withdraw assets from compound)
- **close:** terminates the position by pulling all assets and clears the position's params
- **claim** claim any reward the position might have and allocate the amount

These base features are implemented for all strategies; apart from that, each strategy may provide custom features depending on its purpose. For example, the `SynthLeverage` strategy has:

- **repay:** repay debt using synthetic tokens amount in
- **deposit:** deposit more collateral
- **withdraw:** withdraw collateral
- etc

## Transfers

- **transfer in:** The features assume that any amount needed by it is already being hold by the position. This means that, for the most cases, the required amount must be sent to the position beforehand. We can also do "zap-in" operations by bundling it.
- **transfer out:** The user has to call the `transferOut` function to withdraw tokens from the position. When the position is `Open` it's only allowed to transfer out the `asset` token (other tokens can be allowed depending on the strategy's requirements), after the position is `Closed` user can transfer any token the position may held. The `transferOut` function allows "zap-out" operations.

#### Example 1 (Zap in)

```
op1 := token.approve(swapper, amount) // SW approves swapper
op2 := swapper.swap({ tokenIn: token, tokenOut: asset, amountIn: amount, receiver: position }) // swap and send amount out to the position
op3 := position.open({ amountIn: UINT256_MAX, ... }) // pulls the swap's amount out

```

Note: The features usually accept the `UINT256_MAX` constant as a way to use all current balance of the token. This helps because of the amount out of swap can't be precisely predicted beforehand.

### Example 2 (Zap out)

```
op1 := position.close() // pulls allocated assets
op2 := position.transferOut({ tokenOut: asset, amountOut: UINT256_MAX, zapTokenOut: token })
```

Note: All the `asset`'s balance will be swapped for `token` and sent to the SW.
