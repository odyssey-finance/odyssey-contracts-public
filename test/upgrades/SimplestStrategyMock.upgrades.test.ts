import {expect} from 'chai'
import {ethers} from 'hardhat'
import {SignerWithAddress} from '@nomicfoundation/hardhat-ethers/signers'
import {
  PositionRegistry,
  SimplestStrategyMock,
  SimplestStrategyMock__factory,
  SimplestStrategyMockV2__factory,
  SimplestStrategyMockV3__factory,
} from '../../typechain-types'
import {BigNumberish, Contract} from 'ethers'

const abi = ethers.AbiCoder.defaultAbiCoder()

describe('SimplestStrategyMock upgrades', function () {
  let deployer: SignerWithAddress
  let alice: SignerWithAddress
  let positionRegistry: PositionRegistry
  let strategyId: BigNumberish
  let v1: SimplestStrategyMock
  let v2: SimplestStrategyMock
  let v3: SimplestStrategyMock
  let position: Contract

  beforeEach(async function () {
    let feeCollector: SignerWithAddress
    let swapperMock: SignerWithAddress
    let tokenMock: SignerWithAddress
    ;[deployer, alice, feeCollector, swapperMock, tokenMock] = await ethers.getSigners()

    const proxyFactory = await ethers.getContractFactory('TransparentUpgradeableProxy')

    const positionRegistryFactory = await ethers.getContractFactory('PositionRegistry')
    const positionRegistryImpl = await positionRegistryFactory.deploy()
    const positionRegistryProxy = await proxyFactory.deploy(
      await positionRegistryImpl.getAddress(),
      deployer.address,
      '0x',
    )

    positionRegistry = await ethers.getContractAt(
      'PositionRegistry',
      await positionRegistryProxy.getAddress(),
      deployer,
    )
    await positionRegistry.initialize(deployer.address, feeCollector.address)

    const zeroedFeePolicyFactory = await ethers.getContractFactory('ZeroedFeePolicy')
    const zeroedFeePolicy = await zeroedFeePolicyFactory.deploy()

    v1 = await (await ethers.getContractFactory('SimplestStrategyMock')).deploy(swapperMock.address)
    v2 = await (await ethers.getContractFactory('SimplestStrategyMockV2')).deploy(swapperMock.address)
    v3 = await (await ethers.getContractFactory('SimplestStrategyMockV3')).deploy(swapperMock.address)

    strategyId = 1n
    await positionRegistry.addStrategy(await v1.getAddress(), await zeroedFeePolicy.getAddress())

    const positionAddress = await positionRegistry.getPositionAddress(alice.address, strategyId, 0)
    await positionRegistry.connect(alice).deployPosition(alice.address, strategyId, 0)
    position = new ethers.Contract(
      positionAddress,
      [
        ...SimplestStrategyMock__factory.abi,
        ...SimplestStrategyMockV2__factory.abi,
        ...SimplestStrategyMockV3__factory.abi,
      ],
      alice,
    )

    const amount = ethers.parseEther('1')
    await position.open(
      abi.encode(['bytes', 'bytes'], [abi.encode(['address'], [tokenMock.address]), '0x']),
      abi.encode(['uint256'], [amount]),
    )
    expect(await position.balance()).eq(amount)
  })

  it('V1->V2', async function () {
    // given
    const before = [await position.balance()]

    // when
    await positionRegistry.updateImplementation(strategyId, await v2.getAddress())
    await position.upgrade()

    // then
    const after = [await position.balance()]
    expect(after).deep.eq(before)
  })

  it('V2->V3', async function () {
    // given
    await positionRegistry.updateImplementation(strategyId, await v2.getAddress())
    await position.upgrade()

    // when
    const before = [await position.balance(), await position.rewardToken()]
    await positionRegistry.updateImplementation(strategyId, await v3.getAddress())
    await position.upgrade()

    // then
    const after = [await position.balance(), await position.rewardTokens(0)]
    expect(after).deep.eq(before)
  })

  it('V1->V3', async function () {
    // given
    const before = [await position.balance()]

    // when
    await positionRegistry.updateImplementation(strategyId, await v2.getAddress())
    await positionRegistry.updateImplementation(strategyId, await v3.getAddress())
    await position.upgrade()

    // then
    const after = [await position.balance()]
    expect(after).deep.eq(before)
    expect(await position.rewardTokens(0)).not.eq(ethers.ZeroAddress)
  })
})
