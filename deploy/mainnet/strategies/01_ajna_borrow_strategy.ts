import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployFunction} from 'hardhat-deploy/types'
import {deployAndConfigureStrategy} from '../../../helpers/deploy-helpers'
import {
  SWAP_AGGREGATOR,
  AJNA,
  AJNA_BORROW_STRATEGY,
  deployTag,
  PROTOCOL_TIERED_FEE_POLICY_5_5,
  PROTOCOL_TIERED_FEE_POLICY_0_0,
} from '../../../helpers/deploy-config'
import {Address} from '../../../helpers/address'

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {deployments} = hre
  const {get} = deployments

  const {address: ajnaAddress} = await get(AJNA)
  const {address: swapAggregatorAddress} = await get(SWAP_AGGREGATOR)

  await deployAndConfigureStrategy({
    contractName: AJNA_BORROW_STRATEGY,
    constructorArgs: [swapAggregatorAddress, ajnaAddress, Address.masterOracle],
    feePolicy: {currentAlias: PROTOCOL_TIERED_FEE_POLICY_5_5, newAlias: PROTOCOL_TIERED_FEE_POLICY_0_0},
  })
}

func.dependencies = [deployTag.CORE, deployTag.COMPONENTS, deployTag.FEE_POLICIES]
func.tags = [AJNA_BORROW_STRATEGY, deployTag.STRATEGIES]
export default func
