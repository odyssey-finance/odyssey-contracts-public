import {DeployFunction} from 'hardhat-deploy/types'
import {EULER_V2, deployTag} from '../../../helpers/deploy-config'
import {deploy} from '../../../helpers/deploy-helpers'
import {Address} from '../../../helpers/address'

const func: DeployFunction = async function () {
  await deploy({
    alias: EULER_V2,
    constructorArgs: [Address.Merkl.RewardDistributor],
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [EULER_V2, deployTag.COMPONENTS]
export default func
