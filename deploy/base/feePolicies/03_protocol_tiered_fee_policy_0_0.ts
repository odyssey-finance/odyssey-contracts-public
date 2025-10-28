import {DeployFunction} from 'hardhat-deploy/types'
import {ethers} from 'hardhat'
import {PROTOCOL_TIERED_FEE_POLICY_0_0, PROTOCOL_TIERED_FEE_POLICY, deployTag} from '../../../helpers/deploy-config'
import {deployUpgradable} from '../../../helpers/deploy-helpers'
import {Address} from '../../../helpers/address'

const func: DeployFunction = async function (hre) {
  const metronomePool = Address.Synth.pool
  const vesperPools = Object.values(Address.Vesper)
  const performanceFeeTiers = [
    ethers.parseEther('0.02'),
    ethers.parseEther('0.06'),
    ethers.parseEther('0.06'),
    ethers.parseEther('0.1'),
  ]
  const depositFee = 0
  const withdrawFee = 0

  await deployUpgradable({
    alias: PROTOCOL_TIERED_FEE_POLICY_0_0,
    contract: PROTOCOL_TIERED_FEE_POLICY,
    initializeArgs: [metronomePool, vesperPools, performanceFeeTiers, depositFee, withdrawFee],
  })
}

func.dependencies = [deployTag.CORE]
func.tags = [PROTOCOL_TIERED_FEE_POLICY_0_0, deployTag.FEE_POLICIES]
export default func
