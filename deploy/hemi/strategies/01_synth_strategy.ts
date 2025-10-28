import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployFunction} from 'hardhat-deploy/types'
import {deployAndConfigureStrategy} from '../../../helpers/deploy-helpers'
import {
  SWAP_AGGREGATOR,
  SYNTH,
  SYNTH_STRATEGY,
  PROTOCOL_TIERED_FEE_POLICY_5_5,
  deployTag,
  PROTOCOL_TIERED_FEE_POLICY_0_0,
} from '../../../helpers/deploy-config'

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {deployments} = hre
  const {get} = deployments

  const {address: synthAddress} = await get(SYNTH)
  const {address: swapAggregatorAddress} = await get(SWAP_AGGREGATOR)

  await deployAndConfigureStrategy({
    contractName: SYNTH_STRATEGY,
    constructorArgs: [swapAggregatorAddress, synthAddress],
    feePolicy: {currentAlias: PROTOCOL_TIERED_FEE_POLICY_5_5, newAlias: PROTOCOL_TIERED_FEE_POLICY_0_0},
  })
}

func.dependencies = [deployTag.CORE, deployTag.COMPONENTS, deployTag.FEE_POLICIES]
func.tags = [SYNTH_STRATEGY, deployTag.STRATEGIES]
export default func
