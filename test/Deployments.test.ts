import {expect} from 'chai'
import hre, {deployments, ethers} from 'hardhat'
import {BaseContract} from 'ethers'
import {getStorageAt, impersonateAccount as impersonate, setBalance} from '@nomicfoundation/hardhat-network-helpers'
import {SignerWithAddress} from '@nomicfoundation/hardhat-ethers/signers'
import {AaveV3, PerformanceFeePolicy, CompoundV2, CompoundV3, PositionRegistry, Synth} from '../typechain-types'
import {
  AAVE_V3,
  COMPOUND_V2,
  COMPOUND_V3,
  POSITION_REGISTRY,
  SYNTH,
  PERFORMANCE_FEE_POLICY,
} from '../helpers/deploy-config'
import {Address} from '../helpers/address'

describe.skip('Deployments', function () {
  let deployer: SignerWithAddress
  let positionRegistry: PositionRegistry
  let performanceFeePolicy: PerformanceFeePolicy
  let aaveV3: AaveV3
  let compoundV2: CompoundV2
  let compoundV3: CompoundV3
  let synth: Synth

  const getProxyAdmin = async function (proxy: BaseContract): Promise<string> {
    const ADMIN_SLOT = '0xb53127684a568b3173ae13b9f8a6016e243e63b6e8ee1178d6a717850b5d6103'
    const bytes32 = await getStorageAt(await proxy.getAddress(), ADMIN_SLOT)
    const address = ethers.AbiCoder.defaultAbiCoder().decode(['address'], bytes32).toString()
    return address
  }

  const getProxyImplementation = async function (proxy: BaseContract): Promise<string> {
    const IMPL_SLOT = '0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc'
    const bytes32 = await getStorageAt(await proxy.getAddress(), IMPL_SLOT)
    const implAddress = ethers.AbiCoder.defaultAbiCoder().decode(['address'], bytes32).toString()
    return implAddress
  }

  const impersonateAccount = async (address: string): Promise<SignerWithAddress> => {
    await impersonate(address)
    await setBalance(address, ethers.parseEther('1000000000'))
    return ethers.getSigner(address)
  }

  before(async function () {
    if (hre.network.config.chainId != 1) {
      console.log('Ignoring non mainnet forks')
      this.skip()
    }
  })

  beforeEach(async function () {
    hre.network.deploy = ['deploy/mainnet']

    deployer = (await ethers.getSigners())[0]
    const {PositionRegistry, PerformanceFeePolicy_1000_5_5, AaveV3, CompoundV2, CompoundV3, Synth} =
      await deployments.fixture()
    positionRegistry = await ethers.getContractAt(POSITION_REGISTRY, PositionRegistry.address, deployer)
    performanceFeePolicy = await ethers.getContractAt(
      PERFORMANCE_FEE_POLICY,
      PerformanceFeePolicy_1000_5_5.address,
      deployer,
    )
    aaveV3 = await ethers.getContractAt(AAVE_V3, AaveV3.address, deployer)
    compoundV2 = await ethers.getContractAt(COMPOUND_V2, CompoundV2.address, deployer)
    compoundV3 = await ethers.getContractAt(COMPOUND_V3, CompoundV3.address, deployer)
    synth = await ethers.getContractAt(SYNTH, Synth.address, deployer)
  })

  const upgradeTestCase = async function ({
    proxy,
    newImplArtifact,
    expectToFail,
  }: {
    proxy: BaseContract
    newImplArtifact: string
    expectToFail: boolean
  }) {
    // given
    const newImplFactory = await ethers.getContractFactory(newImplArtifact, deployer)
    let newImpl = await newImplFactory.deploy()
    newImpl = await newImpl.waitForDeployment()
    const newImplAddress = await newImpl.getAddress()
    const proxyAdmin = await ethers.getContractAt(
      '@openzeppelin/contracts/proxy/transparent/ProxyAdmin.sol:ProxyAdmin',
      await getProxyAdmin(proxy),
      deployer,
    )

    const oldImpl = await getProxyImplementation(proxy)
    expect(oldImpl).not.eq(newImplAddress)

    // when
    const owner = await impersonateAccount(await proxyAdmin.owner())
    // eslint-disable-next-line @typescript-eslint/ban-ts-comment
    // @ts-ignore
    const tx = proxyAdmin.connect(owner).upgradeAndCall(await proxy.getAddress(), newImplAddress, '0x')

    // then
    if (expectToFail) {
      await expect(tx).reverted
    } else {
      await tx
      expect(await getProxyImplementation(proxy)).eq(newImplAddress)
    }
  }

  describe(`${POSITION_REGISTRY}`, function () {
    it('should have correct params', async function () {
      const {deployer, owner} = await hre.getNamedAccounts()
      expect(await positionRegistry.feeCollector()).eq(deployer)
      expect(await positionRegistry.owner()).eq(owner)
    })

    it('should upgrade implementation', async function () {
      await upgradeTestCase({newImplArtifact: POSITION_REGISTRY, proxy: positionRegistry, expectToFail: false})
    })
  })

  describe(`${PERFORMANCE_FEE_POLICY}`, function () {
    it('should have correct params', async function () {
      expect(await performanceFeePolicy.positionRegistry()).eq(await positionRegistry.getAddress())
      expect(await performanceFeePolicy.performanceFee()).gt(0)
    })

    it('should upgrade implementation', async function () {
      await upgradeTestCase({
        newImplArtifact: PERFORMANCE_FEE_POLICY,
        proxy: performanceFeePolicy,
        expectToFail: false,
      })
    })
  })

  describe(`${AAVE_V3}`, function () {
    it('should have correct params', async function () {
      const {V3} = Address.Aave
      expect(await aaveV3.POOL_ADDRESSES_PROVIDER()).eq(V3.poolAddressProvider)
    })
  })

  describe(`${COMPOUND_V2}`, function () {
    it('should have correct params', async function () {
      expect(await compoundV2.WETH()).eq(Address.WETH)
    })
  })

  describe(`${COMPOUND_V3}`, function () {
    it('should have correct params', async function () {
      expect(await compoundV3.REWARDS()).eq(Address.Compound.V3.rewards)
    })
  })

  describe(`${SYNTH}`, function () {
    it('should have correct params', async function () {
      expect(await synth.pool()).eq(Address.Synth.pool)
    })
  })
})
