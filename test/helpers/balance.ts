import Address from '../../helpers/address'
import {ethers} from 'hardhat'
const {hexlify, solidityPackedKeccak256, getAddress, stripZerosLeft, toBeHex} = ethers

// Slot number mapping for a token. Prepared using utility https://github.com/kendricktan/slot20
const slots = {
  [Address.optimism.WETH]: 3,
  [Address.optimism.WBTC]: 0,
  [Address.optimism.USDC]: 9,
  [Address.optimism.USDCe]: 0,
}

// Some tokens, specially rebase tokens, uses dynamic storage or multi storage hence
// there is no clear balanceOf storage so using whale address for adjusting balance
const whales = {
  // [TOKEN]: 'WHALE',
  [Address.mainnet.ynETHx]: '0xD65ed4BcE447195187f37cE7D82f56AdF1826F8F',
}

/**
 * Get Whale address for given token
 * @param {string} token token address
 * @returns {string} Whale address
 */
const getWhale = (token: string) => whales[getAddress(token)]

/**
 * Get slot number for a token
 *
 * @param {string} token  token address
 * @returns {number} slot number for provided token address
 */
const getSlot = (token: string) => slots[getAddress(token)]

async function getBalanceFromWhale(token: string, targetAddress: string, balance: bigint) {
  const whale = getWhale(token)
  if (whale === undefined) {
    throw new Error(`Missing slot and whale, both, configuration for token ${token}. At least one is required`)
  }
  const tokenObj = await ethers.getContractAt('ERC20', token)
  const whaleBalance = await tokenObj.balanceOf(whale)
  if (whaleBalance < balance) {
    throw new Error('Whale has less token balance than requested')
  }
  await ethers.provider.send('hardhat_impersonateAccount', [whale])
  await ethers.provider.send('hardhat_setBalance', [whale, stripZerosLeft(toBeHex(ethers.parseEther('10')))])
  const whaleSigner = await ethers.getSigner(whale)
  await tokenObj.connect(whaleSigner).transfer(targetAddress, balance)
  return tokenObj.balanceOf(targetAddress)
}

// eslint-disable-next-line consistent-return
export const adjustBalance = async (token: string, targetAddress: string, balance: bigint) => {
  const slot = getSlot(token)
  if (slot === undefined) {
    return getBalanceFromWhale(token, targetAddress, balance)
  }

  // reason: https://github.com/nomiclabs/hardhat/issues/1585 comments
  // Create solidity has for index, convert it into hex string and remove all the leading zeros
  const index = stripZerosLeft(hexlify(solidityPackedKeccak256(['uint256', 'uint256'], [targetAddress, slot])))

  const value = hexlify(toBeHex(balance, 32))

  // Hack the balance by directly setting the EVM storage
  await ethers.provider.send('hardhat_setStorageAt', [token, index, value])
  await ethers.provider.send('evm_mine', [])
}
