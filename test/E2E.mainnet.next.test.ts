/* eslint-disable no-extra-semi */
/* eslint-disable max-len */

import fs from 'node:fs/promises'
import {expect} from 'chai'
import hre, {ethers} from 'hardhat'
import {loadFixture, reset} from '@nomicfoundation/hardhat-network-helpers'
import {SignerWithAddress} from '@nomicfoundation/hardhat-ethers/signers'

import {impersonateAccount} from './helpers'
import {adjustBalance} from './helpers/balance'
import {deploySmartAccount} from './helpers/kernelHelper'
import Address from '../helpers/address'
import {ERC20, MorphoBorrowStrategy, PositionRegistry} from '../typechain-types'

const abiCoder = ethers.AbiCoder.defaultAbiCoder()

let POSITION_REGISTRY_ADDRESS: string
let MORPHO_BORROW_STRATEGY_ADDRESS: string
let PROTOCOL_TIERED_FEE_POLICY_0_0: string

const isNodeHardhat = hre.network.name === 'hardhat'

// Morpho market: ynETHx/wstETH
const MORPHO_MARKET_ID = '0x3c16c2d107caade490b1d513ccc54cbd06a30f20ad6a9aaad8c744413872514a'

/**
 * E2E tests for next mainnet release
 *
 * This test suite exercises the protocol state after running deployment scripts on a forked chain.
 *
 * Setup:
 * 1. Run hardhat node forking mainnet: `./scripts/start-forked.node.sh`
 * 2. Run this test suite: `npx hardhat test --network localhost test/E2E.mainnet.next.test.ts`
 */
describe.skip('E2E tests (next mainnet release)', function () {
  let alice: SignerWithAddress
  let smartAccount: string
  let smartAccountSigner: SignerWithAddress
  let depositToken: ERC20
  let positionRegistry: PositionRegistry
  let position: MorphoBorrowStrategy
  let positionAddress: string
  let strategyId: bigint

  async function fixture() {
    // Load deployed contract addresses
    ;({address: POSITION_REGISTRY_ADDRESS} = await import('../deployments/localhost/PositionRegistry.json'))
    ;({address: MORPHO_BORROW_STRATEGY_ADDRESS} = await import('../deployments/localhost/MorphoBorrowStrategy.json'))
    ;({address: PROTOCOL_TIERED_FEE_POLICY_0_0} = await import(
      '../deployments/localhost/ProtocolTieredFeePolicy_0_0.json'
    ))

    // Get signers
    // eslint-disable-next-line @typescript-eslint/no-extra-semi
    ;[, alice] = await ethers.getSigners()

    // Deploy smart account for Alice
    smartAccount = await deploySmartAccount(alice)
    smartAccountSigner = await impersonateAccount(smartAccount)

    // Get contract instances
    depositToken = await ethers.getContractAt('ERC20', Address.mainnet.ynETHx, alice)
    positionRegistry = await ethers.getContractAt('PositionRegistry', POSITION_REGISTRY_ADDRESS, alice)

    strategyId = await positionRegistry.getStrategyId(MORPHO_BORROW_STRATEGY_ADDRESS, PROTOCOL_TIERED_FEE_POLICY_0_0)

    if (strategyId == 0n) {
      throw new Error('The strategy is not registered in PositionRegistry')
    }
  }

  before(async function () {
    await fs.cp(`${__dirname}/../deployments/mainnet`, `${__dirname}/../deployments/localhost`, {recursive: true})
  })

  beforeEach(async function () {
    if (isNodeHardhat) {
      throw new Error(
        'This test suite must be run against localhost node.\n' +
          'Run: ./scripts/start-forked.node.sh\n' +
          'Then: npx hardhat test --network localhost test/E2E.mainnet.next.test.ts',
      )
    }

    await loadFixture(fixture)

    if (process.env.DEPLOYER) {
      await impersonateAccount(process.env.DEPLOYER)
    }

    if (process.env.OWNER) {
      await impersonateAccount(process.env.OWNER)
    }
  })

  // Reset fork state after tests to allow re-running
  after(async function () {
    const forkUrl = process.env.FORK_NODE_URL
    const forkBlockNumber = process.env.FORK_BLOCK_NUMBER ? parseInt(process.env.FORK_BLOCK_NUMBER) : undefined
    await reset(forkUrl, forkBlockNumber)

    await fs.rm(`${__dirname}/../deployments/localhost`, {recursive: true, force: true})
  })

  describe('when a position exists before the upgrade', function () {
    beforeEach('deploy and open a position', async function () {
      //
      // given
      //
      const salt = 1
      positionAddress = await positionRegistry.getPositionAddress(smartAccount, strategyId, salt)
      await positionRegistry.deployPosition(smartAccount, strategyId, salt)
      position = await ethers.getContractAt('MorphoBorrowStrategy', positionAddress, smartAccountSigner)
      expect(await position.isOpen()).to.be.false

      //
      // when
      //
      const amountIn = ethers.parseUnits('1', 18)
      await adjustBalance(depositToken.target.toString(), positionAddress, amountIn)

      const genericParams = abiCoder.encode(['address'], [depositToken.target])
      const customParams = abiCoder.encode(['bytes32'], [MORPHO_MARKET_ID])
      const positionParams = abiCoder.encode(['bytes', 'bytes'], [genericParams, customParams])
      const pushParams = abiCoder.encode(['uint256', 'uint256'], [amountIn, 0])

      await position.open(positionParams, pushParams)

      //
      // then
      //
      expect(await position.isOpen()).to.be.true
      expect(await position.depositedAmount()).to.equal(amountIn)
    })

    it('should push assets to the existent position', async function () {
      // given
      const before = await position.depositedAmount()

      // when
      const amount = ethers.parseUnits('0.5', 18)
      await adjustBalance(depositToken.target.toString(), positionAddress, amount)
      const pushParams = abiCoder.encode(['uint256', 'uint256'], [amount, 0])
      await position.push(pushParams)

      // then
      expect(await position.depositedAmount()).to.equal(before + amount)
    })

    describe('when the contracts are upgraded', function () {
      before('upgrade contracts', async function () {
        const network = 'localhost'
        await hre.run('deploy', {network})
        await position.upgrade()
      })

      it('should push further assets to the existent position', async function () {
        // given
        const before = await position.depositedAmount()

        // when
        const amount = ethers.parseUnits('0.5', 18)
        await adjustBalance(depositToken.target.toString(), positionAddress, amount)
        const pushParams = abiCoder.encode(['uint256', 'uint256'], [amount, 0])
        await position.push(pushParams)

        // then
        expect(await position.depositedAmount()).to.equal(before + amount)
      })

      it('should pull assets from the existent position', async function () {
        // given
        const before = await position.totalAllocated()

        // when
        const amount = ethers.parseUnits('0.5', 18)
        const pullParams = abiCoder.encode(['uint256', 'uint256'], [0, amount])
        await position.pull(pullParams)

        // then
        const after = await position.totalAllocated()
        expect(after).to.be.lt(before)
      })

      it('should close the existent position', async function () {
        // when
        const claimParams = abiCoder.encode(
          ['tuple(address,address,bytes,uint256,uint256,address,bool)[]', 'bytes'],
          [[], '0x'],
        )
        const pullParams = abiCoder.encode(['uint256', 'uint256'], [0, ethers.MaxUint256])
        await position['close(bytes,bytes)'](claimParams, pullParams)

        // then
        expect(await position.isOpen()).to.be.false
      })

      describe('when a new position is deployed after the upgrade', function () {
        beforeEach('deploy and open a position', async function () {
          //
          // given
          //
          const salt = 2
          positionAddress = await positionRegistry.getPositionAddress(smartAccount, strategyId, salt)
          await positionRegistry.deployPosition(smartAccount, strategyId, salt)
          position = await ethers.getContractAt('MorphoBorrowStrategy', positionAddress, smartAccountSigner)
          expect(await position.isOpen()).to.be.false

          //
          // when
          //
          const amountIn = ethers.parseUnits('1', 18)
          await adjustBalance(depositToken.target.toString(), positionAddress, amountIn)

          const genericParams = abiCoder.encode(['address'], [depositToken.target])
          const customParams = abiCoder.encode(['bytes32'], [MORPHO_MARKET_ID])
          const positionParams = abiCoder.encode(['bytes', 'bytes'], [genericParams, customParams])
          const pushParams = abiCoder.encode(['uint256', 'uint256'], [amountIn, 0])

          await position.open(positionParams, pushParams)

          //
          // then
          //
          expect(await position.isOpen()).to.be.true
          expect(await position.asset()).to.equal(depositToken.target)
          expect(await position.depositedAmount()).to.equal(amountIn)
        })

        it('should push further assets to the existent position', async function () {
          // given
          const before = await position.depositedAmount()

          // when
          const amount = ethers.parseUnits('0.5', 18)
          await adjustBalance(depositToken.target.toString(), positionAddress, amount)
          const pushParams = abiCoder.encode(['uint256', 'uint256'], [amount, 0])
          await position.push(pushParams)

          // then
          expect(await position.depositedAmount()).to.equal(before + amount)
        })

        it('should pull assets from the existent position', async function () {
          // given
          const before = await position.totalAllocated()

          // when
          const amount = ethers.parseUnits('0.5', 18)
          const pullParams = abiCoder.encode(['uint256', 'uint256'], [0, amount])
          await position.pull(pullParams)

          // then
          const after = await position.totalAllocated()
          expect(after).to.be.lt(before)
        })

        it('should close the existent position', async function () {
          // when
          const claimParams = abiCoder.encode(
            ['tuple(address,address,bytes,uint256,uint256,address,bool)[]', 'bytes'],
            [[], '0x'],
          )
          const pullParams = abiCoder.encode(['uint256', 'uint256'], [0, ethers.MaxUint256])
          await position['close(bytes,bytes)'](claimParams, pullParams)

          // then
          expect(await position.isOpen()).to.be.false
        })
      })
    })
  })
})
