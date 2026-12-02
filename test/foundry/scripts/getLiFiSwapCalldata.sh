#!/usr/bin/env bash

# args: chainId fromToken, fromAmount, toToken, toAddress

# Default to same chain swap
FROM_CHAIN=$1
TO_CHAIN=$1
FROM_TOKEN=$2
FROM_AMOUNT=$3
TO_TOKEN=$4
# TODO review from address
FROM_ADDRESS=$5
TO_ADDRESS=$5

# Optional parameters
SLIPPAGE="0.03"

# Construct and execute the API call
URL="https://li.quest/v1/quote?fromChain=${FROM_CHAIN}&fromToken=${FROM_TOKEN}&fromAmount=${FROM_AMOUNT}&fromAddress=${FROM_ADDRESS}&toChain=${TO_CHAIN}&toToken=${TO_TOKEN}&toAddress=${TO_ADDRESS}&slippage=${SLIPPAGE}"

# Optional API key (the anonymous tier is heavily rate limited)
HEADERS=()
if [ -n "${LIFI_API_KEY}" ]; then
  HEADERS=(-H "x-lifi-api-key: ${LIFI_API_KEY}")
fi

RESPONSE=$(curl --location -s "${HEADERS[@]}" "$URL")

TO=$(echo "$RESPONSE" | jq -r '.transactionRequest.to')
DATA=$(echo "$RESPONSE" | jq -r '.transactionRequest.data')

# Fail loudly (e.g., rate limited, no route) instead of returning undecodable output
if [ "$TO" = "null" ] || [ "$DATA" = "null" ]; then
  echo "LiFi quote failed: $RESPONSE" >&2
  exit 1
fi

# ABI encode the address and bytes using cast
OUTPUT=$(cast abi-encode "encode(address,bytes)" "$TO" "$DATA")

echo "$OUTPUT"