import {expect} from 'chai'
import hre, {ethers} from 'hardhat'
import fs from 'fs'

const getState = async (proxyAliases: string[]) => {
  const artifacts = await Promise.all(proxyAliases.map(hre.deployments.getArtifact))

  for (const a of artifacts) {
    a.abi = a.abi.filter((f) => f.stateMutability === 'view' && f.inputs.length == 0)
  }

  const state = {}

  const [signer] = await hre.ethers.getSigners()

  for (let i = 0; i < proxyAliases.length; ++i) {
    const {address} = await hre.deployments.get(`${proxyAliases[i]}_Proxy`)
    const contract = new ethers.Contract(address, artifacts[i].abi, signer)

    const s = await Promise.all(
      artifacts[i].abi.map(async (fragment) => {
        const {name: functionName} = fragment
        let value
        try {
          value = await contract[`${functionName}()`]()
        } catch {
          // set empty if view function reverts
          value = ''
        }
        return {functionName, value}
      }),
    )

    state[address] = s
  }

  return state
}

/**
 * This test script will perform a deployment and compare storage values to see if there is some inconsistency
 * It automatically gets all proxies' view functions (without arguments) for comparison
 *
 * The steps are:
 * 1- Spin up hardhat node forking the target chain (`./scripts/start-forked-node.sh`)
 * 2- Copy deployment files from the target chain to the `deployments/localhost` folder
 * 3- Execute this test against the node (`npx hardhat test test/Storage.test.ts --network localhost`)
 *
 * Note: If the deployment script changes parameters, it may end up making this test to fail
 * Use the `expect` output message to check if it's an actual storage breaking or a desired value change
 */
describe.skip('Storage', function () {
  it('should not break storage of upgradable contracts', async function () {
    const network = 'localhost'

    const proxyAliases = fs
      .readdirSync(`./deployments/${network}`)
      .filter((f) => f.includes('Proxy.json'))
      .map((f) => f.replace('_Proxy.json', ''))

    const before = await getState(proxyAliases)

    await hre.run('deploy', {network})

    const after = await getState(proxyAliases)

    expect(after).eql(before)
  })
})
