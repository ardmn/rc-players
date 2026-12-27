#!/usr/bin/env bash
# Runs every demo, each checking what it claims. With a directory, keeps what each printed there.
#
#   rc-tools/demos/run-all.sh [DIRECTORY]
set -uo pipefail
cd "$(dirname "$0")"
keep=${1:-}
[[ -z "$keep" ]] || mkdir -p "$keep"
failed=()
for demo in *.sh; do
  name=${demo%.sh}
  [[ "$name" != lib && "$name" != run-all ]] || continue
  if output=$("./$demo" 2>&1); then echo "ok      $name"; else
    echo "FAILED  $name"
    echo "$output" | tail -20
    failed+=("$name")
  fi
  [[ -z "$keep" ]] || echo "$output" > "$keep/$name.txt"
done
[[ ${#failed[@]} -eq 0 ]] || { echo "${#failed[@]} failed: ${failed[*]}"; exit 1; }
