import {DeployFunction} from 'hardhat-deploy/types'
import {ethers} from 'hardhat'
import {PERFORMANCE_FEE_POLICY_1000_0_0, PERFORMANCE_FEE_POLICY, deployTag} from '../../../helpers/deploy-config'
import {deployUpgradable} from '../../../helpers/deploy-helpers'

const func: DeployFunction = async function () {
  const performanceFee = ethers.parseEther('0.1')
  const depositFee = 0
  const withdrawFee = 0

  await deployUpgradable({
    alias: PERFORMANCE_FEE_POLICY_1000_0_0,
    contract: PERFORMANCE_FEE_POLICY,
    initializeArgs: [performanceFee, depositFee, withdrawFee],
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [PERFORMANCE_FEE_POLICY_1000_0_0, deployTag.FEE_POLICIES]
export default func
