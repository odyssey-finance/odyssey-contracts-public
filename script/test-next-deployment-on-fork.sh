#!/bin/bash

network=$1;

if [[ "$network" == "" ]];
then
    echo "Use: $0 <network>"
    exit
fi

if [[ "$network" != "mainnet"  && "$network" != "optimism" && "$network" != "base" && "$network" != "hemi" && "$network" != "plasma"  ]];
then
    echo "'$network' is invalid"
    exit
fi

# Prepare deployment data
cp -r deployments/$network deployments/localhost

# Impersonate accounts (e.g. multsig)
npx hardhat impersonate --network localhost

# Deployment
npx hardhat deploy --network localhost

