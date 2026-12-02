import {DeployFunction} from 'hardhat-deploy/types'
import {MULTIPLE_PATHS_EXECUTOR} from '../../helpers/deploy-config'
import {deploy} from '../../helpers/deploy-helpers'

const func: DeployFunction = async function (hre) {
  const {owner} = await hre.getNamedAccounts()

  await deploy({
    alias: MULTIPLE_PATHS_EXECUTOR,
    constructorArgs: [owner],
  })
}

func.tags = [MULTIPLE_PATHS_EXECUTOR]
export default func
