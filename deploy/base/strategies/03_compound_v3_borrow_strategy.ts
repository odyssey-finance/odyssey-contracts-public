import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployFunction} from 'hardhat-deploy/types'
import {deployAndConfigureStrategy} from '../../../helpers/deploy-helpers'
import {
  COMPOUND_V3,
  COMPOUND_V3_BORROW_STRATEGY,
  deployTag,
  PERFORMANCE_FEE_POLICY_1000_0_0,
} from '../../../helpers/deploy-config'

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {deployments} = hre
  const {get} = deployments

  const {address: compoundV3Address} = await get(COMPOUND_V3)

  await deployAndConfigureStrategy({
    contractName: COMPOUND_V3_BORROW_STRATEGY,
    constructorArgs: [compoundV3Address],
    feePolicy: {currentAlias: PERFORMANCE_FEE_POLICY_1000_0_0},
  })
}

func.dependencies = [deployTag.CORE, deployTag.COMPONENTS, deployTag.FEE_POLICIES]
func.tags = [COMPOUND_V3_BORROW_STRATEGY, deployTag.STRATEGIES]
export default func
