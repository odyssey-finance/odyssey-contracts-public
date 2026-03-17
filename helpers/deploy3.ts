/* eslint-disable @typescript-eslint/no-explicit-any */
import {ethers} from 'ethers'
import {HardhatRuntimeEnvironment} from 'hardhat/types'
import {DeployResult, type Deployment} from 'hardhat-deploy/types'
import {Deployer3, ProxyAdmin} from '../typechain-types'
import {Address} from './address'
import {mergeABIs} from 'hardhat-deploy/dist/src/utils'
import {executeOrStoreTxIfMultisig} from './deploy-helpers'
import {impersonateAccount} from '../test/helpers'
import {CREATE3_SALT_PREFIX} from './deploy-config'

// See `ERC1967Utils.sol` lib
const ADMIN_SLOT = '0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103'
const IMPLEMENTATION_SLOT = '0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc'

type Deploy3Params = {
  alias: string
  contract?: string
  constructorArgs?: any[]
  create3: {salt: string; permissioned?: boolean; redeployProtection?: boolean}
  proxy?: {
    implementationName?: string // Use it when there are many proxies for the same implementation
    forceUpgrade?: boolean // Propose multisig txs and interrupt script. It's useful when after the upgrade, further calls will be done to the new implementation's ABI
    initializeArgs?: any[]
  }
}

export const deploy3 = async (hre: HardhatRuntimeEnvironment, params: Deploy3Params) => {
  if (!params.proxy) {
    const deployment = await _deploy3One(hre, params)
    if (deployment.newlyDeployed) {
      await hre.deployments.save(params.alias, deployment!)
    }
    return deployment
  } else {
    return _deploy3ViaProxy(hre, params)
  }
}

const _deploy3ViaProxy = async (hre: HardhatRuntimeEnvironment, params: Deploy3Params): Promise<DeployResult> => {
  const {getNamedAccounts, deployments} = hre
  const {deploy, save, getExtendedArtifact, execute, get, getOrNull, log} = deployments
  const {deployer, owner} = await getNamedAccounts()

  if (!deployer) throw Error(`The 'deployer' named account wasn't set`)
  if (!owner) throw Error(`The 'owner' named account wasn't set`)

  const {alias, proxy, create3} = params
  const {implementationName, initializeArgs} = proxy!

  const implementationAlias = implementationName || `${alias}_Implementation`

  const {address: implementationAddress, abi: implementationAbi} = await deploy(implementationAlias, {
    contract: implementationName || alias,
    from: deployer,
    log: true,
  })

  const proxyAlias = `${alias}_Proxy`
  const proxyAdminAlias = `${alias}_ProxyAdmin`

  let proxyDeployment: Deployment | null = await getOrNull(proxyAlias)

  if (!proxyDeployment) {
    // Deploy `TransparentUpgradeableProxy`
    const implementation = await hre.ethers.getContractAt(implementationAbi, implementationAddress)

    const encodedInitializeCall = implementation.interface.encodeFunctionData('initialize', initializeArgs || [])
    const constructorArgs = [implementationAddress, owner, encodedInitializeCall]

    proxyDeployment = await _deploy3One(hre, {
      alias: proxyAlias,
      contract: '@openzeppelin/contracts/proxy/transparent/TransparentUpgradeableProxy.sol:TransparentUpgradeableProxy',
      constructorArgs: constructorArgs,
      create3,
    })

    // Save
    await save(proxyAlias, {...proxyDeployment, implementation: implementationAddress, args: constructorArgs})

    // Save proxy deployment file appending the implementation abi
    await save(alias, {
      ...proxyDeployment,
      abi: mergeABIs([proxyDeployment.abi, implementationAbi], {check: false, skipSupportsInterface: true}),
      args: constructorArgs,
    })

    // Save `ProxyAdmin` deployment file
    const proxyAdminAddress = await getProxyAdmin(hre, proxyDeployment.address)
    const proxyAdminExtendedArtifact = await getExtendedArtifact(
      '@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol:ProxyAdmin',
    )
    log(`contract ProxyAdmin deployed at ${proxyAdminAddress}`)
    await save(proxyAdminAlias, {...proxyAdminExtendedArtifact, address: proxyAdminAddress, args: [owner]})

    return {...proxyDeployment, newlyDeployed: true}
  }

  // Update deployment file if needed
  if (proxyDeployment.implementation != implementationAddress) {
    const data = {...proxyDeployment, implementation: implementationAddress}

    await save(proxyAlias, data)

    await save(alias, {
      ...data,
      abi: mergeABIs([proxyDeployment.abi, implementationAbi], {check: false, skipSupportsInterface: true}),
    })
  }

  const proxyImplementationAddress = await getImplementation(hre, proxyDeployment.address)

  // Upgrade proxy if needed
  if (proxyImplementationAddress != implementationAddress) {
    const executeFunction = () =>
      execute(
        proxyAdminAlias,
        {from: owner, log: true},
        'upgradeAndCall',
        proxyDeployment.address,
        implementationAddress,
        '0x',
      )
    await executeOrStoreTxIfMultisig(hre, executeFunction)
  }

  // Change owner if needed
  const paDeployment = await get(proxyAdminAlias)
  const proxyAdmin = (await hre.ethers.getContractAt(paDeployment.abi, paDeployment.address)) as unknown as ProxyAdmin
  const currentOwner = await proxyAdmin.owner()
  if (currentOwner != owner) {
    const executeFunction = () => execute(proxyAdminAlias, {from: currentOwner, log: true}, 'transferOwnership', owner)
    await executeOrStoreTxIfMultisig(hre, executeFunction)
  }

  return {...proxyDeployment, newlyDeployed: false}
}

const getProxyAdmin = async (hre: HardhatRuntimeEnvironment, proxyAddress: string): Promise<string> => {
  const proxyAdminStorage = await hre.ethers.provider.getStorage(proxyAddress, ADMIN_SLOT)
  const proxyAdminAddress = hre.ethers.getAddress(`0x${proxyAdminStorage.substr(-40)}`)
  return proxyAdminAddress
}

const getImplementation = async (hre: HardhatRuntimeEnvironment, proxyAddress: string): Promise<string> => {
  const implementationStorage = await hre.ethers.provider.getStorage(proxyAddress, IMPLEMENTATION_SLOT)
  const implementationAddress = hre.ethers.getAddress(`0x${implementationStorage.substr(-40)}`)
  return implementationAddress
}

const _deploy3One = async (
  hre: HardhatRuntimeEnvironment,
  {alias, contract, constructorArgs, create3}: Deploy3Params,
): Promise<DeployResult> => {
  const {deployments} = hre
  const {getExtendedArtifact, getOrNull, log} = deployments

  const extendedArtifact = await getExtendedArtifact(contract || alias)
  const {bytecode, abi} = extendedArtifact

  const encodedArgs = new ethers.Interface(abi).encodeDeploy(constructorArgs || [])

  const initCode = `${bytecode}${encodedArgs.slice(2)}`

  let deployment = await getOrNull(alias)

  // the bytecode was already deployed
  if (deployment && initCode == deployment.deployedBytecode) {
    log(`reusing "${alias}" at ${deployment.address}`)
    return {...deployment, newlyDeployed: false}
  }

  const deployer3 = await _getDeployer3(hre)

  const address = await deployer3.computeAddress(create3.salt)

  // the salt is the same as old version
  if ((deployment && address == deployment.address) || (await hre.ethers.provider.getCode(address)) != '0x') {
    throw Error(
      `${alias} deployment: The salt '${create3.salt}' was already used (${address}). You need to Update the nonce for this contract in order to upgrade it.`,
    )
  }

  const tx = await deployer3.deploy(create3.salt, initCode)
  const receipt = (await tx.wait())!

  log(`deploying ${alias} (tx: ${tx.hash})...: deployed at ${address} with ${receipt.gasUsed} gas`)

  deployment = {
    ...extendedArtifact,
    address,
    receipt: {
      ...receipt,
      transactionHash: receipt.hash,
      transactionIndex: receipt.index,
      cumulativeGasUsed: receipt.cumulativeGasUsed.toString(),
      gasUsed: receipt.gasUsed.toString(),
      contractAddress: receipt.contractAddress!,
      to: receipt.to?.toString(),
      status: receipt.status!,
    },
    transactionHash: tx.hash,
    deployedBytecode: initCode,
    args: constructorArgs,
  }

  return {...deployment, newlyDeployed: true}
}

const _getDeployer3 = async (hre: HardhatRuntimeEnvironment): Promise<Deployer3> => {
  const {getNamedAccounts} = hre
  const {deployer} = await getNamedAccounts()

  const deployer3Address = Address.DEPLOYER3
  const caller = await hre.ethers.getSigner(deployer)
  const deployer3 = await hre.ethers.getContractAt('Deployer3', deployer3Address, caller)

  if ((await hre.ethers.provider.getCode(deployer3Address)) == '0x') {
    if (hre.network.name != 'hardhat' && hre.network.name != 'localhost') {
      throw Error(`The Deployer3 contract wasn't deployed for this chain.`)
    }

    if ((await hre.ethers.provider.getCode(Address.CREATEX)) == '0x') {
      throw Error(`The CreateX contract wasn't deployed for this chain.`)
    }

    const safe = await impersonateAccount(Address.GNOSIS_SAFE)
    const createx = await hre.ethers.getContractAt('ICreateX', Address.CREATEX, safe)

    const salt = `${CREATE3_SALT_PREFIX}.Deploy3`
    const permissioned = safe.address
    const redeployProtection = '00'
    const hash = ethers.keccak256(ethers.toUtf8Bytes(salt)).slice(0, 24) // hash and slice salt to ensure 32 bytes length salt
    const createxSalt = `${permissioned}${redeployProtection}${hash.slice(2)}`

    const factory = await hre.ethers.getContractFactory('Deployer3')
    const {bytecode} = factory
    const encodedArgs = factory.interface.encodeDeploy([safe.address])
    const initCode = `${bytecode}${encodedArgs.slice(2)}`
    const tx = await createx['deployCreate3(bytes32,bytes)'](createxSalt, initCode)
    await tx.wait()
    await deployer3.connect(safe).addCaller(deployer)
  }

  return deployer3
}
