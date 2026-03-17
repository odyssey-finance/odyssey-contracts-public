import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployFunction} from 'hardhat-deploy/types'
import {deployAndConfigureStrategy} from '../../../helpers/deploy-helpers'
import {AJNA, AJNA_BORROW_STRATEGY, deployTag, PROTOCOL_TIERED_FEE_POLICY_0_0} from '../../../helpers/deploy-config'
import {Address} from '../../../helpers/address'

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {deployments} = hre
  const {get} = deployments

  const {address: ajnaAddress} = await get(AJNA)

  await deployAndConfigureStrategy({
    contractName: AJNA_BORROW_STRATEGY,
    constructorArgs: [ajnaAddress, Address.masterOracle],
    feePolicy: {currentAlias: PROTOCOL_TIERED_FEE_POLICY_0_0},
  })
}

func.dependencies = [deployTag.CORE, deployTag.COMPONENTS, deployTag.FEE_POLICIES]
func.tags = [AJNA_BORROW_STRATEGY, deployTag.STRATEGIES]
export default func
