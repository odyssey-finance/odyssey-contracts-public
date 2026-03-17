#!/bin/bash

# Use anvil default account[0] as deployer
forge script script/DeploySamples.s.sol:DeploySamplesScript --rpc-url http://localhost:8545 --broadcast --mnemonics "test test test test test test test test test test test junk"
