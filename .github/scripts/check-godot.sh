#!/usr/bin/env bash
set -e -o pipefail

log=$(mktemp)
trap 'rm -f -- "$log"' EXIT

"$@" 2>&1 | tee "$log"
if grep -Eq '^[[:space:]]*(SCRIPT ERROR([[:space:]:]|$)|USER ERROR:|ERROR:)' "$log"; then
  exit 1
fi
