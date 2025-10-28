import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployFunction} from 'hardhat-deploy/types'
import {deployAndConfigureStrategy} from '../../../helpers/deploy-helpers'
import {
  SWAP_AGGREGATOR,
  COMPOUND_V3,
  COMPOUND_V3_VESPER_STRATEGY,
  deployTag,
  VESPER,
  PERFORMANCE_FEE_POLICY_600_5_5,
  PERFORMANCE_FEE_POLICY_600_0_0,
} from '../../../helpers/deploy-config'

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {deployments} = hre
  const {get} = deployments

  const {address: compoundV3Address} = await get(COMPOUND_V3)
  const {address: vesperAddress} = await get(VESPER)
  const {address: swapAggregatorAddress} = await get(SWAP_AGGREGATOR)

  await deployAndConfigureStrategy({
    contractName: COMPOUND_V3_VESPER_STRATEGY,
    constructorArgs: [swapAggregatorAddress, compoundV3Address, vesperAddress],
    feePolicy: {currentAlias: PERFORMANCE_FEE_POLICY_600_5_5, newAlias: PERFORMANCE_FEE_POLICY_600_0_0},
  })
}

func.dependencies = [deployTag.CORE, deployTag.COMPONENTS, deployTag.FEE_POLICIES]
func.tags = [COMPOUND_V3_VESPER_STRATEGY, deployTag.STRATEGIES]
export default func
