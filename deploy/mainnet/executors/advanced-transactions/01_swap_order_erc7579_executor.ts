import {DeployFunction} from 'hardhat-deploy/types'
import {SWAP_ORDER_ERC7579_EXECUTOR, deployTag} from '../../../../helpers/deploy-config'
import {Address} from '../../../../helpers/address'
import {deploy} from '../../../../helpers/deploy-helpers'

const func: DeployFunction = async function () {
  await deploy({
    alias: SWAP_ORDER_ERC7579_EXECUTOR,
    constructorArgs: [Address.GNOSIS_SAFE],
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [SWAP_ORDER_ERC7579_EXECUTOR, deployTag.EXECUTORS]
export default func
