#!/usr/bin/env bash

# args: chainId fromToken, fromAmount, toToken, toAddress

CHAIN_ID=$1
TOKEN_IN=$2
AMOUNT_IN=$3
TOKEN_OUT=$4
RECEIVER=$5

# Optional parameters (modify if needed)
SLIPPAGE="0.03"
ENABLE_AGGREGATOR="true"

# Construct and execute the API call
URL="https://api-v2.pendle.finance/core/v2/sdk/${CHAIN_ID}/convert?receiver=${RECEIVER}&slippage=${SLIPPAGE}&enableAggregator=${ENABLE_AGGREGATOR}&tokensIn=${TOKEN_IN}&amountsIn=${AMOUNT_IN}&tokensOut=${TOKEN_OUT}"

RESPONSE=$(curl -s "$URL")
# echo "$RESPONSE" > "$OUTPUT_FILE"

TO=$(echo "$RESPONSE" | jq -r '.routes[0].tx.to')
DATA=$(echo "$RESPONSE" | jq -r '.routes[0].tx.data')

# ABI encode the address and bytes using cast
OUTPUT=$(cast abi-encode "encode(address,bytes)" "$TO" "$DATA")

echo "$OUTPUT"