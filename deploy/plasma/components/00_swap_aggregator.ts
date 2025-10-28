import {DeployFunction} from 'hardhat-deploy/types'
import {Address} from '../../../helpers/address'
import {SWAP_AGGREGATOR, deployTag} from '../../../helpers/deploy-config'
import {deploy} from '../../../helpers/deploy-helpers'
import {ethers} from 'hardhat'

const {SWAPPER, MATCHA_ALLOWANCE_HOLDER, LIFI_DIAMOND} = Address

const func: DeployFunction = async function () {
  const constructorArgs = [SWAPPER, MATCHA_ALLOWANCE_HOLDER, LIFI_DIAMOND, ethers.ZeroAddress]
  await deploy({
    alias: SWAP_AGGREGATOR,
    constructorArgs,
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [SWAP_AGGREGATOR, deployTag.COMPONENTS]
export default func
