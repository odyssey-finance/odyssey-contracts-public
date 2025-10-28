import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployFunction} from 'hardhat-deploy/types'
import {deployAndConfigureStrategy} from '../../../helpers/deploy-helpers'
import {
  SWAP_AGGREGATOR,
  ERC4626,
  ERC4626_STRATEGY,
  PERFORMANCE_FEE_POLICY_1000_5_5,
  deployTag,
  PERFORMANCE_FEE_POLICY_1000_0_0,
} from '../../../helpers/deploy-config'

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {deployments} = hre
  const {get} = deployments

  const {address: erc4626Address} = await get(ERC4626)
  const {address: swapAggregatorAddress} = await get(SWAP_AGGREGATOR)

  await deployAndConfigureStrategy({
    contractName: ERC4626_STRATEGY,
    constructorArgs: [swapAggregatorAddress, erc4626Address],
    feePolicy: {currentAlias: PERFORMANCE_FEE_POLICY_1000_5_5, newAlias: PERFORMANCE_FEE_POLICY_1000_0_0},
  })
}

func.dependencies = [deployTag.CORE, deployTag.COMPONENTS, deployTag.FEE_POLICIES]
func.tags = [ERC4626_STRATEGY, deployTag.STRATEGIES]
export default func
