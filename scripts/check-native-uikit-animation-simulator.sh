#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

. "$repo_root/scripts/simulator-boot.sh"
app="$repo_root/build/apple-player-derived-data/Build/Products/Release-iphonesimulator/Remote Compose.app"
first="${RC_NATIVE_ANIMATION_FIRST:-$repo_root/build/native-uikit-animation-a.png}"
second="${RC_NATIVE_ANIMATION_SECOND:-$repo_root/build/native-uikit-animation-b.png}"
bundle_id="ee.schimke.rcplayers.appleplayer"

if [ ! -d "$app" ]; then
  echo "expected the packaged simulator app at: $app" >&2
  exit 1
fi

minimum_os="$(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$app/Info.plist")"
devices_json="$(mktemp "${TMPDIR:-/tmp}/rc-native-animation-devices.XXXXXX")"
validator="$(mktemp -d "${TMPDIR:-/tmp}/rc-native-animation-validator.XXXXXX")"
# Set once the script changes the simulator, so the EXIT trap puts it back as it found it.
appearance_before=""
shutdown_on_exit=false
restore_simulator() {
  rm -rf "$devices_json" "$validator"
  if [ -n "$appearance_before" ]; then
    xcrun simctl ui "$udid" appearance "$appearance_before" > /dev/null 2>&1 || true
  fi
  if [ "$shutdown_on_exit" = true ]; then
    xcrun simctl shutdown "$udid" > /dev/null 2>&1 || true
  fi
}
trap restore_simulator EXIT
rc_run_bounded 120 xcrun simctl list devices available --json > "$devices_json"
device="$(python3 -c '
import json, re, sys
minimum = tuple(map(int, sys.argv[1].split(".")))
devices = []
for runtime, values in json.load(sys.stdin)["devices"].items():
    match = re.search(r"\.iOS-(\d+)-(\d+)$", runtime)
    if match and tuple(map(int, match.groups())) >= minimum:
        devices.extend(d for d in values if d.get("isAvailable") and d["name"].startswith("iPad"))
preferred = [d for d in devices if "13-inch" in d["name"]]
ordered = [d for d in devices if d["state"] == "Booted"] + preferred + devices
if not ordered:
    raise SystemExit(f"no available iPad simulator supports iOS {sys.argv[1]} or newer")
print(ordered[0]["udid"], ordered[0]["state"], sep="\t")
' "$minimum_os" < "$devices_json")"
udid="${device%%$'\t'*}"
state="${device#*$'\t'}"
if [ "$state" != "Booted" ]; then
  rc_run_bounded 300 xcrun simctl boot "$udid"
  shutdown_on_exit=true
fi
rc_await_boot "$udid"
# The validator finds the document by its white surface, which only the light appearance draws.
if [ "$(rc_run_bounded 120 xcrun simctl ui "$udid" appearance)" = dark ]; then
  appearance_before=dark
fi
rc_run_bounded 120 xcrun simctl ui "$udid" appearance light
rc_run_bounded 300 xcrun simctl install "$udid" "$app"
rc_run_bounded 120 xcrun simctl launch --terminate-running-process "$udid" "$bundle_id" \
  --native-player '--fixture=Progress'
mkdir -p "$(dirname "$first")" "$(dirname "$second")"
rc_run_bounded 300 xcrun swiftc -O "$repo_root/scripts/validate-native-uikit-animation.swift" \
  -o "$validator/validate"

# A loaded runner can present no frame for seconds, so consecutive pairs are compared until the
# document moves; a frozen player fails every pair. One pair settles the launch, five ride out a stall.
captures_after_reference=6
rc_capture_screenshot "$udid" "$first"
for attempt in $(seq "$captures_after_reference"); do
  if [ "$attempt" -gt 1 ]; then
    mv "$second" "$first"
  fi
  rc_capture_screenshot "$udid" "$second"
  validator_status=0
  "$validator/validate" "$first" "$second" || validator_status=$?
  if [ "$validator_status" -eq 0 ]; then
    exit 0
  fi
  # Exit 1 means no motion in this pair; any other code (a crash on an unreadable capture) is final.
  if [ "$validator_status" -ne 1 ]; then
    echo "animation validator failed with exit $validator_status" >&2
    exit "$validator_status"
  fi
  echo "attempt $attempt of $captures_after_reference: no document motion yet" >&2
done
echo "native animation did not move across $((captures_after_reference + 1)) captures" >&2
exit 1
