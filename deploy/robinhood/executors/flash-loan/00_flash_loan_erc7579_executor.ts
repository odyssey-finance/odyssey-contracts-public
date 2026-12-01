import {DeployFunction} from 'hardhat-deploy/types'
import {Address} from '../../../../helpers/address'
import {
  SWAP_AGGREGATOR,
  MORPHO_FLASH_LOAN,
  FLASH_LOAN_ERC7579_EXECUTOR,
  deployTag,
} from '../../../../helpers/deploy-config'
import {deploy} from '../../../../helpers/deploy-helpers'
import {HardhatRuntimeEnvironment} from 'hardhat/types'

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {get} = hre.deployments

  // Note: Morpho is the only flash-loan source on this chain (no Aave V3, Balancer or UniswapV2)
  const {address: morphoFlashLoanAddress} = await deploy({
    alias: MORPHO_FLASH_LOAN,
    constructorArgs: [Address.MORPHO],
  })

  const lenders = [{callbackSender: Address.MORPHO, component: morphoFlashLoanAddress}]

  const {address: swapAggregatorAddress} = await get(SWAP_AGGREGATOR)

  await deploy({
    alias: FLASH_LOAN_ERC7579_EXECUTOR,
    constructorArgs: [swapAggregatorAddress, lenders],
  })
}

func.dependencies = [SWAP_AGGREGATOR]
func.tags = [FLASH_LOAN_ERC7579_EXECUTOR, deployTag.EXECUTORS]
export default func
