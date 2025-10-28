import {DeployFunction} from 'hardhat-deploy/types'
import {ERC4626, deployTag} from '../../../helpers/deploy-config'
import {deploy} from '../../../helpers/deploy-helpers'

const func: DeployFunction = async function () {
  await deploy({
    contract: 'src/components/ERC4626.sol:ERC4626', // Address naming conflicts with OZ contract
    alias: ERC4626,
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [ERC4626, deployTag.COMPONENTS]
export default func
