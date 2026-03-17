import {DeployFunction} from 'hardhat-deploy/types'
import {Address} from '../../../../helpers/address'
import {
  SWAP_AGGREGATOR,
  AAVE_V3_FLASH_LOAN,
  BALANCER_FLASH_LOAN,
  FLASH_LOAN_ERC7579_EXECUTOR,
  deployTag,
} from '../../../../helpers/deploy-config'
import {deploy} from '../../../../helpers/deploy-helpers'
import {HardhatRuntimeEnvironment} from 'hardhat/types'

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {get} = hre.deployments

  const {address: aaveV3Address} = await deploy({
    alias: AAVE_V3_FLASH_LOAN,
    constructorArgs: [Address.Aave.V3.poolAddressProvider],
  })

  const {address: balancerAddress} = await deploy({
    alias: BALANCER_FLASH_LOAN,
    constructorArgs: [Address.Balancer.V3.vault],
  })

  const lenders = [
    {callbackSender: Address.Balancer.V3.vault, component: balancerAddress},
    {callbackSender: Address.Aave.V3.pool, component: aaveV3Address},
  ]

  const {address: swapAggregatorAddress} = await get(SWAP_AGGREGATOR)

  await deploy({
    alias: FLASH_LOAN_ERC7579_EXECUTOR,
    constructorArgs: [swapAggregatorAddress, lenders],
  })
}

func.dependencies = [SWAP_AGGREGATOR]
func.tags = [FLASH_LOAN_ERC7579_EXECUTOR, deployTag.EXECUTORS]
export default func
