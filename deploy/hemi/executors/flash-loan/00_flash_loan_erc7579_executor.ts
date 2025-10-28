import {DeployFunction} from 'hardhat-deploy/types'
import {Address} from '../../../../helpers/address'
import {
  SWAP_AGGREGATOR,
  UNISWAP_V2_FLASH_LOAN,
  FLASH_LOAN_ERC7579_EXECUTOR,
  deployTag,
} from '../../../../helpers/deploy-config'
import {deploy} from '../../../../helpers/deploy-helpers'
import {HardhatRuntimeEnvironment} from 'hardhat/types'

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {get} = hre.deployments

  const {address: sushiV2Address} = await deploy({
    alias: UNISWAP_V2_FLASH_LOAN,
    constructorArgs: [Address.SUSHISWAP_V2_ROUTER_ADDRESS, Address.USDCe],
  })

  // Note: This won't work because `callbackSender` is the pair.
  // See more: https://github.com/bloqpriv/odyssey-contracts/issues/367
  // We are adding it here because constructor will throw if `lenders` array is empty
  const lenders = [{callbackSender: Address.SUSHISWAP_V2_ROUTER_ADDRESS, component: sushiV2Address}]

  const {address: swapAggregatorAddress} = await get(SWAP_AGGREGATOR)

  await deploy({
    alias: FLASH_LOAN_ERC7579_EXECUTOR,
    constructorArgs: [swapAggregatorAddress, lenders],
  })
}

func.dependencies = [SWAP_AGGREGATOR]
func.tags = [FLASH_LOAN_ERC7579_EXECUTOR, deployTag.EXECUTORS]
export default func
