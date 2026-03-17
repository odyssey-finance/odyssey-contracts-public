import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployFunction} from 'hardhat-deploy/types'
import {deployAndConfigureStrategy} from '../../../helpers/deploy-helpers'
import {MORPHO, MORPHO_STRATEGY, deployTag, PROTOCOL_TIERED_FEE_POLICY_0_0} from '../../../helpers/deploy-config'

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {deployments} = hre
  const {get} = deployments

  const {address: componentAddress} = await get(MORPHO)

  await deployAndConfigureStrategy({
    contractName: MORPHO_STRATEGY,
    constructorArgs: [componentAddress],
    feePolicy: {currentAlias: PROTOCOL_TIERED_FEE_POLICY_0_0},
  })
}

func.dependencies = [deployTag.CORE, deployTag.COMPONENTS, deployTag.FEE_POLICIES]
func.tags = [MORPHO_STRATEGY, deployTag.STRATEGIES]
export default func
