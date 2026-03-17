import fs from 'fs'
import {task} from 'hardhat/config'
import {HardhatRuntimeEnvironment} from 'hardhat/types'

task('update-owner-and-governor', 'Update owner and governor').setAction(
  async (taskArgs, hre: HardhatRuntimeEnvironment) => {
    const GNOSIS_SAFE_ADDRESS = '0xd44A3e93A256c445F17a12f35A0ffEf975ec6817'

    const {read, execute} = hre.deployments
    const {deployer} = await hre.getNamedAccounts()

    const network = hre.network.name
    const networkDir = `./deployments/${network}`

    // *Upgrader
    const ownable = fs
      .readdirSync(networkDir)
      .filter(
        (f) => f.includes('ProxyAdmin'),
        // Note: Uncomment after addressing https://github.com/bloqpriv/odyssey-contracts/issues/369
        //  || (f.includes('Executor') && !f.includes('FlashLoanExecutor'))
      )
      .map((f) => f.split('.')[0])

    ownable.push('PositionRegistry')

    for (const alias of ownable) {
      const current = await read(alias, 'owner')
      if (current != GNOSIS_SAFE_ADDRESS) {
        await execute(alias, {from: deployer, log: true}, 'transferOwnership', GNOSIS_SAFE_ADDRESS)
      }
    }
  },
)
