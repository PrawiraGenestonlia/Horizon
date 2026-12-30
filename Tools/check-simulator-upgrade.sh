#!/bin/bash
# Exercise an in-place companion upgrade without touching a customer's device or data.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
umask 077
old=${1:?Pass a previous iOS simulator .app built from this project}
new=${2:-.build/iOS/Build/Products/Release-iphonesimulator/Horizon.app}
bundle="$(plutil -extract CFBundleIdentifier raw "$old/Info.plist")"
before="$(plutil -extract CFBundleVersion raw "$old/Info.plist")"
after="$(plutil -extract CFBundleVersion raw "$new/Info.plist")"
if [[ ! "$before" =~ ^[0-9]+$ || ! "$after" =~ ^[0-9]+$ ]] || (( after <= before )); then
    echo "Supply two builds in ascending order." >&2
    exit 2
fi
verify() {
    local product="$1" version="$2" found
    found="$(python3 Tools/companion.py "$product" "$bundle")" || return 1
    test "$found" = "$version"
}
verify "$old" "$before"
verify "$new" "$after"
artifacts=$(mktemp -d .build/upgrade.XXXXXX)
xcrun swiftc Tools/CheckLaunch.swift -o "$artifacts/check"
sim=$(xcrun simctl create "Horizon upgrade check" "com.apple.CoreSimulator.SimDeviceType.${3:-iPhone-17e}")
cleanup() {
    xcrun simctl shutdown "$sim" >/dev/null 2>&1 || true
    xcrun simctl delete "$sim"
}
trap cleanup EXIT
xcrun simctl boot "$sim"
xcrun simctl bootstatus "$sim" -b > "$artifacts/boot.log"
open_installed() {
    local version="$1" label="$2"
    verify "$(xcrun simctl get_app_container "$sim" "$bundle" app)" "$version"
    xcrun simctl launch "$sim" "$bundle" -AppleLanguages '(en)' -AppleLocale en_US >/dev/null
    sleep 5
    xcrun simctl io "$sim" screenshot "$artifacts/$label.png"
    xcrun simctl terminate "$sim" "$bundle"
}
xcrun simctl install "$sim" "$old"
open_installed "$before" "$before"
marker="Library/Application Support/upgrade-check"
first="$(xcrun simctl get_app_container "$sim" "$bundle" data)"
mkdir -p "$first/Library/Application Support"
printf '%s' "$before" > "$first/$marker"
check_data() {
    local folder
    folder="$(xcrun simctl get_app_container "$sim" "$bundle" data)"
    test "$(cat "$folder/$marker")" = "$before"
}
# Only a temporary fixture lacks an executable. Neither input is modified.
# Check the previous binary and widget are still usable after rejection.
mkdir -p "$artifacts/Incomplete.app/PlugIns"
cp "$new/Info.plist" "$artifacts/Incomplete.app/Info.plist"
ditto "$new/PlugIns/HorizonHealth.appex" "$artifacts/Incomplete.app/PlugIns/HorizonHealth.appex"
if verify "$artifacts/Incomplete.app" "$after" > "$artifacts/rejection.log" 2>&1; then
    echo "Preflight unexpectedly accepted an incomplete update." >&2
    exit 1
fi
grep -q 'Missing app or widget executable' "$artifacts/rejection.log"
open_installed "$before" "after-rejection"
check_data
xcrun simctl install "$sim" "$new"
verify "$(xcrun simctl get_app_container "$sim" "$bundle" app)" "$after"
# Interrupt startup before the new binary reaches its main entry point.
# Do not reinstall it before checking the next launch.
xcrun simctl launch --wait-for-debugger "$sim" "$bundle" >/dev/null
xcrun simctl terminate "$sim" "$bundle"
check_data
open_installed "$after" "$after"
last="$(xcrun simctl get_app_container "$sim" "$bundle" data)"
test "$(cat "$last/$marker")" = "$before"
python3 - "$artifacts" "$before" "after-rejection" "$after" <<'PY'
from pathlib import Path
import subprocess
import sys
folder = Path(sys.argv[1])
subprocess.run([folder / "check", *(folder / (v + ".png") for v in sys.argv[2:])], check=True, timeout=45)
PY
echo "Build $before to $after retained the app data marker, launched and updated the embedded widget."
echo "Preflight rejected an incomplete app. The previous build ran. The new build recovered after an interrupted start."
echo "Keychain, Store receipts and real hardware still need signed update tests."
