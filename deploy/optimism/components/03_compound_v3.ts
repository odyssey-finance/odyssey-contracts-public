import {DeployFunction} from 'hardhat-deploy/types'
import Address from '../../../helpers/address'
import {COMPOUND_V3, deployTag} from '../../../helpers/deploy-config'
import {deploy} from '../../../helpers/deploy-helpers'

const {rewards} = Address.optimism.Compound.V3

const func: DeployFunction = async function () {
  await deploy({
    alias: COMPOUND_V3,
    constructorArgs: [rewards],
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [COMPOUND_V3, deployTag.COMPONENTS]
export default func
