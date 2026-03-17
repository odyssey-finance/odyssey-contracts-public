import {ethers} from 'hardhat'
import {SignerWithAddress} from '@nomicfoundation/hardhat-ethers/signers'
import {IKernel__factory} from '../../typechain-types'

// Kernel v3 constants
const WALLET_NONCE_KEY = ethers.ZeroHash

// Kernel addresses
const KERNEL_FACTORY = '0x2577507b78c2008Ff367261CB6285d44ba5eF2E9'
const ECDSA_VALIDATOR = '0x845ADb2C711129d4f3966735eD98a9F09fC4cE57'

/**
 * Convert a validator address to a ValidationId (bytes32)
 * Equivalent to Kernel's validatorToIdentifier function
 * Returns: 0x01 + validator_address (20 bytes) + 11 bytes of zeros
 */
function validatorToIdentifier(validator: string): string {
  // Remove 0x prefix if present
  const validatorHex = validator.startsWith('0x') ? validator.slice(2) : validator

  // Ensure it's a valid 20-byte address (40 hex chars)
  if (validatorHex.length !== 40) {
    throw new Error('Invalid validator address length')
  }

  // Create the identifier: 0x01 + validator address (20 bytes) + 11 bytes of zeros
  const identifier = '0x01' + validatorHex + '00'.repeat(11)

  return identifier
}

/**
 * Build initialization data for Kernel smart account
 * @param owner The EOA owner
 * @returns Encoded initialization data
 */
export function buildInitData(owner: string): string {
  // validatorToIdentifier
  const validatorIdentifier = validatorToIdentifier(ECDSA_VALIDATOR)
  const iface = new ethers.Interface(IKernel__factory.abi)
  const initializeSelector = iface.getFunction('initialize')?.selector || '0x3c3b752b'

  // IKernel.initialize(ValidationId validationId, address hook, bytes calldata validatorData, bytes calldata hookData, bytes[] calldata initConfig)
  const initData = ethers.concat([
    initializeSelector,
    ethers.AbiCoder.defaultAbiCoder().encode(
      ['bytes32', 'address', 'bytes', 'bytes', 'bytes[]'],
      [
        validatorIdentifier,
        ethers.ZeroAddress, // hook
        ethers.solidityPacked(['address'], [owner]), // validatorData (owner address)
        '0x', // hookData
        [], // initConfig (empty array)
      ],
    ),
  ])

  return initData
}

/**
 * Deploy a smart account for an owner
 * @param owner The EOA owner signer
 * @returns The deployed smart account address
 */
export async function deploySmartAccount(owner: SignerWithAddress): Promise<string> {
  const kernelFactory = await ethers.getContractAt('IKernelFactory', KERNEL_FACTORY)

  const initData = buildInitData(owner.address)
  const smartAccountAddress = kernelFactory.getAddress(initData, WALLET_NONCE_KEY)
  // Check if already deployed
  const code = await ethers.provider.getCode(smartAccountAddress)
  if (code !== '0x') {
    return smartAccountAddress
  }
  // Deploy using factory
  const tx = await kernelFactory.createAccount(initData, WALLET_NONCE_KEY)
  await tx.wait()

  return smartAccountAddress
}

/**
 * Get the deterministic address for a smart account
 * @param owner The EOA owner of the smart account
 * @returns The predicted smart account address
 */
export async function getSmartAccountAddress(owner: string): Promise<string> {
  const kernelFactory = await ethers.getContractAt('IKernelFactory', KERNEL_FACTORY)
  const initData = buildInitData(owner)
  return kernelFactory.getAddress(initData, WALLET_NONCE_KEY)
}
