import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployFunction} from 'hardhat-deploy/types'
import {deployAndConfigureStrategy} from '../../../helpers/deploy-helpers'
import {
  LAYER_BANK,
  LAYER_BANK_BORROW_STRATEGY,
  deployTag,
  PROTOCOL_TIERED_FEE_POLICY_0_0,
} from '../../../helpers/deploy-config'

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {deployments} = hre
  const {get} = deployments

  const {address: layerBankAddress} = await get(LAYER_BANK)

  await deployAndConfigureStrategy({
    contractName: LAYER_BANK_BORROW_STRATEGY,
    constructorArgs: [layerBankAddress],
    feePolicy: {currentAlias: PROTOCOL_TIERED_FEE_POLICY_0_0},
  })
}

func.dependencies = [deployTag.CORE, deployTag.COMPONENTS, deployTag.FEE_POLICIES]
func.tags = [LAYER_BANK_BORROW_STRATEGY, deployTag.STRATEGIES]
export default func
