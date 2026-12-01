import fs from 'fs'
import {HardhatRuntimeEnvironment, HttpNetworkConfig} from 'hardhat/types'
import chalk from 'chalk'
import SafeApiKit from '@safe-global/api-kit'
import Safe, {ContractNetworkConfig} from '@safe-global/protocol-kit'
import {MetaTransactionData, OperationType} from '@safe-global/types-kit'
import {Address} from './address'
import {impersonateAccount} from '../test/helpers'

export const MULTI_SIG_TXS_FILE = 'multisig.batch.tmp.json'

// Safe v1.4.1 contracts for chains that `@safe-global/safe-deployments` doesn't know about.
// All are canonical Safe deployments, verified on-chain.
const CONTRACT_NETWORKS: {[chainId: string]: ContractNetworkConfig} = {
  // Robinhood Chain. Note: `safeSingletonAddress` is SafeL2 because `SafeToL2Setup` switches
  // the singleton on any chain where `chainid != 1`.
  '4663': {
    safeSingletonAddress: '0x29fcB43b46531BcA003ddC8FCB67FFE91900C762',
    safeProxyFactoryAddress: '0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67',
    multiSendAddress: '0x38869bf66a61cF6bDB996A6aE40D5853Fd43B526',
    multiSendCallOnlyAddress: '0x9641d764fc13c8B624c04430C7356C1C7C8102e2',
    fallbackHandlerAddress: '0xfd0732Dc9E303f09fCEf3a7388Ad10A83459Ec99',
    signMessageLibAddress: '0xd53cd0aB83D845Ac265BE939c57F53AD838012c9',
    createCallAddress: '0x9b35Af71d77eaf8d7e40252370304687390A1A52',
    simulateTxAccessorAddress: '0x3d4BA2E0884aa488718476ca2FB8Efc291A46199',
  },
}

// Type returned by `hardhat-deploy`'s `catchUnknownSigner` function
type MultiSigTx = {
  from: string
  to?: string | undefined
  value?: string | undefined
  data?: string | undefined
}

const {log} = console

export const saveForSafeBatchExecution = async (rawTx: MultiSigTx): Promise<void> => {
  if (!fs.existsSync(MULTI_SIG_TXS_FILE)) {
    fs.closeSync(fs.openSync(MULTI_SIG_TXS_FILE, 'w'))
  }

  const file = fs.readFileSync(MULTI_SIG_TXS_FILE)

  const tx = prepareTx(rawTx)

  if (file.length == 0) {
    fs.writeFileSync(MULTI_SIG_TXS_FILE, JSON.stringify([tx]))
  } else {
    const current = JSON.parse(file.toString()) as MetaTransactionData[]

    const alreadyStored = current.find(
      (i: MetaTransactionData) => i.to == tx.to && i.data == tx.data && i.value == tx.value,
    )

    if (alreadyStored) {
      log(chalk.blue(`This multi-sig transaction is already saved in '${MULTI_SIG_TXS_FILE}'.`))
      return
    }

    const json = [...current, tx]
    fs.writeFileSync(MULTI_SIG_TXS_FILE, JSON.stringify(json))
  }

  log(chalk.blue(`Multi-sig transaction saved in '${MULTI_SIG_TXS_FILE}'.`))
}

export const executeBatchUsingSafe = async (hre: HardhatRuntimeEnvironment): Promise<void> => {
  if (!fs.existsSync(MULTI_SIG_TXS_FILE)) {
    return
  }

  const file = fs.readFileSync(MULTI_SIG_TXS_FILE)

  const transactions: MetaTransactionData[] = JSON.parse(file.toString())

  log(chalk.blue('Proposing multi-sig batch transaction...'))
  await proposeSafeTransaction(hre, transactions)

  fs.unlinkSync(MULTI_SIG_TXS_FILE)
}

// Parse `hardhat-deploy` tx to `Safe` tx
const prepareTx = ({to, data, value}: MultiSigTx): MetaTransactionData => {
  if (!to || !data) {
    throw Error('The `to` and `data` args can not be null')
  }

  return {to, data, value: value || '0'}
}

const proposeSafeTransaction = async (hre: HardhatRuntimeEnvironment, txs: MetaTransactionData[]) => {
  const chainId = BigInt(await hre.getChainId())
  const safeAddress = Address.GNOSIS_SAFE

  if (['hardhat', 'localhost'].includes(hre.network.name)) {
    for (const tx of txs) {
      const {to, data} = tx
      const w = await impersonateAccount(safeAddress)
      await w.sendTransaction({to, data})
    }
    log(chalk.blue('Because it is a test deployment, the transactions were executed by impersonated multi-sig.'))
  } else {
    const {deployer: delegateAddress} = await hre.getNamedAccounts()
    const chainName = (await hre.ethers.provider.getNetwork()).name

    const config = <HttpNetworkConfig>hre.config.networks[chainName]
    const provider = config.url
    const txServiceUrl = config.metadata ? (<{safeApi: string | undefined}>config.metadata).safeApi : undefined
    const apiKit = new SafeApiKit({chainId, txServiceUrl, apiKey: process.env.SAFE_API_KEY})

    const protocolKit = await Safe.init({
      provider: provider,
      signer: process.env.DEPLOYER_PRIVATE_KEY!, // Assumes that the deployer is also a delegate
      safeAddress,
      // Chains missing from `@safe-global/safe-deployments` need their contracts passed explicitly,
      // otherwise `Safe.init` fails with 'Invalid multiSend contract address'
      ...(CONTRACT_NETWORKS[chainId.toString()]
        ? {contractNetworks: {[chainId.toString()]: CONTRACT_NETWORKS[chainId.toString()]}}
        : {}),
    })

    const safeTransactionData: MetaTransactionData[] = txs.map((tx) => ({...tx, operation: OperationType.Call}))

    const safeTransaction = await protocolKit.createTransaction({
      transactions: safeTransactionData,
      onlyCalls: true,
    })

    const safeTxHash = await protocolKit.getTransactionHash(safeTransaction)
    const signature = await protocolKit.signHash(safeTxHash)

    await apiKit.proposeTransaction({
      safeAddress,
      safeTransactionData: safeTransaction.data,
      safeTxHash,
      senderAddress: delegateAddress,
      senderSignature: signature.data,
    })

    log(chalk.blue(`MultiSig tx '${safeTxHash}' was proposed.`))
    log(chalk.blue('Wait for tx to confirm (at least 2 confirmations is recommended).'))
    log(chalk.blue('After confirmation, you must run the deployment again.'))
    log(chalk.blue('That way the `hardhat-deploy` will be able to catch the changes and update `deployments/` files.'))
  }
}
