import {DeployFunction} from 'hardhat-deploy/types'
import Address from '../../../helpers/address'
import {SYNTH, deployTag} from '../../../helpers/deploy-config'
import {deploy} from '../../../helpers/deploy-helpers'

const {pool} = Address.optimism.Synth

const func: DeployFunction = async function () {
  await deploy({
    alias: SYNTH,
    constructorArgs: [pool],
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [SYNTH, deployTag.COMPONENTS]
export default func
