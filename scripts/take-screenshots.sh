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

UDID=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
data=json.load(sys.stdin)['devices']
name=sys.argv[1]
for runtime,devs in data.items():
    for d in devs:
        if d['name']==name and 'iOS-26' in runtime:
            print(d['udid']); sys.exit()
" "$DEVICE")
[ -n "$UDID" ] || { echo "No $DEVICE simulator with iOS 26 found" >&2; exit 1; }

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b
xcrun simctl status_bar "$UDID" override --time "23:41" --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularBars 4 || true
xcrun simctl install "$UDID" "$APP"

for SCREEN in onboarding tonight recording report history settings; do
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE_ID" -NocturneDemo YES -NocturneEphemeral YES -NocturneScreen "$SCREEN" >/dev/null
  sleep 8
  shoot "$OUT/$SCREEN.png"
  echo "Saved $OUT/$SCREEN.png"
done

# Russian localization check.
for SCREEN in tonight report history settings; do
  xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
  xcrun simctl launch "$UDID" "$BUNDLE_ID" -AppleLanguages "(ru)" -AppleLocale ru_RU \
    -NocturneDemo YES -NocturneEphemeral YES -NocturneScreen "$SCREEN" >/dev/null
  sleep 8
  shoot "$OUT/ru-$SCREEN.png"
  echo "Saved $OUT/ru-$SCREEN.png"
done

xcrun simctl terminate "$UDID" "$BUNDLE_ID" 2>/dev/null || true
