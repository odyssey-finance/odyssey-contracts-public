#!/usr/bin/env bash

# args: buyToken sellAmount chainId sellToken taker
BUY_TOKEN=$1
SELL_AMOUNT=$2
CHAIN_ID=$3
SELL_TOKEN=$4
TAKER=$5


# API key from env
API_KEY=${MATCHA_OX_API_KEY}

URL="https://api.0x.org/swap/allowance-holder/quote?buyToken=${BUY_TOKEN}&chainId=${CHAIN_ID}&sellAmount=${SELL_AMOUNT}&sellToken=${SELL_TOKEN}&taker=${TAKER}"


RESPONSE=$(curl -s -H "0x-api-key: $API_KEY" -H "0x-version: v2" "$URL")
TO=$(echo "$RESPONSE" | jq -r '.transaction.to')
DATA=$(echo "$RESPONSE" | jq -r '.transaction.data')

# ABI encode the address and bytes using cast
OUTPUT=$(cast abi-encode "encode(address,bytes)" "$TO" "$DATA")

echo "$OUTPUT"