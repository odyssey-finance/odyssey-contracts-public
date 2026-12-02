import {HardhatUserConfig} from 'hardhat/types'
import '@nomicfoundation/hardhat-toolbox'
import '@nomicfoundation/hardhat-foundry'
import 'hardhat-deploy'
import 'dotenv/config'
import './tasks/create-release'
import '@nomicfoundation/hardhat-viem'
import './tasks/impersonate'
import 'solidity-docgen'
import './tasks/deployer3'
import './tasks/update-owner-and-governor'
import 'hardhat-network-metadata'
import {execSync} from 'child_process'
import {subtask} from 'hardhat/config'
import {TASK_COMPILE_GET_REMAPPINGS} from 'hardhat/builtin-tasks/task-names'
import {parseRemappings} from '@nomicfoundation/hardhat-foundry/dist/src/foundry'

// Newer forge versions emit context-scoped remappings (`context:prefix=target`) for nested libs,
// which hardhat-foundry rejects. Hardhat doesn't support remapping contexts, so drop them.
subtask(TASK_COMPILE_GET_REMAPPINGS).setAction(async () => {
  const remappings = execSync('forge remappings', {encoding: 'utf8'})
    .split(/\r\n|\r|\n/)
    .filter((line) => !line.includes(':'))
    .join('\n')
  return parseRemappings(remappings)
})

const localhost = process.env.FORK_NODE_URL || 'http://localhost:8545'
const mainnetNodeUrl = process.env.MAINNET_NODE_URL || ''
const optimismNodeUrl = process.env.OPTIMISM_NODE_URL || ''
const baseNodeUrl = process.env.BASE_NODE_URL || ''
const hemiNodeUrl = process.env.HEMI_NODE_URL || ''
const plasmaNodeUrl = process.env.PLASMA_NODE_URL || ''
const robinhoodNodeUrl = process.env.ROBINHOOD_NODE_URL || ''

if (!process.env.OWNER) {
  throw Error("The OWNER env var wasn't set. Use SAFE address or the deployer EOA for new chain.")
}

function getChainConfig(nodeUrl: string) {
  if (nodeUrl.includes('optimism') || nodeUrl.includes('opt-mainnet')) {
    return {chainId: 10, deploy: ['deploy/optimism']}
  }

  if (nodeUrl.includes('base')) {
    return {chainId: 8453, deploy: ['deploy/base']}
  }

  if (nodeUrl.includes('hemi')) {
    return {chainId: 43111, deploy: ['deploy/hemi']}
  }

  if (nodeUrl.includes('plasma')) {
    return {chainId: 9745, deploy: ['deploy/plasma']}
  }

  if (nodeUrl.includes('robinhood')) {
    return {chainId: 4663, deploy: ['deploy/robinhood']}
  }

  if (
    nodeUrl.includes('eth.connect') ||
    nodeUrl.includes('eth-mainnet') ||
    nodeUrl.includes('mainnet') ||
    nodeUrl.includes('eth.llamarpc')
  ) {
    return {chainId: 1, deploy: ['deploy/mainnet']}
  }

  return {chainId: 31337, deploy: ['deploy/mainnet']}
}

function getFork() {
  const nodeUrl = process.env.FORK_NODE_URL
  return nodeUrl
    ? {
        initialBaseFeePerGas: 0,
        forking: {
          url: nodeUrl,
          blockNumber: process.env.FORK_BLOCK_NUMBER ? parseInt(process.env.FORK_BLOCK_NUMBER) : undefined,
        },
        chains: {
          // See: https://hardhat.org/hardhat-network/docs/guides/forking-other-networks#using-a-custom-hardfork-history
          8453: {hardforkHistory: {cancun: 1}},
          43111: {hardforkHistory: {cancun: 1}},
          9745: {hardforkHistory: {cancun: 1}},
          4663: {hardforkHistory: {cancun: 1}},
        },
        ...getChainConfig(nodeUrl),
      } // eslint-disable-next-line @typescript-eslint/no-explicit-any
    : ({} as any)
}

const accounts: [string] | undefined = process.env.DEPLOYER_PRIVATE_KEY
  ? [process.env.DEPLOYER_PRIVATE_KEY!]
  : undefined

const config: HardhatUserConfig = {
  defaultNetwork: 'hardhat',
  networks: {
    hardhat: getFork(),
    localhost: {
      accounts,
      saveDeployments: true,
      ...getChainConfig(localhost),
      autoImpersonate: true,
    },
    mainnet: {
      url: mainnetNodeUrl,
      accounts,
      ...getChainConfig(mainnetNodeUrl),
    },
    optimism: {
      url: optimismNodeUrl,
      accounts,
      ...getChainConfig(optimismNodeUrl),
    },
    base: {
      url: baseNodeUrl,
      accounts,
      ...getChainConfig(baseNodeUrl),
    },
    hemi: {
      url: hemiNodeUrl,
      accounts,
      ...getChainConfig(hemiNodeUrl),
      metadata: {
        safeApi: 'https://safe-transaction-hemi.safe.global/api',
      },
    },
    plasma: {
      url: plasmaNodeUrl,
      accounts,
      ...getChainConfig(plasmaNodeUrl),
      metadata: {
        safeApi: 'https://safe-transaction-plasma.safe.global/api',
      },
      verify: {
        etherscan: {
          apiUrl: 'https://api.routescan.io/v2/network/mainnet/evm/9745/etherscan',
        },
      },
    },
    robinhood: {
      url: robinhoodNodeUrl,
      accounts,
      ...getChainConfig(robinhoodNodeUrl),
      metadata: {
        safeApi: 'https://api.safe.global/tx-service/robinhood/api',
      },
    },
  },

  sourcify: {
    enabled: false,
  },

  // This section is used by `hardhat verify` command (not `hardhat etherscan-verify`)
  // We need this for verify `Deployer3` contract which isn't deployed using `hardhat-deploy`
  // See `tasks/deployer3.ts`
  etherscan: {
    enabled: true, // process.env.FORK_NODE_URL ? false : true,
    apiKey: process.env.ETHERSCAN_API_KEY || '',
    customChains: [
      {
        network: 'plasma',
        chainId: 9745,
        urls: {
          apiURL: 'https://api.routescan.io/v2/network/mainnet/evm/9745/etherscan',
          browserURL: 'https://plasmascan.to/',
        },
      },
      {
        network: 'robinhood',
        chainId: 4663,
        urls: {
          apiURL: 'https://robinhoodchain.blockscout.com/api',
          browserURL: 'https://robinhoodchain.blockscout.com/',
        },
      },
      {
        network: 'hemi',
        chainId: 43111,
        urls: {
          apiURL: 'https://explorer.hemi.xyz/api',
          browserURL: 'https://explorer.hemi.xyz/',
        },
      },
    ],
  },

  namedAccounts: {
    deployer: process.env.DEPLOYER || 0,
    owner: process.env.OWNER!,
  },

  paths: {sources: 'src'},

  solidity: {
    version: '0.8.29',
    settings: {
      evmVersion: 'prague',
      optimizer: {
        enabled: true,
        runs: 200,
      },
    },
  },

  mocha: {
    timeout: 400000,
  },

  docgen: {
    outputDir: './docgen',
    pages: 'files',
  },
}

export default config
