import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {task} from 'hardhat/config'
import {CREATE3_SALT_PREFIX} from '../helpers/deploy-config'

const Address = {
  CREATEX: '0xba5Ed099633D3B313e4D5F7bdc1305d3c28ba5Ed',
  GNOSIS_SAFE: '0xd44A3e93A256c445F17a12f35A0ffEf975ec6817',
  DEPLOYER3: '0x5d016a9110767307d83C8F6ee5e068D7720d76Cf',
  EOA: '0xF5F5195cF6998c57C651f9f0bBFA7cFC72a6FaC1',
}

task('deployer3', 'Create Deployer3 deployment tx').setAction(async (taskArgs, hre: HardhatRuntimeEnvironment) => {
  if ((await hre.ethers.provider.getCode(Address.CREATEX)) == '0x') {
    throw Error(`The CreateX contract wasn't deployed for this chain.`)
  }

  const salt = `${CREATE3_SALT_PREFIX}.Deploy3`
  const permissioned = Address.GNOSIS_SAFE
  const redeployProtection = '00'
  const hash = hre.ethers.keccak256(hre.ethers.toUtf8Bytes(salt)).slice(0, 24) // hash and slice salt to ensure 32 bytes length salt
  const createxSalt = `${permissioned}${redeployProtection}${hash.slice(2)}`

  const deployer3Factory = await hre.ethers.getContractFactory('Deployer3')
  const {bytecode} = deployer3Factory
  const encodedArgs = deployer3Factory.interface.encodeDeploy([Address.GNOSIS_SAFE])
  const initCode = `${bytecode}${encodedArgs.slice(2)}`

  const createxInterface = new hre.ethers.Interface(['function deployCreate3(bytes32,bytes)'])

  const txs = [
    {
      to: Address.CREATEX,
      data: createxInterface.encodeFunctionData('deployCreate3(bytes32,bytes)', [createxSalt, initCode]),
    },
    {
      to: Address.DEPLOYER3,
      data: deployer3Factory.interface.encodeFunctionData('addCaller', [Address.EOA]),
    },
  ]

  console.log(txs)
  console.log(`Execute from the Safe wallet`)
  console.log(`To verify use: npx hardhat verify ${Address.DEPLOYER3} ${Address.GNOSIS_SAFE} --network <NETWORK>`)
})
