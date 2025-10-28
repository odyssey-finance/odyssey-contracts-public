import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployFunction} from 'hardhat-deploy/types'
import {deployAndConfigureStrategy} from '../../../helpers/deploy-helpers'
import {
  SWAP_AGGREGATOR,
  AAVE_V3,
  AAVE_V3_BORROW_STRATEGY,
  deployTag,
  PERFORMANCE_FEE_POLICY_1000_5_5,
  PERFORMANCE_FEE_POLICY_1000_0_0,
} from '../../../helpers/deploy-config'

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {deployments} = hre
  const {get} = deployments

  const {address: aaveV3Address} = await get(AAVE_V3)
  const {address: swapAggregatorAddress} = await get(SWAP_AGGREGATOR)

  await deployAndConfigureStrategy({
    contractName: AAVE_V3_BORROW_STRATEGY,
    constructorArgs: [swapAggregatorAddress, aaveV3Address],
    feePolicy: {currentAlias: PERFORMANCE_FEE_POLICY_1000_5_5, newAlias: PERFORMANCE_FEE_POLICY_1000_0_0},
  })
}

func.dependencies = [deployTag.CORE, deployTag.COMPONENTS, deployTag.FEE_POLICIES]
func.tags = [AAVE_V3_BORROW_STRATEGY, deployTag.STRATEGIES]
export default func
