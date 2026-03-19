#!/usr/bin/env bash
set -euo pipefail

if ! command -v jq >/dev/null 2>&1; then
  echo "jq is required"
  exit 1
fi

if [[ $# -lt 1 ]]; then
  echo "usage: $0 <broadcast-json> [broadcast-json ...]"
  exit 1
fi

explorer_for_chain() {
  case "$1" in
    1301) echo "https://sepolia.uniscan.xyz/tx/" ;;
    130) echo "https://uniscan.xyz/tx/" ;;
    84532) echo "https://sepolia.basescan.org/tx/" ;;
    5318007) echo "https://lasna.reactscan.net/tx/" ;;
    11155111) echo "https://sepolia.etherscan.io/tx/" ;;
    *) echo "" ;;
  esac
}

for file in "$@"; do
  if [[ ! -f "$file" ]]; then
    echo "missing file: $file"
    continue
  fi

  chain_id="$(jq -r '.chain' "$file")"
  explorer_prefix="$(explorer_for_chain "$chain_id")"
  echo "== $file (chain $chain_id) =="

  if [[ -z "$explorer_prefix" ]]; then
    echo "unknown explorer for chain $chain_id"
  fi

  jq -r '
    .transactions[]
    | [
        ((.contractName // "") | if length == 0 then "N/A" else . end),
        ((.function // "") | if length == 0 then "deploy" else . end),
        (.contractAddress // (.transaction.to // "N/A")),
        .hash
      ]
    | @tsv
  ' "$file" \
    | while IFS=$'\t' read -r contract_name fn_name contract_address tx_hash; do
        [[ "$tx_hash" == "null" || -z "$tx_hash" ]] && continue
        if [[ -n "$explorer_prefix" ]]; then
          echo "$contract_name $fn_name $contract_address $explorer_prefix$tx_hash"
        else
          echo "$contract_name $fn_name $contract_address $tx_hash"
        fi
      done
done
