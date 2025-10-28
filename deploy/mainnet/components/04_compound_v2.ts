import {DeployFunction} from 'hardhat-deploy/types'
import {Address} from '../../../helpers/address'
import {COMPOUND_V2, deployTag} from '../../../helpers/deploy-config'
import {deploy} from '../../../helpers/deploy-helpers'

const {WETH} = Address

const func: DeployFunction = async function () {
  await deploy({
    alias: COMPOUND_V2,
    constructorArgs: [WETH],
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [COMPOUND_V2, deployTag.COMPONENTS]
export default func
