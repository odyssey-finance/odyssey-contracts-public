import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployFunction} from 'hardhat-deploy/types'
import {Address} from '../../../helpers/address'
import {SWAP_AGGREGATOR, POSITION_REGISTRY, deployTag} from '../../../helpers/deploy-config'
import {deploy, executeOrStoreTxIfMultisig} from '../../../helpers/deploy-helpers'
import {ethers} from 'hardhat'

const {SWAPPER} = Address

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {deployments} = hre
  const {read, execute} = deployments

  const constructorArgs = [
    SWAPPER,
    ethers.ZeroAddress,
    ethers.ZeroAddress,
    ethers.ZeroAddress,
    ethers.ZeroAddress,
    ethers.ZeroAddress,
    ethers.ZeroAddress,
  ]
  const deployed = await deploy({
    alias: SWAP_AGGREGATOR,
    constructorArgs,
  })

  const from = await read(POSITION_REGISTRY, 'owner')
  const txn = () => execute(POSITION_REGISTRY, {from, log: true}, 'updateSwapAggregator', deployed.address)
  await executeOrStoreTxIfMultisig(hre, txn)
}

func.dependencies = [deployTag.CORE]
func.tags = [SWAP_AGGREGATOR, deployTag.COMPONENTS]
export default func
