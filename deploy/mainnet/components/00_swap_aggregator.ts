import {DeployFunction} from 'hardhat-deploy/types'
import {Address} from '../../../helpers/address'
import {SWAP_AGGREGATOR, deployTag} from '../../../helpers/deploy-config'
import {deploy} from '../../../helpers/deploy-helpers'

const {ONE_INCH, MATCHA_ALLOWANCE_HOLDER, swapper, LIFI_DIAMOND} = Address

const func: DeployFunction = async function () {
  const constructorArgs = [ONE_INCH, MATCHA_ALLOWANCE_HOLDER, swapper, LIFI_DIAMOND]
  await deploy({
    alias: SWAP_AGGREGATOR,
    constructorArgs,
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [SWAP_AGGREGATOR, deployTag.COMPONENTS]
export default func
