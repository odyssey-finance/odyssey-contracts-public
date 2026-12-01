import hre from 'hardhat'

// Same address across chains
const global = {
  CREATEX: '0xba5Ed099633D3B313e4D5F7bdc1305d3c28ba5Ed',
  GNOSIS_SAFE: '0xd44A3e93A256c445F17a12f35A0ffEf975ec6817',
  DEPLOYER3: '0x5d016a9110767307d83C8F6ee5e068D7720d76Cf',
  ENTRYPOINT: '0x0000000071727De22E5E9d8BAf0edAc6f37da032', // V0.7
  ONE_INCH: '0x111111125421ca6dc452d289314280a0f8842a65',
  DELEGATOR_MANAGER: '0xdb9B1e94B5b69Df7e401DDbedE43491141047dB3',
  Merkl: {
    RewardDistributor: '0x3Ef3D8bA38EBe18DB133cEc108f4D14CE00Dd9Ae',
  },
  MATCHA_ALLOWANCE_HOLDER: '0x0000000000001fF3684f28c67538d4D072C22734',
  PENDLE_ROUTER: '0x888888888889758F76e7103c6CbF23ABbF58F946',
  KERNEL_FACTORY: '0x2577507b78c2008Ff367261CB6285d44ba5eF2E9',
  KERNEL_ECDSA_VALIDATOR: '0x845adb2c711129d4f3966735ed98a9f09fc4ce57',
}

const A = {
  mainnet: {
    ...global,
    ETH: '0xEeeeeEeeeEeEeeEeEeEeeEEEeeeeEeeeeeeeEEeE',
    WETH: '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2',
    DAI: '0x6B175474E89094C44Da98b954EedeAC495271d0F',
    USDC: '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48',
    WBTC: '0x2260FAC5E5542a773Aa44fBCfeDf7C193bc2C599',
    VSP: '0x1b40183EFB4Dd766f11bDa7A7c3AD8982e998421',
    stETH: '0xae7ab96520DE3A18E5e111B5EaAb095312D7fE84',
    wstETH: '0x7f39C581F595B53c5cb19bD0b3f8dA6c935E2Ca0',
    rETH: '0xae78736Cd615f374D3085123A210448E74Fc6393',
    cbETH: '0xBe9895146f7AF43049ca1c1AE358B0541Ea49704',
    masterOracle: '0x80704Acdf97723963263c78F861F091ad04F46E2',
    swapper: '0x229f19942612A8dbdec3643CB23F88685CCd56A5',
    MORPHO: '0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb',
    LIFI_DIAMOND: '0x1231DEB6f5749EF6cE6943a275A1D3E7486F4EaE',
    ynETHx: '0x657d9ABA1DBb59e53f9F3eCAA878447dCfC96dCb',
    Aave: {
      AAVE: '0x7Fc66500c84A76Ad7e9c93437bFc5Ac33E2DDaE9',
      stkAave: '0x4da27a545c0c5B758a6BA100e3a049001de870f5',
      V3: {
        pool: '0x87870Bca3F3fD6335C3F4ce8392D69350B4fA4E2',
        poolAddressProvider: '0x2f39d218133AFaB8F2B819B1066c7E434Ad94E9e',
      },
    },
    Compound: {
      V2: {
        cWBTC: '0xccF4429DB6322D5C611ee964527D42E5d685DD6a',
        cUSDC: '0x39AA39c021dfbaE8faC545936693aC917d5E7563',
        cDAI: '0x5d3a536E4D6DbD6114cc1Ead35777bAB948E3643',
      },
      V3: {rewards: '0x1B0e765F6224C21223AeA2af16c1C46E38885a40'},
    },
    Vesper: {
      vaUSDC: '0xa8b607Aa09B6A2E306F93e74c282Fb13f6A80452',
      vaDAI: '0x0538C8bAc84E95A9dF8aC10Aad17DbE81b9E36ee',
      vaFRAX: '0xc14900dFB1Aa54e7674e1eCf9ce02b3b35157ba5',
      vaETH: '0xd1C117319B3595fbc39b471AB1fd485629eb05F2',
      vaWBTC: '0x01e1d41C1159b745298724c5Fd3eAfF3da1C6efD',
      vaLINK: '0xef4F4604106de23CDadfEAE08fcC34602cB475C1',
      vastETH: '0x4Dbe3f01aBe271D3E65432c74851625a8c30Aa7B',
      varETH: '0xDD9F61a85fFE73E41eF889817972f0B0AaE6D6Dd',
      vacbETH: '0x650CD45DEdb19c33160Acc522aD1a82D9701036a',
      vamsUSD: '0x4C73F025a1947ec770327B9956Fc61f535F72C22',
      vamsETH: '0xCa7c607C590ad16007CCBbba9D26f4df656a36C2',
    },
    Synth: {
      pool: '0x3364f53cB866762Aef66DeEF2a6b1a17C1F17f46',
      msUSD: '0xab5eB14c09D416F0aC63661E57EDB7AEcDb9BEfA',
      msETH: '0x64351fC9810aDAd17A690E4e1717Df5e7e085160',
      msBTC: '0x8b4F8aD3801B4015Dea6DA1D36f063Cbf4e231c7',
    },
    DyDx: {
      SOLO: '0x1E0447b19BB6EcFdAe1e4AE1694b0C3659614e4e',
    },
  },
  optimism: {
    ...global,
    WETH: '0x4200000000000000000000000000000000000006',
    OP: '0x4200000000000000000000000000000000000042',
    USDC: '0x0b2C639c533813f4Aa9D7837CAf62653d097Ff85',
    USDCe: '0x7F5c764cBc14f9669B88837ca1490cCa17c31607',
    WBTC: '0x68f180fcCe6836688e9084f035309E29Bf0A2095',
    masterOracle: '0x0aac835162D368F246dc71628AfcD6d2930c47d3',
    SWAPPER: '0x017CBF62b53313d5eE3aD1288daA95CD39AA11fE',
    MORPHO: '0xce95AfbB8EA029495c66020883F87aaE8864AF92',
    LIFI_DIAMOND: '0x1231DEB6f5749EF6cE6943a275A1D3E7486F4EaE',
    Vesper: {
      vaUSDC: '0x539505Dde2B9771dEBE0898a84441c5E7fDF6BC0',
      vaETH: '0xCcF3d1AcF799bAe67F6e354d685295557cf64761',
      vaOP: '0x19382707d5a47E74f60053b652Ab34b6e30Febad',
      vawstETH: '0xdd63ae655b388Cd782681b7821Be37fdB6d0E78d',
    },
    Synth: {
      pool: '0x6394152946dc3E0bABAA474eE9d366ef31f959c0',
      msUSD: '0x9dAbAE7274D28A45F0B65Bf8ED201A5731492ca0',
      msOP: '0x33bCa143d9b41322479E8d26072a00a352404721',
      msETH: '0x1610e3c85dd44Af31eD7f33a63642012Dca0C5A5',
    },
    Aave: {
      V3: {
        pool: '0x794a61358D6845594F94dc1DB02A252b5b4814aD',
        poolAddressProvider: '0xa97684ead0e402dC232d5A977953DF7ECBaB3CDb',
      },
    },
    Compound: {
      V3: {rewards: '0x443EA0340cb75a160F31A440722dec7b5bc3C2E9'},
    },
  },
  base: {
    ...global,
    SWAPPER: '0xd7c751fA32590451548B100C4f6442F062C9bc8E',
    masterOracle: '0x99866a6074ADb027f09c9AF31929dB5941D36DA7',
    MORPHO: '0xBBBBBbbBBb9cC5e90e3b3Af64bdAF62C37EEFFCb',
    LIFI_DIAMOND: '0x1231DEB6f5749EF6cE6943a275A1D3E7486F4EaE',
    Synth: {
      pool: '0xc614136d6c5AB85bc2aCF0ec2652351642d7F54E',
      msUSD: '0xab5eB14c09D416F0aC63661E57EDB7AEcDb9BEfA',
      msETH: '0x526728DBc96689597F85ae4cd716d4f7fCcBAE9d',
    },
    Aave: {
      V3: {
        pool: '0xA238Dd80C259a72e81d7e4664a9801593F98d1c5',
        poolAddressProvider: '0xe20fCBdBfFC4Dd138cE8b2E6FBb6CB49777ad64D',
      },
    },
    Compound: {
      V3: {rewards: '0x123964802e6ABabBE1Bc9547D72Ef1B69B00A6b1'},
    },
    Vesper: {
      vamsETH: '0x913Ece180df83A2B81A4976F83cA88543a0C51b8',
      vaETH: '0x82562507429876486B60AF4F32390ef0947b3d13',
      vaUSDC: '0x1e41238aCd3A9fF90b0DCB9ea96Cf45F104e09Ef',
      vacbETH: '0x3899a6090c5C178dB8A1800DA39daD0D06EeEFBE',
      vawstETH: '0x46fb68Eb2b1Fc43654AbaE5691D39D18D933E4b4',
    },
  },
  hemi: {
    ...global,
    SWAPPER: '0xE27e8095B33FBCBB480AAC5E6e6dA94FbAf2965B',
    masterOracle: '0x19382707d5a47E74f60053b652Ab34b6e30Febad',
    WETH: '0x4200000000000000000000000000000000000006',
    USDCe: '0xad11a8BEb98bbf61dbb1aa0F6d6F2ECD87b35afA',
    SUSHISWAP_V2_ROUTER_ADDRESS: '0x46B3fDF7b5CDe91Ac049936bF0bDb12c5d22202e',
    Synth: {
      pool: '0xE2A466DF120FB847520763461D99C22EA5Ba8cC8',
      msUSD: '0x3EA24E3727a85A479E29E02Cc70e792936FbBcaD',
      msETH: '0xBF7d0F62B64B23053949B3a88a03da5Bfd35b2E2',
    },
    Vesper: {},
    LayerBank: {
      CORE: '0x16B3A05f1adaCa8F028AAd7C5B0475cC512a0619',
    },
  },
  plasma: {
    ...global,
    SWAPPER: '0x4F77CF47e6CbaDDE560e2FcF2862b147cc5399D3',
    masterOracle: '0xd31F42cf356e02689d1720B5FFaA6FC7229D255b',
    WETH: '0x9895D81bB462A195b4922ED7De0e3ACD007c32CB',
    LIFI_DIAMOND: '0x026F252016A7C47CDEf1F05a3Fc9E20C92a49C37',
    Synth: {},
    Vesper: {},
    Aave: {
      V3: {
        pool: '0x925a2A7214Ed92428B5b1B090F80b25700095e12',
        poolAddressProvider: '0x061D8e131F26512348ee5FA42e2DF1bA9d6505E9',
      },
    },
    Balancer: {
      V3: {
        vault: '0xbA1333333333a1BA1108E8412f11850A5C319bA9',
      },
    },
  },
  robinhood: {
    ...global,
    // Note: no Vesper `Swapper`, no Metronome `masterOracle` and no Pendle deployment on this chain.
    // `SwapAggregator` uses 1inch, Matcha and LI.FI.
    // LI.FI is deployed here at a chain-specific address, not the `0x1231DEB6...` used elsewhere.
    LIFI_DIAMOND: '0xB477751B76CF82d00a686A1232f5fCD772414Af3',
    // Note: this Universal Router was deployed with Ethereum mainnet params (wrong WETH9, absent
    // v2Factory/v4PoolManager, stub v3Factory) - swaps routed through it revert. Not used.
    UNISWAP_UNIVERSAL_ROUTER: '0x66a9893cC07D91D95644AEDD05D03f95e1dBA8Af',
    WETH: '0x0Bd7D308f8E1639FAb988df18A8011f41EAcAD73',
    USDG: '0x5fc5360D0400a0Fd4f2af552ADD042D716F1d168',
    USDe: '0x5d3a1Ff2b6BAb83b63cd9AD0787074081a52ef34',
    // Note: not the canonical `0xBBBB...EEFFCb` Morpho address used on the other chains
    MORPHO: '0x9D53d5E3bd5E8d4Cbfa6DB1ca238AEA02E651010',
    Synth: {},
    Vesper: {},
  },
}

const chains = {
  31337: 'mainnet',
  1: 'mainnet',
  10: 'optimism',
  8453: 'base',
  43111: 'hemi',
  9745: 'plasma',
  4663: 'robinhood',
}

const getChain = (): string => {
  const {chainId} = hre.network.config

  const chain = chains[chainId!]

  if (!chain) {
    throw Error(`No address setup for chainId ${chainId}`)
  }

  return chain
}

// eslint-disable-next-line @typescript-eslint/no-explicit-any
export const Address = (A as {[key: string]: any})[getChain()]

export default A
