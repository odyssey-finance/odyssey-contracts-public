import {DeployFunction} from 'hardhat-deploy/types'
import {AJNA, deployTag} from '../../../helpers/deploy-config'
import {deploy} from '../../../helpers/deploy-helpers'

const func: DeployFunction = async function () {
  await deploy({
    alias: AJNA,
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [AJNA, deployTag.COMPONENTS]
export default func
