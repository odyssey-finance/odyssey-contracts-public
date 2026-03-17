import {DeployFunction} from 'hardhat-deploy/types'
import {Address} from '../../helpers/address'
import {LOOPR_FACTORY, POSITION_REGISTRY} from '../../helpers/deploy-config'
import {deploy} from '../../helpers/deploy-helpers'
import {HardhatRuntimeEnvironment} from 'hardhat/types'

const {KERNEL_FACTORY, KERNEL_ECDSA_VALIDATOR} = Address

const func: DeployFunction = async function (hre: HardhatRuntimeEnvironment) {
  const {address: positionRegistryAddress} = await hre.deployments.get(POSITION_REGISTRY)
  const constructorArgs = [KERNEL_FACTORY, KERNEL_ECDSA_VALIDATOR, positionRegistryAddress]
  await deploy({
    alias: LOOPR_FACTORY,
    constructorArgs,
  })
}

func.tags = [LOOPR_FACTORY]

export default func
