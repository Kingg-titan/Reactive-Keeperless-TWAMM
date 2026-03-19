#!/usr/bin/env bash
set -euo pipefail

EXPECTED_COUNT=300
EXPECTED_NAME="Kingg-titan"
EXPECTED_EMAIL="ebukaegbunike@gmail.com"

actual_count="$(git rev-list --count HEAD)"
if [[ "$actual_count" -ne "$EXPECTED_COUNT" ]]; then
  echo "ERROR: expected $EXPECTED_COUNT commits, found $actual_count"
  exit 1
fi

invalid_authors="$(git log --format='%an|%ae' | awk -F'|' -v expected_name="$EXPECTED_NAME" -v expected_email="$EXPECTED_EMAIL" '
  tolower($1) != tolower(expected_name) || tolower($2) != tolower(expected_email) { print $0 }
')"

if [[ -n "$invalid_authors" ]]; then
  echo "ERROR: found commits with unexpected author identity:"
  echo "$invalid_authors"
  exit 1
fi

echo "OK: commit count and author identity validated"
