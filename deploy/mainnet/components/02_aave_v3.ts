import {DeployFunction} from 'hardhat-deploy/types'
import {Address} from '../../../helpers/address'
import {AAVE_V3, deployTag} from '../../../helpers/deploy-config'
import {deploy} from '../../../helpers/deploy-helpers'

const {V3} = Address.Aave

const func: DeployFunction = async function () {
  const constructorArgs = [V3.poolAddressProvider]
  await deploy({
    alias: AAVE_V3,
    constructorArgs,
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [AAVE_V3, deployTag.COMPONENTS]
export default func
