#!/usr/bin/env bash
set -euo pipefail

TARGET_COMMIT_PREFIX="3779387"
REPO_DIR="contracts/lib/v4-periphery"

if [[ ! -d "$REPO_DIR/.git" ]]; then
  echo "ERROR: $REPO_DIR is missing; run ./scripts/bootstrap.sh first"
  exit 1
fi

actual="$(git -C "$REPO_DIR" rev-parse HEAD)"
if [[ "${actual:0:7}" != "$TARGET_COMMIT_PREFIX" ]]; then
  echo "ERROR: expected commit prefix $TARGET_COMMIT_PREFIX, got $actual"
  exit 1
fi

echo "OK: v4-periphery pinned at $actual"
