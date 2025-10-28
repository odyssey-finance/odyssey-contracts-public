import {DeployFunction} from 'hardhat-deploy/types'
import {CALL_ORDER_ERC7579_EXECUTOR, deployTag} from '../../../../helpers/deploy-config'
import {deploy} from '../../../../helpers/deploy-helpers'
import {Address} from '../../../../helpers/address'

const func: DeployFunction = async function () {
  await deploy({
    alias: CALL_ORDER_ERC7579_EXECUTOR,
    constructorArgs: [Address.GNOSIS_SAFE],
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [CALL_ORDER_ERC7579_EXECUTOR, deployTag.EXECUTORS]
export default func
