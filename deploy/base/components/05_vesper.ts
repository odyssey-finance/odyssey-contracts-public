import {DeployFunction} from 'hardhat-deploy/types'
import {VESPER, deployTag} from '../../../helpers/deploy-config'
import {deploy} from '../../../helpers/deploy-helpers'

const func: DeployFunction = async function () {
  await deploy({
    alias: VESPER,
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [VESPER, deployTag.COMPONENTS]
export default func
