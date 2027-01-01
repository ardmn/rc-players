#!/usr/bin/env bash
# In the image: runs the test apps that build.py made, side by side, and fails if a test did or if a suite ran none.
#
#   scripts/ios-linux/run.sh OUT
set -euo pipefail

out=$1
suites=()
for app in "$out"/apps/*.app; do suites+=("$(basename "$app" .app)"); done

pids=()
for suite in "${suites[@]}"; do
  mkdir -p "$out/state/$suite"
  APKSIM_STATE="$out/state/$suite" timeout --kill-after 10 900 \
    apksim-ios-linux "$out/apps/$suite.app" > "$out/$suite.log" 2>&1 &
  pids+=($!)
done

status=0
for i in "${!suites[@]}"; do
  suite=${suites[$i]} code=0
  wait "${pids[$i]}" || code=$?
  # Swift Testing's last line: "Test run with 432 tests in 48 suites passed after 28.1 seconds with 13 known issues."
  summary=$(grep -aoE 'Test run with [0-9]+ tests? .*' "$out/$suite.log" | tail -n 1 || true)
  echo "$suite: ${summary:-no result} (exit $code)"
  if [ "$code" != 0 ] || ! [[ $summary =~ ^Test\ run\ with\ [1-9][0-9]*\ tests?\ .*passed ]]; then
    status=1
    echo "::group::$suite: what failed, and the end of its log"
    # A failure is "✘ Test name() failed" or "recorded an issue"; a known issue is neither.
    grep -aE '✘ .*(failed|recorded an issue)' "$out/$suite.log" | cut -c 1-600 | head -n 200 || true
    tail -n 60 "$out/$suite.log" | cut -c 1-600
    echo "::endgroup::"
  fi
done
exit "$status"
