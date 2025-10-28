/* eslint-disable @typescript-eslint/no-explicit-any */
import hre from 'hardhat'
import chalk from 'chalk'
import {CREATE3_SALT_PREFIX, POSITION_REGISTRY, Nonces} from './deploy-config'
import {deploy3} from './deploy3'
import {saveForSafeBatchExecution} from './safe'
import {HardhatRuntimeEnvironment} from 'hardhat/types'

// Minimalist deploy function
export const deploy = async ({
  alias,
  constructorArgs,
  contract,
}: {
  alias: string
  constructorArgs?: any[]
  contract?: string
}) => {
  const nonce = Nonces[alias]

  if (!nonce) {
    throw new Error(`Nonce for alias ${alias} is not defined in Nonces.`)
  }

  return await deploy3(hre, {
    contract,
    alias,
    constructorArgs,
    create3: {salt: `${CREATE3_SALT_PREFIX}.${alias}V${nonce}`, permissioned: true},
  })
}

// Minimalist deploy function for upgradable contracts
export const deployUpgradable = async ({
  alias,
  contract,
  initializeArgs,
}: {
  alias: string
  contract?: string
  initializeArgs?: any[]
}) => {
  return await deploy3(hre, {
    alias,
    proxy: {
      initializeArgs,
      implementationName: contract,
    },
    create3: {salt: `${CREATE3_SALT_PREFIX}.${alias}`, permissioned: true},
  })
}

/**
 * Deploy strategy and add, if needed, in pool registry.
 * @param contractName Name of strategy contract
 * @param modules Array of module addresses. Order is important as array args will be passed as constructor args.
 * @param feePolicy Address of fee policy to use
 */
export const deployAndConfigureStrategy = async ({
  contractName,
  constructorArgs,
  feePolicy,
}: {
  contractName: string
  constructorArgs: string[]
  feePolicy: {
    // The `currentAlias` must reflect the policy is set on-chain. This is required for discovering strategy's id.
    currentAlias: string
    // Use `newAlias` to upgrade the policy. It's optional.
    newAlias?: string
  }
  contracts?: {masterOracleAddress: string}
}) => {
  const {deployments} = hre
  const {get, read, getOrNull, execute} = deployments
  const from = await read(POSITION_REGISTRY, 'owner')

  const currentImplAddress = (await getOrNull(contractName))?.address
  const currentFeePolicyAddress = (await get(feePolicy.currentAlias)).address
  const newFeePolicyAddress = (await getOrNull(feePolicy?.newAlias || ''))?.address

  const {address: implAddress} = await deploy({
    alias: contractName,
    constructorArgs,
  })

  const shouldAddStrategy = currentImplAddress == null
  const shouldUpdateFeePolicy = newFeePolicyAddress && currentFeePolicyAddress != newFeePolicyAddress
  const shouldUpdateImplementation = implAddress != currentImplAddress

  if (shouldAddStrategy) {
    const txn = () => execute(POSITION_REGISTRY, {from, log: true}, 'addStrategy', implAddress, currentFeePolicyAddress)
    await executeOrStoreTxIfMultisig(hre, txn)
    return
  }

  const strategyId = await read(
    POSITION_REGISTRY,
    'getStrategyId',
    currentImplAddress || implAddress,
    currentFeePolicyAddress,
  )

  if (strategyId == 0) {
    throw Error(
      `Couldn't find the strategyId, please check if the 'feePolicy.currentAlias' parameter matches with what's setup on-chain`,
    )
  }

  if (shouldUpdateFeePolicy) {
    const txn = () => execute(POSITION_REGISTRY, {from, log: true}, 'updateFeePolicy', strategyId, newFeePolicyAddress)
    await executeOrStoreTxIfMultisig(hre, txn)
  }

  if (shouldUpdateImplementation) {
    const txn = () => execute(POSITION_REGISTRY, {from, log: true}, 'updateImplementation', strategyId, implAddress)
    await executeOrStoreTxIfMultisig(hre, txn)
  }
}

export const executeOrStoreTxIfMultisig = async (
  hre: HardhatRuntimeEnvironment,
  executeFunction: () => Promise<any>,
): Promise<void> => {
  const {deployments} = hre
  const {catchUnknownSigner} = deployments

  const multisigTx = await catchUnknownSigner(executeFunction, {log: true})

  if (multisigTx) {
    console.log(
      chalk.yellow('Note: Current wallet cannot execute transaction. It will be executed by safe later in the flow.'),
    )
    await saveForSafeBatchExecution(multisigTx)
  }
}
