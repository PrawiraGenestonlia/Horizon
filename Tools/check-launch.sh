#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
app="${HORIZON_SIMULATOR_APP:-.build/iOS/Build/Products/Release-iphonesimulator/Horizon.app}"
bundle="$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")"
build="$(python3 -B Tools/companion.py "$app" "$bundle")"
echo "Simulator companion and widget, build $build"
artifacts=$(mktemp -d .build/launch.XXXXXX)
echo "Launch screenshots in $artifacts"
# Never install over an existing simulator or inspect a paired user's screen.
type="${1:-iPhone-17}"
sim=$(xcrun simctl create "Horizon launch check" "com.apple.CoreSimulator.SimDeviceType.$type")
cleanup() {
    xcrun simctl shutdown "$sim" >/dev/null 2>&1 || true
    xcrun simctl delete "$sim"
}
trap cleanup EXIT
xcrun simctl boot "$sim"
xcrun simctl bootstatus "$sim" -b > "$artifacts/boot.log"
xcrun simctl install "$sim" "$app"
for appearance in light dark; do
    xcrun simctl ui "$sim" appearance "$appearance"
    xcrun simctl launch --terminate-running-process "$sim" "$bundle" \
        -AppleLanguages '(en)' -AppleLocale en_US >/dev/null
    sleep 4
    xcrun simctl io "$sim" screenshot "$artifacts/$appearance.png"
done
xcrun swiftc Tools/CheckLaunch.swift -o "$artifacts/check"
# A stalled Vision service must not strand the temporary simulator.
python3 - "$artifacts" <<'PY'
from pathlib import Path
import subprocess
import sys

folder = Path(sys.argv[1])
try:
    result = subprocess.run([folder / "check", folder / "light.png", folder / "dark.png"], timeout=45)
except subprocess.TimeoutExpired:
    raise SystemExit("Launch text check timed out. Inspect both saved simulator images.")
raise SystemExit(result.returncode)
PY
