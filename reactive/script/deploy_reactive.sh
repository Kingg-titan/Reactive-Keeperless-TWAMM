#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

: "${REACTIVE_RPC_URL:?missing REACTIVE_RPC_URL}"
: "${REACTIVE_PRIVATE_KEY:?missing REACTIVE_PRIVATE_KEY}"
: "${REACTIVE_SYSTEM_CONTRACT:?missing REACTIVE_SYSTEM_CONTRACT}"
: "${ORIGIN_CHAIN_ID:?missing ORIGIN_CHAIN_ID}"
: "${DESTINATION_CHAIN_ID:?missing DESTINATION_CHAIN_ID}"
: "${TWAMM_HOOK:?missing TWAMM_HOOK}"
: "${PING_EMITTER:?missing PING_EMITTER}"
: "${TWAMM_ENGINE:?missing TWAMM_ENGINE}"
: "${TWAMM_EXECUTOR:?missing TWAMM_EXECUTOR}"

cd "$ROOT_DIR/contracts"

forge create \
  --rpc-url "$REACTIVE_RPC_URL" \
  --private-key "$REACTIVE_PRIVATE_KEY" \
  src/TWAMMReactive.sol:TWAMMReactive \
  --constructor-args \
  "$REACTIVE_SYSTEM_CONTRACT" \
  "$ORIGIN_CHAIN_ID" \
  "$DESTINATION_CHAIN_ID" \
  "$TWAMM_HOOK" \
  "$PING_EMITTER" \
  "$TWAMM_ENGINE" \
  "$TWAMM_EXECUTOR" \
  "${CALLBACK_GAS_LIMIT:-300000}" \
  "${MAX_SLICES_PER_HEARTBEAT:-1}"
