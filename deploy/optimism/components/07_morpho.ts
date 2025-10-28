import {DeployFunction} from 'hardhat-deploy/types'
import {MORPHO, deployTag} from '../../../helpers/deploy-config'
import {deploy} from '../../../helpers/deploy-helpers'
import Address from '../../../helpers/address'

const func: DeployFunction = async function () {
  await deploy({
    alias: MORPHO,
    constructorArgs: [Address.optimism.MORPHO],
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [MORPHO, deployTag.COMPONENTS]
export default func
