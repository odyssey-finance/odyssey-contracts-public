import {DeployFunction} from 'hardhat-deploy/types'
import {POSITION_REGISTRY, deployTag} from '../../helpers/deploy-config'
import {deployUpgradable} from '../../helpers/deploy-helpers'

const func: DeployFunction = async function (hre) {
  const {deployer: feeCollector, owner} = await hre.getNamedAccounts()

  await deployUpgradable({
    alias: POSITION_REGISTRY,
    initializeArgs: [owner, feeCollector],
  })
}

func.tags = [POSITION_REGISTRY, deployTag.CORE]
export default func
