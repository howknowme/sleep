#!/usr/bin/env bash
# Captures demo-mode screenshots from the iPhone 17 simulator.
# Usage: scripts/take-screenshots.sh [derived-data-path] [output-dir]
# Uses only synthetic demo data (no microphone, no real recordings).
set -euo pipefail

DERIVED="${1:-build/DerivedData}"
OUT="${2:-docs/screenshots}"
DEVICE="${SIMULATOR_NAME:-iPhone 17}"
BUNDLE_ID="app.nocturne.Nocturne"
mkdir -p "$OUT"

# Simulators on CI occasionally time out on the first capture; retry a few times.
shoot() {
  for attempt in 1 2 3; do
    if xcrun simctl io "$UDID" screenshot "$1"; then return 0; fi
    echo "Screenshot attempt $attempt failed, retrying…" >&2
    sleep 10
  done
  return 1
}

APP="$DERIVED/Build/Products/Debug-iphonesimulator/Nocturne.app"
if [ ! -d "$APP" ]; then
  xcodebuild build -project Nocturne.xcodeproj -scheme Nocturne \
    -destination "platform=iOS Simulator,name=$DEVICE" \
    -derivedDataPath "$DERIVED" CODE_SIGNING_ALLOWED=NO -quiet
fi

# Use a fresh, dedicated simulator so a device left busy by the test run can't stall captures.
RUNTIME=$(xcrun simctl list runtimes available -j | python3 -c "
import json,sys
rts=[r for r in json.load(sys.stdin)['runtimes'] if r['identifier'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-26')]
print(sorted(rts,key=lambda r:r['version'])[-1]['identifier'] if rts else '')")
DEVTYPE=$(xcrun simctl list devicetypes -j | python3 -c "
import json,sys
name=sys.argv[1]
print(next((d['identifier'] for d in json.load(sys.stdin)['devicetypes'] if d['name']==name),''))" "$DEVICE")
[ -n "$RUNTIME" ] && [ -n "$DEVTYPE" ] || { echo "No $DEVICE / iOS 26 runtime found" >&2; exit 1; }
UDID=$(xcrun simctl create "Nocturne Screenshots" "$DEVTYPE" "$RUNTIME")
trap 'xcrun simctl shutdown "$UDID" >/dev/null 2>&1; xcrun simctl delete "$UDID" >/dev/null 2>&1' EXIT

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
sleep 10  # let SpringBoard settle before the first capture
xcrun simctl status_bar "$UDID" override --time "23:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
xcrun simctl install "$UDID" "$APP"

for SCREEN in onboarding tonight recording report history sounds settings; do
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE_ID" -NocturneDemo YES -NocturneEphemeral YES -NocturneScreen "$SCREEN" >/dev/null
  sleep 8
  shoot "$OUT/$SCREEN.png"
  echo "Saved $OUT/$SCREEN.png"
done

# Russian localization check.
for SCREEN in tonight report history sounds settings; do
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE_ID" -AppleLanguages "(ru)" -AppleLocale ru_RU \
    -NocturneDemo YES -NocturneEphemeral YES -NocturneScreen "$SCREEN" >/dev/null
  sleep 8
  shoot "$OUT/ru-$SCREEN.png"
  echo "Saved $OUT/ru-$SCREEN.png"
done

xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
