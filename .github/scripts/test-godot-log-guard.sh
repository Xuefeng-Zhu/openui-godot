#!/usr/bin/env bash
set -euo pipefail

guard="$(dirname "$0")/check-godot.sh"

check() {
  local expected=$1 message=$2 stream=$3 command_status=$4
  local output status=0
  output=$(bash "$guard" bash -c '[[ -z $1 ]] || printf "%s\n" "$1" >&"$2"; exit "$3"' \
    _ "$message" "$stream" "$command_status" 2>&1) || status=$?
  if [[ $status != "$expected" || $output != "$message" ]]; then
    printf 'Guard test failed for fd %s and command exit %s. Expected exit %s and output %q, got exit %s and output %q.\n' \
      "$stream" "$command_status" "$expected" "$message" "$status" "$output" >&2
    exit 1
  fi
}

check 1 'SCRIPT ERROR: synthetic parse failure' 1 0
check 1 'SCRIPT ERROR: synthetic parse failure' 2 0
check 1 'SCRIPT ERROR' 1 0
check 1 'ERROR: synthetic engine failure' 1 0
check 1 '  ERROR: synthetic engine failure' 2 0
check 1 'USER ERROR: synthetic assertion failure' 2 0
check 7 '' 1 7
check 7 'WARNING: synthetic warning before a nonzero exit' 1 7
check 0 'WARNING: synthetic warning mentioning ERROR: and SCRIPT ERROR' 2 0
check 0 'Suite completed' 1 0
printf 'Godot log guard self-test passed\n'
