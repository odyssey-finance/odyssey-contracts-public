import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployFunction} from 'hardhat-deploy/types'
import {Address} from '../../../helpers/address'
import {
  SWAP_AGGREGATOR,
  POSITION_REGISTRY,
  TWO_PATHS_EXECUTOR,
  MULTIPLE_PATHS_EXECUTOR,
  deployTag,
} from '../../../helpers/deploy-config'
import {deploy, executeOrStoreTxIfMultisig} from '../../../helpers/deploy-helpers'
import {ethers} from 'hardhat'

const {SWAPPER, MATCHA_ALLOWANCE_HOLDER, LIFI_DIAMOND, PENDLE_ROUTER} = Address

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {deployments} = hre
  const {read, execute, get} = deployments

  const {address: twoPathsExecutorAddress} = await get(TWO_PATHS_EXECUTOR)
  const {address: multiplePathsExecutorAddress} = await get(MULTIPLE_PATHS_EXECUTOR)

  const constructorArgs = [
    SWAPPER,
    MATCHA_ALLOWANCE_HOLDER,
    LIFI_DIAMOND,
    PENDLE_ROUTER,
    twoPathsExecutorAddress,
    multiplePathsExecutorAddress,
    ethers.ZeroAddress,
  ]

  const deployed = await deploy({
    alias: SWAP_AGGREGATOR,
    constructorArgs,
  })

  const from = await read(POSITION_REGISTRY, 'owner')
  await executeOrStoreTxIfMultisig(hre, () =>
    execute(POSITION_REGISTRY, {from, log: true}, 'updateSwapAggregator', deployed.address),
  )

  await executeOrStoreTxIfMultisig(hre, () =>
    execute(TWO_PATHS_EXECUTOR, {from, log: true}, 'updateSwapAggregator', deployed.address),
  )

  await executeOrStoreTxIfMultisig(hre, () =>
    execute(MULTIPLE_PATHS_EXECUTOR, {from, log: true}, 'updateSwapAggregator', deployed.address),
  )
}

func.dependencies = [deployTag.CORE, TWO_PATHS_EXECUTOR, MULTIPLE_PATHS_EXECUTOR]
func.tags = [SWAP_AGGREGATOR, deployTag.COMPONENTS]
export default func
