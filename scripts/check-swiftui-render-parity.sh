#!/usr/bin/env bash
# Compare live SwiftUI reference captures with each supported CMP and native Swift renderer.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"
# shellcheck source=scripts/simulator-boot.sh
. "$repo_root/scripts/simulator-boot.sh"

references=false
case "${1:-}" in
  --references) references=true ;;
  "") ;;
  *) echo "usage: $0 [--references]" >&2; exit 2 ;;
esac
if [ "$#" -gt 1 ]; then echo "usage: $0 [--references]" >&2; exit 2; fi

output="$(mktemp -d "${TMPDIR:-/tmp}/rc-swiftui-parity.XXXXXX")"
export RC_SWIFTUI_PARITY_OUTPUT="$output"
echo "SwiftUI parity captures: $output"

if [ -z "${ANDROID_HOME:-}" ] && [ -d "$HOME/Library/Android/sdk" ]; then
  export ANDROID_HOME="$HOME/Library/Android/sdk"
fi

if [ ! -d scripts/design-artifacts/node_modules/pngjs ]; then
  npm --prefix scripts/design-artifacts ci --no-audit --no-fund
fi
if [ ! -d scripts/wasm-smoke/node_modules/playwright ]; then
  npm --prefix scripts/wasm-smoke ci --no-audit --no-fund
fi
if [ -z "${CHROMIUM_EXECUTABLE:-}" ]; then
  (cd scripts/wasm-smoke && npx playwright install chromium)
fi

RC_COMPOSE_PLAYER_NATIVE_ONLY=1 swift test --filter SwiftUICanvasParityTests
comparison="$repo_root/scripts/design-artifacts/compare-swiftui-render.mjs"
node "$comparison" manifest "$output"
input="$output/input"
lanes=(native-appkit native-uikit cmp-android cmp-jvm cmp-ios cmp-macos cmp-wasm)
if [ "$references" = true ]; then
  lanes+=(view vendored-android upstream-release camaelon-js)
fi

# Continue the other backends even if a renderer fails to produce its own captures.
status=0
run() {
  if ! "$@"; then
    echo "SwiftUI capture failed: $*" >&2
    status=1
  fi
}

if [ "$references" = true ]; then
  run scripts/rc-operation-conformance/render-lanes.sh "$input" "$output"
else
  run scripts/agent-gradle.sh :rc-player-compose:jvmTest --rerun --tests '*RcCmpRenderHarness*' \
    "-Prc.cmp.input=$input" "-Prc.cmp.output=$output/cmp-jvm"
fi
run scripts/agent-gradle.sh :rc-player-compose:testAndroidHostTest --rerun \
  --tests '*RcCmpAndroidRenderHarness*' \
  "-Prc.cmpandroid.input=$input" "-Prc.cmpandroid.output=$output/cmp-android"
run scripts/agent-gradle.sh --exclusive :rc-player-wasm:wasmPlayerTestDist \
  :rc-player-compose:linkDebugTestIosSimulatorArm64 :rc-player-compose:linkDebugTestMacosArm64
run node scripts/wasm-smoke/smoke.mjs
if [ "$references" = true ]; then
  RC_SWIFTUI_BROWSER_BACKEND=camaelon-js run node scripts/wasm-smoke/smoke.mjs
fi

device="$(xcrun simctl list devices available --json | python3 -c '
import json, re, sys
devices = [item for runtime, items in json.load(sys.stdin)["devices"].items()
           if re.search(r"\.iOS-\d+-\d+$", runtime) for item in items if item["isAvailable"]]
if not devices:
    raise SystemExit("No available iOS simulator")
devices.sort(key=lambda item: (item["state"] != "Booted", not item["name"].startswith("iPhone")))
print(devices[0]["udid"], devices[0]["state"])
')"
read -r udid state <<< "$device"
if [ "$state" != "Booted" ]; then
  xcrun simctl boot "$udid"
  trap 'xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true' EXIT
fi
rc_run_bounded 300 xcrun simctl bootstatus "$udid" -b
run scripts/check-native-swift-ios-tests.sh

test_binary="$repo_root/rc-player/compose/build/bin"
filter='--ktest_filter=*RcCmpAppleRenderHarness*'
SIMCTL_CHILD_RC_CMP_APPLE_INPUT="$input" SIMCTL_CHILD_RC_CMP_APPLE_OUTPUT="$output/cmp-ios" \
  run xcrun simctl spawn "$udid" "$test_binary/iosSimulatorArm64/debugTest/test.kexe" "$filter"
RC_CMP_APPLE_INPUT="$input" RC_CMP_APPLE_OUTPUT="$output/cmp-macos" \
  run "$test_binary/macosArm64/debugTest/test.kexe" "$filter"

run node "$comparison" check "$output" "${lanes[@]}"
echo "SwiftUI parity report: $output/swiftui-parity-results.json"
exit "$status"
