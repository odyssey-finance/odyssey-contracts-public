import {DeployFunction} from 'hardhat-deploy/types'
import {LAYER_BANK, deployTag} from '../../../helpers/deploy-config'
import {deploy} from '../../../helpers/deploy-helpers'
import Address from '../../../helpers/address'

const func: DeployFunction = async function () {
  await deploy({
    alias: LAYER_BANK,
    constructorArgs: [Address.hemi.WETH, Address.hemi.LayerBank.CORE],
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [LAYER_BANK, deployTag.COMPONENTS]
export default func
