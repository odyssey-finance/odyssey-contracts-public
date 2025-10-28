# Deployment

## Create3

All the Odyssey deployments use `create3` in order to allow having same address for the same contract across different chains.

The salt we use for deployment is: `deployer + salt_prefix + contractName`.

`deployer`: The deployer is necessary to avoid replay attack, it means that we must use the same account for all deployments.
`salt_prefix`: It's a domain-like (for example: `finance.odyssey.`)

### Upgradable contracts

For contract with proxy, the deterministic address will be used to compute the proxy's address and implementations use default `create` deployment.

### Non upgradable contracts

For contracts like strategies and components, we have a `nonce` parameter to allow deployment of new versions (otherwise deployment will fail due to salt reuse).

For example: The `AaveV2` component contract changes, which requires new deployment for `AaveV2BorrowStrategy`, the `nonce` needs be increased to deployment to succeed.
