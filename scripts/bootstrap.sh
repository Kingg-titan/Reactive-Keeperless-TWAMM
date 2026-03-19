#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONTRACTS_DIR="$ROOT_DIR/contracts"
LIB_DIR="$CONTRACTS_DIR/lib"

UNISWAP_V4_PERIPHERY_REPO="https://github.com/uniswap/v4-periphery"
UNISWAP_V4_PERIPHERY_COMMIT="3779387e5d296f39df543d23524b050f89a62917"
UNISWAP_V4_PERIPHERY_SHORT="3779387"
FORGE_STD_REPO="https://github.com/foundry-rs/forge-std"
FORGE_STD_REF="v1.9.7"

ensure_repo() {
  local repo_url="$1"
  local repo_dir="$2"

  if [[ -d "$repo_dir/.git" ]]; then
    git -C "$repo_dir" fetch --prune origin
  else
    rm -rf "$repo_dir"
    git clone "$repo_url" "$repo_dir"
  fi
}

echo "[bootstrap] root: $ROOT_DIR"
mkdir -p "$LIB_DIR"

# Remove legacy template libs if they exist.
rm -rf "$LIB_DIR/uniswap-hooks" "$LIB_DIR/hookmate"

ensure_repo "$FORGE_STD_REPO" "$LIB_DIR/forge-std"
git -C "$LIB_DIR/forge-std" checkout "$FORGE_STD_REF"

ensure_repo "$UNISWAP_V4_PERIPHERY_REPO" "$LIB_DIR/v4-periphery"
git -C "$LIB_DIR/v4-periphery" checkout "$UNISWAP_V4_PERIPHERY_COMMIT"

actual_commit="$(git -C "$LIB_DIR/v4-periphery" rev-parse HEAD)"
if [[ "${actual_commit:0:7}" != "$UNISWAP_V4_PERIPHERY_SHORT" ]]; then
  echo "[bootstrap] ERROR: expected v4-periphery commit prefix $UNISWAP_V4_PERIPHERY_SHORT but found $actual_commit"
  exit 1
fi

git -C "$LIB_DIR/v4-periphery" submodule sync --recursive
git -C "$LIB_DIR/v4-periphery" submodule update --init --recursive

if [[ ! -d "$LIB_DIR/v4-periphery/lib/v4-core" ]]; then
  echo "[bootstrap] ERROR: missing v4-core submodule after checkout"
  exit 1
fi

echo "[bootstrap] Uniswap v4-periphery pinned commit: $actual_commit"
echo "[bootstrap] Uniswap v4-core pinned commit: $(git -C "$LIB_DIR/v4-periphery/lib/v4-core" rev-parse HEAD)"
echo "[bootstrap] Done"
