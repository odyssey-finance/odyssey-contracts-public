# Odyssey contracts

The contracts in this repo support some of the Odyssey features, namely smart farming across different DeFi protocols and advanced transactions like Limit Orders, Conditional Executions, Recurring Swaps and others.

## Documentation

Check tech documentation [here](docs/).

## Testing

Set `FORK_NODE_URL` and `FORK_BLOCK_NUMBER` parameters in `.env` file before running tests:

```sh
# unit and invariant tests
forge t

# integration tests
npx hardhat t
```

### Testing deployment

Set other parameters if necessary (See: [Deployment section](#deployment)).

```sh
# Spin up a local fork
./scripts/start-forked-node.sh

# Run deployment scripts against fork
./scripts/text-next-deployment-on-fork.sh
```

## Deployment

1. Set following parameters in `.env` file:

`MENMONIC`: The deployer HD wallet  
`DEPLOYER`: The HD wallet's address or index (uses index `0` by default)  
`OWNER`: The admin account address (.e.g Safe multi-sig)  
`<CHAIN>_NODE_URL`: E.g. `MAINNET_NODE_URL`, `OPTIMISM_NODE_URL`, and, etc  
`ETHERSCAN_API_KEY`: Etherscan API v2 key

2. Deploy

```sh
# Deploy contracts
npx hardhat deploy --network <chain>

# Verify contracts
npx hardhat verify --network <chain>

# Generate release file
npx hardhat create-release --release <version> --network <chain>
```
