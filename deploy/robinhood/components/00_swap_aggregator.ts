import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployFunction} from 'hardhat-deploy/types'
import {Address} from '../../../helpers/address'
import {SWAP_AGGREGATOR, POSITION_REGISTRY, deployTag} from '../../../helpers/deploy-config'
import {deploy, executeOrStoreTxIfMultisig} from '../../../helpers/deploy-helpers'
import {ethers} from 'hardhat'

const {ONE_INCH, MATCHA_ALLOWANCE_HOLDER, LIFI_DIAMOND} = Address

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {deployments} = hre
  const {read, execute} = deployments

  // Note: no Vesper `Swapper` or Pendle on this chain, and the Universal Router deployment is
  // misconfigured (mainnet params), so LI.FI takes slot 2 - it is the only venue with a proven
  // USDG<->USDe route.
  const constructorArgs = [
    ONE_INCH,
    MATCHA_ALLOWANCE_HOLDER,
    LIFI_DIAMOND,
    ethers.ZeroAddress,
    ethers.ZeroAddress,
    ethers.ZeroAddress,
    ethers.ZeroAddress,
  ]
  const deployed = await deploy({
    alias: SWAP_AGGREGATOR,
    constructorArgs,
  })

  // Skip if already set, otherwise every re-run queues a redundant multi-sig tx
  const current = await read(POSITION_REGISTRY, 'swapAggregator')
  if (current.toLowerCase() === deployed.address.toLowerCase()) return

  const from = await read(POSITION_REGISTRY, 'owner')
  const txn = () => execute(POSITION_REGISTRY, {from, log: true}, 'updateSwapAggregator', deployed.address)
  await executeOrStoreTxIfMultisig(hre, txn)
}

func.dependencies = [deployTag.CORE]
func.tags = [SWAP_AGGREGATOR, deployTag.COMPONENTS]
export default func
