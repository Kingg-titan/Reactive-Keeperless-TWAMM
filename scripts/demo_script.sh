#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONTRACTS_DIR="$ROOT_DIR/contracts"
ENV_FILE="$ROOT_DIR/.env"

RUN_TS="$(date -u +%Y%m%dT%H%M%SZ)"
OUT_DIR="$ROOT_DIR/artifacts/demo/$RUN_TS"
mkdir -p "$OUT_DIR"
TX_REPORT="$OUT_DIR/tx-urls.md"

FORCE_ORIGIN_DEPLOY="${FORCE_ORIGIN_DEPLOY:-0}"
FORCE_REACTIVE_DEPLOY="${FORCE_REACTIVE_DEPLOY:-0}"
ALLOW_PARTIAL_SUBSCRIPTIONS="${ALLOW_PARTIAL_SUBSCRIPTIONS:-0}"
STRICT_REACTIVE_PROOF="${STRICT_REACTIVE_PROOF:-1}"
REACTIVE_PROOF_TIMEOUT_SECS="${REACTIVE_PROOF_TIMEOUT_SECS:-180}"
REACTIVE_PROOF_POLL_SECS="${REACTIVE_PROOF_POLL_SECS:-8}"
PROOF_HEARTBEAT_RETRIES="${PROOF_HEARTBEAT_RETRIES:-3}"

log() {
  printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"
}

phase() {
  printf '\n'
  log "==== $* ===="
}

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

require_bin() {
  command -v "$1" >/dev/null 2>&1 || fail "missing required binary: $1"
}

require_var() {
  local key="$1"
  [[ -n "${!key:-}" ]] || fail "missing env var: $key"
}

load_env() {
  [[ -f "$ENV_FILE" ]] || fail ".env not found at $ENV_FILE"
  set -a
  # shellcheck disable=SC1090
  source "$ENV_FILE"
  set +a
}

upsert_env() {
  local key="$1"
  local value="$2"
  local tmp
  tmp="$(mktemp)"

  if grep -q "^${key}=" "$ENV_FILE"; then
    awk -v k="$key" -v v="$value" '
      BEGIN { done = 0 }
      $0 ~ ("^" k "=") { print k "=" v; done = 1; next }
      { print }
      END { if (!done) print k "=" v }
    ' "$ENV_FILE" > "$tmp"
  else
    cat "$ENV_FILE" > "$tmp"
    printf '\n%s=%s\n' "$key" "$value" >> "$tmp"
  fi

  mv "$tmp" "$ENV_FILE"
}

explorer_prefix() {
  case "$1" in
    1301) echo "https://sepolia.uniscan.xyz/tx/" ;;
    130) echo "https://uniscan.xyz/tx/" ;;
    84532) echo "https://sepolia.basescan.org/tx/" ;;
    11155111) echo "https://sepolia.etherscan.io/tx/" ;;
    5318007) echo "https://lasna.reactscan.net/tx/" ;;
    *) echo "" ;;
  esac
}

to_hex_block() {
  printf '0x%x' "$1"
}

to_topic_uint256() {
  printf '0x%064x' "$1"
}

to_topic_address() {
  local addr="${1#0x}"
  addr="$(echo "$addr" | tr '[:upper:]' '[:lower:]')"
  printf '0x%064s' "$addr" | tr ' ' '0'
}

extract_unique_tx_hashes() {
  jq -r '.[].transactionHash' | awk '!seen[$0]++'
}

hex_to_dec() {
  local value="${1#\"}"
  value="${value%\"}"
  echo $((value))
}

rnk_head_number_dec() {
  local head_hex
  head_hex="$(cast rpc --rpc-url "$REACTIVE_RPC_URL" rnk_getHeadNumber "$REACT_VM_ID" | tr -d '"')"
  hex_to_dec "$head_hex"
}

collect_rnk_event_txs() {
  local from_tx_dec="$1"
  local topic0="$2"
  local topic1="${3:-}"
  local topic2="${4:-}"
  local head_dec
  local cursor
  local batch
  local batch_hex
  local from_hex
  local tx_numbers
  local tx_logs
  local tx_num
  local results_file
  local reactive_addr_lc

  reactive_addr_lc="$(echo "$TWAMM_REACTIVE" | tr '[:upper:]' '[:lower:]')"
  head_dec="$(rnk_head_number_dec)"
  cursor=$((from_tx_dec + 1))
  results_file="$(mktemp)"

  while (( cursor <= head_dec )); do
    batch=$((head_dec - cursor + 1))
    if (( batch > 200 )); then
      batch=200
    fi

    from_hex="$(printf '0x%x' "$cursor")"
    batch_hex="$(printf '0x%x' "$batch")"

    tx_numbers="$(
      cast rpc --rpc-url "$REACTIVE_RPC_URL" rnk_getTransactions "$REACT_VM_ID" "$from_hex" "$batch_hex" 2>/dev/null \
        | jq -r '.[].number' 2>/dev/null || true
    )"

    while IFS= read -r tx_num; do
      [[ -n "$tx_num" ]] || continue

      tx_logs="$(cast rpc --rpc-url "$REACTIVE_RPC_URL" rnk_getTransactionLogs "$REACT_VM_ID" "$tx_num" 2>/dev/null || echo "[]")"
      echo "$tx_logs" | jq -r \
        --arg addr "$reactive_addr_lc" \
        --arg t0 "$topic0" \
        --arg t1 "$topic1" \
        --arg t2 "$topic2" '
          .[]
          | select((.address // "" | ascii_downcase) == $addr)
          | select((.topics[0] // "" | ascii_downcase) == ($t0 | ascii_downcase))
          | select(($t1 == "") or ((.topics[1] // "" | ascii_downcase) == ($t1 | ascii_downcase)))
          | select(($t2 == "") or ((.topics[2] // "" | ascii_downcase) == ($t2 | ascii_downcase)))
          | .txHash
        ' >> "$results_file"
    done <<< "$tx_numbers"

    cursor=$((cursor + batch))
  done

  sort -u "$results_file"
  rm -f "$results_file"
}

wait_for_rnk_event() {
  local from_tx_dec="$1"
  local topic0="$2"
  local topic1="${3:-}"
  local topic2="${4:-}"
  local timeout="$5"
  local label="$6"
  local deadline
  local now
  local txs
  local count

  deadline=$(( $(date +%s) + timeout ))
  while true; do
    txs="$(collect_rnk_event_txs "$from_tx_dec" "$topic0" "$topic1" "$topic2")"
    count="$(echo "$txs" | sed '/^\s*$/d' | wc -l | tr -d ' ')"
    if [[ "$count" != "0" ]]; then
      echo "$txs"
      return 0
    fi

    now="$(date +%s)"
    if (( now >= deadline )); then
      printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$label not observed within ${timeout}s" >&2
      echo ""
      return 1
    fi
    sleep "$REACTIVE_PROOF_POLL_SECS"
  done
}

latest_broadcast() {
  local dir="$1"
  if [[ -f "$dir/run-latest.json" ]]; then
    echo "$dir/run-latest.json"
    return 0
  fi

  local latest
  latest="$(ls -1t "$dir"/run-*.json 2>/dev/null | head -n 1 || true)"
  [[ -n "$latest" ]] && echo "$latest"
}

extract_contract_address() {
  local file="$1"
  local contract="$2"
  jq -r --arg c "$contract" '.transactions[] | select(.contractName == $c and .contractAddress != null) | .contractAddress' "$file" | tail -n 1
}

has_code() {
  local rpc="$1"
  local addr="$2"
  [[ -n "$addr" && "$addr" != "null" ]] || return 1
  local code
  code="$(cast code "$addr" --rpc-url "$rpc")"
  [[ "$code" != "0x" ]]
}

narration_for_tx() {
  local contract="$1"
  local fn="$2"

  case "$contract:$fn" in
    TWAMMHook:deploy) echo "Deploy Uniswap v4 hook with before/after swap permissions" ;;
    TWAMMEngine:deploy) echo "Deploy TWAMM order state engine" ;;
    TWAMMExecutor:deploy) echo "Deploy callback-authenticated slice executor" ;;
    PingEmitter:deploy) echo "Deploy permissionless backup heartbeat emitter" ;;
    TWAMMEngine:setExecutor*) echo "Wire engine to executor" ;;
    TWAMMReactive:deploy) echo "Deploy Reactive scheduler contract on Lasna" ;;
    TWAMMReactive:retryPendingSubscriptions*) echo "Retry non-active subscriptions" ;;
    TWAMMReactive:activateSubscriptions*) echo "Strictly activate remaining subscriptions" ;;
    MockERC20:deploy) echo "Deploy demo ERC20 token used for TWAMM order input/output" ;;
    MockERC20:mint*) echo "Mint demo token balance for user flow" ;;
    MockERC20:approve*) echo "Approve TWAMMEngine to pull tokenIn for the order" ;;
    TWAMMEngine:createOrder*) echo "User creates TWAMM order with duration + interval" ;;
    PingEmitter:ping*) echo "User emits permissionless heartbeat ping" ;;
    N/A:createOrder*) echo "User creates TWAMM order with duration + interval" ;;
    N/A:ping*) echo "User emits permissionless heartbeat ping" ;;
    *:createOrder*) echo "User creates TWAMM order with duration + interval" ;;
    *:ping*) echo "User emits permissionless heartbeat ping" ;;
    *) echo "Protocol operation" ;;
  esac
}

append_tx_report() {
  local title="$1"
  local file="$2"

  [[ -f "$file" ]] || return 0

  local chain
  local prefix
  chain="$(jq -r '.chain' "$file")"
  prefix="$(explorer_prefix "$chain")"

  {
    echo "## $title"
    echo
    printf 'Chain ID: `%s`\n' "$chain"
    echo
    echo "| # | Contract | Function | Tx Hash | URL | Narration |"
    echo "|---|---|---|---|---|---|"
  } >> "$TX_REPORT"

  local i=0
  while IFS=$'\t' read -r hash contract fn; do
    i=$((i + 1))
    [[ "$hash" == "null" || -z "$hash" ]] && continue
    local function_label
    local url
    local narration

    function_label="$fn"
    [[ "$function_label" == "null" || -z "$function_label" ]] && function_label="deploy"

    url="$hash"
    [[ -n "$prefix" ]] && url="${prefix}${hash}"

    narration="$(narration_for_tx "$contract" "$function_label")"
    printf '| %s | `%s` | `%s` | `%s` | %s | %s |\n' \
      "$i" "$contract" "$function_label" "$hash" "$url" "$narration" >> "$TX_REPORT"
  done < <(jq -r '
    .transactions[]
    | [
        .hash,
        ((.contractName // "") | if length == 0 then "N/A" else . end),
        ((.function // "") | if length == 0 then "deploy" else . end)
      ]
    | @tsv
  ' "$file")

  echo >> "$TX_REPORT"
}

print_tx_urls() {
  local title="$1"
  local file="$2"

  [[ -f "$file" ]] || {
    log "No broadcast file for $title"
    return
  }

  log "$title tx URLs"
  "$ROOT_DIR/scripts/print_tx_urls.sh" "$file"
  append_tx_report "$title" "$file"
}

ensure_origin_addresses() {
  local file="$1"
  TWAMM_HOOK="$(extract_contract_address "$file" "TWAMMHook")"
  TWAMM_ENGINE="$(extract_contract_address "$file" "TWAMMEngine")"
  TWAMM_EXECUTOR="$(extract_contract_address "$file" "TWAMMExecutor")"
  PING_EMITTER="$(extract_contract_address "$file" "PingEmitter")"

  [[ -n "$TWAMM_HOOK" ]] || fail "missing TWAMMHook in origin broadcast"
  [[ -n "$TWAMM_ENGINE" ]] || fail "missing TWAMMEngine in origin broadcast"
  [[ -n "$TWAMM_EXECUTOR" ]] || fail "missing TWAMMExecutor in origin broadcast"
  [[ -n "$PING_EMITTER" ]] || fail "missing PingEmitter in origin broadcast"

  export TWAMM_HOOK TWAMM_ENGINE TWAMM_EXECUTOR PING_EMITTER

  upsert_env "TWAMM_HOOK" "$TWAMM_HOOK"
  upsert_env "TWAMM_ENGINE" "$TWAMM_ENGINE"
  upsert_env "TWAMM_EXECUTOR" "$TWAMM_EXECUTOR"
  upsert_env "PING_EMITTER" "$PING_EMITTER"

  log "Origin deployment addresses"
  log "  TWAMM_HOOK=$TWAMM_HOOK"
  log "  TWAMM_ENGINE=$TWAMM_ENGINE"
  log "  TWAMM_EXECUTOR=$TWAMM_EXECUTOR"
  log "  PING_EMITTER=$PING_EMITTER"
}

ensure_reactive_address() {
  local file="$1"
  TWAMM_REACTIVE="$(extract_contract_address "$file" "TWAMMReactive")"
  [[ -n "$TWAMM_REACTIVE" ]] || fail "missing TWAMMReactive in reactive broadcast"
  export TWAMM_REACTIVE
  upsert_env "TWAMM_REACTIVE" "$TWAMM_REACTIVE"
  log "Reactive deployment address"
  log "  TWAMM_REACTIVE=$TWAMM_REACTIVE"
}

phase "Phase 0: Preflight + Context Validation"
require_bin forge
require_bin cast
require_bin jq

load_env

REACTIVE_INTEGRATED=0
if [[ -f "$CONTRACTS_DIR/src/TWAMMReactive.sol" || -f "$ROOT_DIR/reactive/src/TWAMMReactive.sol" ]]; then
  REACTIVE_INTEGRATED=1
fi

require_var SEPOLIA_RPC_URL
require_var SEPOLIA_PRIVATE_KEY
require_var SEPOLIA_POOL_MANAGER
require_var SEPOLIA_CALLBACK_PROXY
require_var REACT_VM_ID
require_var ORIGIN_CHAIN_ID
require_var DESTINATION_CHAIN_ID

if [[ "$REACTIVE_INTEGRATED" -eq 1 ]]; then
  require_var REACTIVE_RPC_URL
  require_var REACTIVE_PRIVATE_KEY
  require_var REACTIVE_SYSTEM_CONTRACT
fi

ORIGIN_CHAIN_RUNTIME="$(cast chain-id --rpc-url "$SEPOLIA_RPC_URL")"
log "Origin chain runtime ID: $ORIGIN_CHAIN_RUNTIME"
log "Expected ORIGIN_CHAIN_ID: $ORIGIN_CHAIN_ID"

if [[ "$ORIGIN_CHAIN_RUNTIME" != "$ORIGIN_CHAIN_ID" ]]; then
  fail "origin chain mismatch (rpc=$ORIGIN_CHAIN_RUNTIME env=$ORIGIN_CHAIN_ID)"
fi

if has_code "$SEPOLIA_RPC_URL" "$SEPOLIA_CALLBACK_PROXY"; then
  log "Callback proxy code detected at $SEPOLIA_CALLBACK_PROXY"
else
  fail "callback proxy has no code on origin chain: $SEPOLIA_CALLBACK_PROXY"
fi

if [[ "$REACTIVE_INTEGRATED" -eq 1 ]]; then
  REACTIVE_CHAIN_RUNTIME="$(cast chain-id --rpc-url "$REACTIVE_RPC_URL")"
  log "Reactive chain runtime ID: $REACTIVE_CHAIN_RUNTIME"
fi

phase "Phase 1: Deterministic Local Proof (User Perspective: sanity before spending gas)"
(
  cd "$CONTRACTS_DIR"
  forge test --match-test testEndToEndLifecycleProgressesToCompletion -vv
) | tee "$OUT_DIR/phase1_local_e2e.log"

phase "Phase 2: Coverage + Fuzz Proof (User Perspective: deterministic math and safety invariants)"
(
  cd "$CONTRACTS_DIR"
  forge coverage
) | tee "$OUT_DIR/phase2_coverage.log"

if ! grep -Eq 'Total[[:space:]]+\|[[:space:]]+100\.00%.*100\.00%.*100\.00%.*100\.00%' "$OUT_DIR/phase2_coverage.log"; then
  fail "forge coverage summary is not 100%"
fi

phase "Phase 3: Origin Deployment on Unichain Sepolia (User Perspective: protocol stack goes live)"
ORIGIN_DIR="$CONTRACTS_DIR/broadcast/DeploySepolia.s.sol/$SEPOLIA_CHAIN_ID"
ORIGIN_BROADCAST="$(latest_broadcast "$ORIGIN_DIR" || true)"

origin_needs_deploy=1
if [[ -n "$ORIGIN_BROADCAST" && "$FORCE_ORIGIN_DEPLOY" != "1" ]]; then
  tmp_hook="$(extract_contract_address "$ORIGIN_BROADCAST" "TWAMMHook")"
  tmp_engine="$(extract_contract_address "$ORIGIN_BROADCAST" "TWAMMEngine")"
  tmp_executor="$(extract_contract_address "$ORIGIN_BROADCAST" "TWAMMExecutor")"
  tmp_ping="$(extract_contract_address "$ORIGIN_BROADCAST" "PingEmitter")"
  if has_code "$SEPOLIA_RPC_URL" "$tmp_hook" \
    && has_code "$SEPOLIA_RPC_URL" "$tmp_engine" \
    && has_code "$SEPOLIA_RPC_URL" "$tmp_executor" \
    && has_code "$SEPOLIA_RPC_URL" "$tmp_ping"; then
    origin_needs_deploy=0
    log "Reusing existing origin deployment from $ORIGIN_BROADCAST"
  fi
fi

if [[ "$origin_needs_deploy" -eq 1 ]]; then
  (
    cd "$CONTRACTS_DIR"
    forge script script/DeploySepolia.s.sol:DeploySepoliaScript \
      --rpc-url "$SEPOLIA_RPC_URL" \
      --broadcast --slow -vv
  ) | tee "$OUT_DIR/phase3_origin_deploy.log"

  ORIGIN_BROADCAST="$(latest_broadcast "$ORIGIN_DIR")"
fi

[[ -n "$ORIGIN_BROADCAST" ]] || fail "failed to locate origin broadcast output"
ensure_origin_addresses "$ORIGIN_BROADCAST"
print_tx_urls "Origin Deploy" "$ORIGIN_BROADCAST"

phase "Phase 4: Reactive Deployment on Lasna + Subscription Activation"
REACTIVE_BROADCAST_DIR="$CONTRACTS_DIR/broadcast/DeployReactive.s.sol/$REACTIVE_CHAIN_ID"
REACTIVE_BROADCAST="$(latest_broadcast "$REACTIVE_BROADCAST_DIR" || true)"

reactive_needs_deploy=1
if [[ "$REACTIVE_INTEGRATED" -eq 1 && -n "$REACTIVE_BROADCAST" && "$FORCE_REACTIVE_DEPLOY" != "1" ]]; then
  existing_reactive_addr="$(extract_contract_address "$REACTIVE_BROADCAST" "TWAMMReactive")"
  existing_origin_arg="$(
    jq -r '
      .transactions[]
      | select(.contractName == "TWAMMReactive" and .transactionType == "CREATE")
      | .arguments[1]
    ' "$REACTIVE_BROADCAST" | tail -n 1
  )"
  existing_hook_arg="$(
    jq -r '
      .transactions[]
      | select(.contractName == "TWAMMReactive" and .transactionType == "CREATE")
      | .arguments[3]
    ' "$REACTIVE_BROADCAST" | tail -n 1 | tr '[:upper:]' '[:lower:]'
  )"
  current_hook="$(echo "$TWAMM_HOOK" | tr '[:upper:]' '[:lower:]')"

  if has_code "$REACTIVE_RPC_URL" "$existing_reactive_addr" \
    && [[ "$existing_origin_arg" == "$ORIGIN_CHAIN_ID" ]] \
    && [[ "$existing_hook_arg" == "$current_hook" ]]; then
    reactive_needs_deploy=0
    TWAMM_REACTIVE="$existing_reactive_addr"
    export TWAMM_REACTIVE
    log "Reusing existing reactive deployment from $REACTIVE_BROADCAST"
  fi
fi

if [[ "$REACTIVE_INTEGRATED" -eq 1 && "$reactive_needs_deploy" -eq 1 ]]; then
  (
    cd "$CONTRACTS_DIR"
    forge script script/DeployReactive.s.sol:DeployReactiveScript \
      --rpc-url "$REACTIVE_RPC_URL" \
      --broadcast \
      --gas-estimate-multiplier 300 -vv
  ) | tee "$OUT_DIR/phase4_reactive_deploy.log"

  REACTIVE_BROADCAST="$(latest_broadcast "$REACTIVE_BROADCAST_DIR")"
fi

if [[ "$REACTIVE_INTEGRATED" -eq 1 ]]; then
  [[ -n "$REACTIVE_BROADCAST" ]] || fail "failed to locate reactive broadcast output"
  ensure_reactive_address "$REACTIVE_BROADCAST"
  print_tx_urls "Reactive Deploy" "$REACTIVE_BROADCAST"

  subscriptions_active="$(cast call "$TWAMM_REACTIVE" "subscriptionsActive()(bool)" --rpc-url "$REACTIVE_RPC_URL")"
  pending_subs="$(cast call "$TWAMM_REACTIVE" "pendingSubscriptions()(uint256)" --rpc-url "$REACTIVE_RPC_URL")"
  subscriptions_bitmap="$(cast call "$TWAMM_REACTIVE" "subscriptionsBitmap()(uint256)" --rpc-url "$REACTIVE_RPC_URL")"

  log "Reactive subscription state before activation"
  log "  subscriptionsActive=$subscriptions_active"
  log "  pendingSubscriptions=$pending_subs"
  log "  subscriptionsBitmap=$subscriptions_bitmap"

  if [[ "$pending_subs" != "0" ]]; then
    (
      cd "$CONTRACTS_DIR"
      forge script script/ActivateReactiveSubscriptions.s.sol:ActivateReactiveSubscriptionsScript \
        --rpc-url "$REACTIVE_RPC_URL" \
        --broadcast \
        --gas-estimate-multiplier 300 -vv
    ) | tee "$OUT_DIR/phase4_reactive_activate.log"

    ACT_BROADCAST_DIR="$CONTRACTS_DIR/broadcast/ActivateReactiveSubscriptions.s.sol/$REACTIVE_CHAIN_ID"
    ACT_BROADCAST="$(latest_broadcast "$ACT_BROADCAST_DIR" || true)"
    [[ -n "$ACT_BROADCAST" ]] && print_tx_urls "Reactive Activation" "$ACT_BROADCAST"

    subscriptions_active="$(cast call "$TWAMM_REACTIVE" "subscriptionsActive()(bool)" --rpc-url "$REACTIVE_RPC_URL")"
    pending_subs="$(cast call "$TWAMM_REACTIVE" "pendingSubscriptions()(uint256)" --rpc-url "$REACTIVE_RPC_URL")"
    subscriptions_bitmap="$(cast call "$TWAMM_REACTIVE" "subscriptionsBitmap()(uint256)" --rpc-url "$REACTIVE_RPC_URL")"

    log "Reactive subscription state after activation"
    log "  subscriptionsActive=$subscriptions_active"
    log "  pendingSubscriptions=$pending_subs"
    log "  subscriptionsBitmap=$subscriptions_bitmap"
  fi

  if [[ "$pending_subs" != "0" && "$ALLOW_PARTIAL_SUBSCRIPTIONS" != "1" ]]; then
    fail "reactive subscriptions are still pending ($pending_subs); set ALLOW_PARTIAL_SUBSCRIPTIONS=1 to continue"
  fi
fi

phase "Phase 5: User Journey on Unichain (Create Order + Trigger Heartbeat)"
if [[ "$REACTIVE_INTEGRATED" -eq 1 ]]; then
  REACTIVE_PROOF_FROM_TX_NUMBER_DEC="$(rnk_head_number_dec)"
  log "Reactive proof starts from Lasna RVM tx number: $REACTIVE_PROOF_FROM_TX_NUMBER_DEC"
fi

(
  cd "$CONTRACTS_DIR"
  forge script script/DemoOrderLifecycle.s.sol:DemoOrderLifecycleScript \
    --rpc-url "$SEPOLIA_RPC_URL" \
    --broadcast --slow -vv
) | tee "$OUT_DIR/phase5_user_demo.log"

DEMO_BROADCAST_DIR="$CONTRACTS_DIR/broadcast/DemoOrderLifecycle.s.sol/$SEPOLIA_CHAIN_ID"
DEMO_BROADCAST="$(latest_broadcast "$DEMO_BROADCAST_DIR")"
[[ -n "$DEMO_BROADCAST" ]] || fail "failed to locate demo order broadcast"

print_tx_urls "User Demo Flow" "$DEMO_BROADCAST"

ORDER_CREATED_TOPIC="$(cast keccak "OrderCreated(bytes32,address,bytes32,address,address,uint256,uint256,uint256,uint256)")"
DEMO_CREATE_ORDER_TX="$(
  jq -r '
    .transactions[]
    | select(((.function // "") | startswith("createOrder(")))
    | .hash
  ' "$DEMO_BROADCAST" | tail -n 1
)"

DEMO_ORDER_ID=""
DEMO_POOL_ID=""

if [[ -n "$DEMO_CREATE_ORDER_TX" && "$DEMO_CREATE_ORDER_TX" != "null" ]]; then
  ENGINE_ADDR_LC="$(echo "$TWAMM_ENGINE" | tr '[:upper:]' '[:lower:]')"
  ORDER_CREATED_TOPIC_LC="$(echo "$ORDER_CREATED_TOPIC" | tr '[:upper:]' '[:lower:]')"
  ORDER_RECEIPT_JSON="$(cast receipt "$DEMO_CREATE_ORDER_TX" --rpc-url "$SEPOLIA_RPC_URL" --json)"

  DEMO_ORDER_ID="$(
    echo "$ORDER_RECEIPT_JSON" | jq -r \
      --arg eng "$ENGINE_ADDR_LC" \
      --arg t0 "$ORDER_CREATED_TOPIC_LC" '
        .logs[]
        | select((.address | ascii_downcase) == $eng)
        | select((.topics[0] | ascii_downcase) == $t0)
        | .topics[1]
      ' | tail -n 1
  )"

  DEMO_POOL_ID="$(
    echo "$ORDER_RECEIPT_JSON" | jq -r \
      --arg eng "$ENGINE_ADDR_LC" \
      --arg t0 "$ORDER_CREATED_TOPIC_LC" '
        .logs[]
        | select((.address | ascii_downcase) == $eng)
        | select((.topics[0] | ascii_downcase) == $t0)
        | .topics[3]
      ' | tail -n 1
  )"
fi

if [[ -z "$DEMO_ORDER_ID" || "$DEMO_ORDER_ID" == "null" ]]; then
  DEMO_ORDER_ID="$(awk '/Demo orderId:/{getline; print $1}' "$OUT_DIR/phase5_user_demo.log" | tail -n 1)"
fi
if [[ -z "$DEMO_POOL_ID" || "$DEMO_POOL_ID" == "null" ]]; then
  DEMO_POOL_ID="$(awk '/Demo poolId:/{getline; print $1}' "$OUT_DIR/phase5_user_demo.log" | tail -n 1)"
fi

if [[ -n "$DEMO_ORDER_ID" ]]; then
  progress_bps="$(cast call "$TWAMM_ENGINE" "progressBps(bytes32)(uint256)" "$DEMO_ORDER_ID" --rpc-url "$SEPOLIA_RPC_URL")"
  latest_ts="$(cast block latest --field timestamp --rpc-url "$SEPOLIA_RPC_URL")"
  due_amount="$(cast call "$TWAMM_ENGINE" "computeDueAmount(bytes32,uint256)(uint256)" "$DEMO_ORDER_ID" "$latest_ts" --rpc-url "$SEPOLIA_RPC_URL")"

  log "Live order state snapshot"
  log "  orderId=$DEMO_ORDER_ID"
  log "  poolId=$DEMO_POOL_ID"
  log "  progressBps=$progress_bps"
  log "  dueAmountNow=$due_amount"
fi

if [[ "$REACTIVE_INTEGRATED" -eq 1 && -n "${DEMO_ORDER_ID:-}" ]]; then
  phase "Phase 5B: Reactive Runtime Proof (Lasna event-level integration evidence)"
  ORDER_TRACKED_TOPIC="$(cast keccak "OrderTracked(bytes32,bytes32,uint256,uint256,uint256)")"
  EXECUTION_REQUESTED_TOPIC="$(cast keccak "ExecutionRequested(bytes32,bytes32,uint64,uint256,uint256)")"
  CALLBACK_TOPIC="$(cast keccak "Callback(uint256,address,uint64,bytes)")"
  DEST_CHAIN_TOPIC="$(to_topic_uint256 "$DESTINATION_CHAIN_ID")"
  EXECUTOR_TOPIC="$(to_topic_address "$TWAMM_EXECUTOR")"

  ORDER_TRACKED_TXS="$(
    wait_for_rnk_event \
      "$REACTIVE_PROOF_FROM_TX_NUMBER_DEC" \
      "$ORDER_TRACKED_TOPIC" \
      "$DEMO_ORDER_ID" \
      "" \
      "$REACTIVE_PROOF_TIMEOUT_SECS" \
      "OrderTracked($DEMO_ORDER_ID)" || true
  )"
  ORDER_TRACKED_COUNT="$(echo "$ORDER_TRACKED_TXS" | sed '/^\s*$/d' | wc -l | tr -d ' ')"
  log "OrderTracked events observed on Lasna: $ORDER_TRACKED_COUNT"

  PROOF_PING_TXS=()
  EXECUTION_REQUESTED_TXS="$(collect_rnk_event_txs "$REACTIVE_PROOF_FROM_TX_NUMBER_DEC" "$EXECUTION_REQUESTED_TOPIC" "$DEMO_ORDER_ID")"
  EXECUTION_REQUESTED_COUNT="$(echo "$EXECUTION_REQUESTED_TXS" | sed '/^\s*$/d' | wc -l | tr -d ' ')"
  CALLBACK_TXS="$(collect_rnk_event_txs "$REACTIVE_PROOF_FROM_TX_NUMBER_DEC" "$CALLBACK_TOPIC" "$DEST_CHAIN_TOPIC" "$EXECUTOR_TOPIC")"
  CALLBACK_COUNT="$(echo "$CALLBACK_TXS" | sed '/^\s*$/d' | wc -l | tr -d ' ')"

  if [[ "$ORDER_TRACKED_COUNT" != "0" && "$EXECUTION_REQUESTED_COUNT" == "0" && "$CALLBACK_COUNT" == "0" ]]; then
    for attempt in $(seq 1 "$PROOF_HEARTBEAT_RETRIES"); do
      log "Proof heartbeat attempt $attempt/$PROOF_HEARTBEAT_RETRIES"
      ping_out="$(cast send --async "$PING_EMITTER" "ping(bytes32)" "$DEMO_POOL_ID" --private-key "$SEPOLIA_PRIVATE_KEY" --rpc-url "$SEPOLIA_RPC_URL")"
      proof_ping_tx="$(echo "$ping_out" | rg -o "0x[a-fA-F0-9]{64}" | head -n 1)"
      if [[ -n "$proof_ping_tx" ]]; then
        PROOF_PING_TXS+=("$proof_ping_tx")
        log "Proof ping tx: $(explorer_prefix "$SEPOLIA_CHAIN_ID")$proof_ping_tx"
        cast receipt "$proof_ping_tx" --rpc-url "$SEPOLIA_RPC_URL" >/dev/null
      fi

      EXECUTION_REQUESTED_TXS="$(collect_rnk_event_txs "$REACTIVE_PROOF_FROM_TX_NUMBER_DEC" "$EXECUTION_REQUESTED_TOPIC" "$DEMO_ORDER_ID")"
      EXECUTION_REQUESTED_COUNT="$(echo "$EXECUTION_REQUESTED_TXS" | sed '/^\s*$/d' | wc -l | tr -d ' ')"
      CALLBACK_TXS="$(collect_rnk_event_txs "$REACTIVE_PROOF_FROM_TX_NUMBER_DEC" "$CALLBACK_TOPIC" "$DEST_CHAIN_TOPIC" "$EXECUTOR_TOPIC")"
      CALLBACK_COUNT="$(echo "$CALLBACK_TXS" | sed '/^\s*$/d' | wc -l | tr -d ' ')"

      if [[ "$EXECUTION_REQUESTED_COUNT" != "0" || "$CALLBACK_COUNT" != "0" ]]; then
        break
      fi

      sleep "$REACTIVE_PROOF_POLL_SECS"
    done
  fi

  if [[ "$EXECUTION_REQUESTED_COUNT" == "0" && "$CALLBACK_COUNT" == "0" && "$ORDER_TRACKED_COUNT" != "0" ]]; then
    exec_wait_tx="$(
      wait_for_rnk_event \
        "$REACTIVE_PROOF_FROM_TX_NUMBER_DEC" \
        "$EXECUTION_REQUESTED_TOPIC" \
        "$DEMO_ORDER_ID" \
        "" \
        "$REACTIVE_PROOF_TIMEOUT_SECS" \
        "ExecutionRequested($DEMO_ORDER_ID)" || true
    )"
    if [[ -n "$exec_wait_tx" ]]; then
      EXECUTION_REQUESTED_TXS="$(printf '%s\n%s\n' "$EXECUTION_REQUESTED_TXS" "$exec_wait_tx" | sed '/^\s*$/d' | awk '!seen[$0]++')"
      EXECUTION_REQUESTED_COUNT="$(echo "$EXECUTION_REQUESTED_TXS" | sed '/^\s*$/d' | wc -l | tr -d ' ')"
    fi

    cb_wait_tx="$(
      wait_for_rnk_event \
        "$REACTIVE_PROOF_FROM_TX_NUMBER_DEC" \
        "$CALLBACK_TOPIC" \
        "$DEST_CHAIN_TOPIC" \
        "$EXECUTOR_TOPIC" \
        "$REACTIVE_PROOF_TIMEOUT_SECS" \
        "Callback(chain=$DESTINATION_CHAIN_ID,executor=$TWAMM_EXECUTOR)" || true
    )"
    if [[ -n "$cb_wait_tx" ]]; then
      CALLBACK_TXS="$(printf '%s\n%s\n' "$CALLBACK_TXS" "$cb_wait_tx" | sed '/^\s*$/d' | awk '!seen[$0]++')"
      CALLBACK_COUNT="$(echo "$CALLBACK_TXS" | sed '/^\s*$/d' | wc -l | tr -d ' ')"
    fi
  fi

  # Normalize empty values so report loops work without conditionals.
  [[ -n "$ORDER_TRACKED_TXS" ]] || ORDER_TRACKED_TXS=""
  [[ -n "$EXECUTION_REQUESTED_TXS" ]] || EXECUTION_REQUESTED_TXS=""
  [[ -n "$CALLBACK_TXS" ]] || CALLBACK_TXS=""

  # Keep these initialized for summary + strict checks.
  EXECUTION_REQUESTED_COUNT=0
  CALLBACK_COUNT=0
  EXECUTION_REQUESTED_COUNT="$(echo "$EXECUTION_REQUESTED_TXS" | sed '/^\s*$/d' | wc -l | tr -d ' ')"
  CALLBACK_COUNT="$(echo "$CALLBACK_TXS" | sed '/^\s*$/d' | wc -l | tr -d ' ')"

  {
    echo "## Reactive Runtime Proof"
    echo
    printf 'Chain ID: `%s`\n' "$REACTIVE_CHAIN_ID"
    echo
    echo "| # | Source | Event/Action | Tx Hash | URL | Narration |"
    echo "|---|---|---|---|---|---|"
  } >> "$TX_REPORT"

  proof_idx=0
  while IFS= read -r tx; do
    [[ -z "$tx" ]] && continue
    proof_idx=$((proof_idx + 1))
    printf '| %s | `Reactive` | `OrderTracked(orderId)` | `%s` | %s | Reactive VM ingested `OrderCreated` for demo order |\n' \
      "$proof_idx" "$tx" "$(explorer_prefix "$REACTIVE_CHAIN_ID")$tx" >> "$TX_REPORT"
  done <<< "$ORDER_TRACKED_TXS"

  for tx in "${PROOF_PING_TXS[@]-}"; do
    [[ -z "$tx" ]] && continue
    proof_idx=$((proof_idx + 1))
    printf '| %s | `Origin` | `PingEmitter.ping(bytes32)` | `%s` | %s | Additional heartbeat emitted to force runtime scheduling proof |\n' \
      "$proof_idx" "$tx" "$(explorer_prefix "$SEPOLIA_CHAIN_ID")$tx" >> "$TX_REPORT"
  done

  while IFS= read -r tx; do
    [[ -z "$tx" ]] && continue
    proof_idx=$((proof_idx + 1))
    printf '| %s | `Reactive` | `ExecutionRequested(orderId,...)` | `%s` | %s | Reactive scheduler determined due slice and requested callback |\n' \
      "$proof_idx" "$tx" "$(explorer_prefix "$REACTIVE_CHAIN_ID")$tx" >> "$TX_REPORT"
  done <<< "$EXECUTION_REQUESTED_TXS"

  while IFS= read -r tx; do
    [[ -z "$tx" ]] && continue
    proof_idx=$((proof_idx + 1))
    printf '| %s | `Reactive` | `Callback(chain,executor,gas,payload)` | `%s` | %s | Callback payload emitted by Reactive VM toward destination executor |\n' \
      "$proof_idx" "$tx" "$(explorer_prefix "$REACTIVE_CHAIN_ID")$tx" >> "$TX_REPORT"
  done <<< "$CALLBACK_TXS"

  if [[ "$proof_idx" -eq 0 ]]; then
    echo '| 1 | `Reactive` | `No runtime events captured` | `N/A` | N/A | No Lasna runtime evidence found in polling window |' >> "$TX_REPORT"
  fi
  echo >> "$TX_REPORT"

  log "Reactive proof summary"
  log "  OrderTracked events: $ORDER_TRACKED_COUNT"
  log "  ExecutionRequested events: $EXECUTION_REQUESTED_COUNT"
  log "  Callback events: $CALLBACK_COUNT"

  if [[ "$STRICT_REACTIVE_PROOF" == "1" ]]; then
    if [[ "$ORDER_TRACKED_COUNT" == "0" ]]; then
      fail "reactive proof failed: no OrderTracked event observed on Lasna for order $DEMO_ORDER_ID"
    fi
    if [[ "$EXECUTION_REQUESTED_COUNT" == "0" && "$CALLBACK_COUNT" == "0" ]]; then
      fail "reactive proof failed: no ExecutionRequested/Callback event observed on Lasna for order $DEMO_ORDER_ID"
    fi
  fi
fi

phase "Phase 6: Summary"
log "Demo artifacts directory: $OUT_DIR"
log "Tx report: $TX_REPORT"
log "Updated .env with latest deployment addresses"

cat <<SUMMARY

==================== DEMO SUMMARY ====================
Origin chain (Unichain Sepolia $SEPOLIA_CHAIN_ID):
- TWAMMHook:     $TWAMM_HOOK
- TWAMMEngine:   $TWAMM_ENGINE
- TWAMMExecutor: $TWAMM_EXECUTOR
- PingEmitter:   $PING_EMITTER

Reactive chain (Lasna $REACTIVE_CHAIN_ID):
- TWAMMReactive: ${TWAMM_REACTIVE:-N/A}

User-flow proof:
- Demo order ID: ${DEMO_ORDER_ID:-N/A}
- Demo pool ID:  ${DEMO_POOL_ID:-N/A}

All broadcast tx URLs + narrations were written to:
- $TX_REPORT
======================================================

SUMMARY
