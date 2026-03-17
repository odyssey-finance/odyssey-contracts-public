#!/bin/bash

source .env
anvil --fork-url $FORK_NODE_URL --fork-block-number $FORK_BLOCK_NUMBER
