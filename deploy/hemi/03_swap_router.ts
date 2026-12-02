import {DeployFunction} from 'hardhat-deploy/types'
import {SWAP_ROUTER} from '../../helpers/deploy-config'
import {deploy} from '../../helpers/deploy-helpers'

const func: DeployFunction = async function (hre) {
  const {owner} = await hre.getNamedAccounts()

  await deploy({
    alias: SWAP_ROUTER,
    constructorArgs: [owner],
  })
}

func.tags = [SWAP_ROUTER]
export default func
