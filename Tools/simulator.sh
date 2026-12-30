#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
dev="${1:-booted}"
if [[ "$dev" == "booted" ]]; then
    # Multiple platforms can have a booted simulator. Never hand an iOS
    # build to the first tvOS or watchOS device returned by simctl.
    dev="$(xcrun simctl list devices booted -j | python3 -c '
import json, sys
devices = [item["udid"] for runtime, items in json.load(sys.stdin)["devices"].items()
           if ".iOS-" in runtime for item in items if item["state"] == "Booted"]
if len(devices) != 1:
    sys.exit("Boot one iOS simulator or pass its UDID to Tools/simulator.sh.")
print(devices[0])')"
fi
mode="${2:---mac-initiates}"
app="${HORIZON_SIMULATOR_APP:-.build/iOS/Build/Products/Release-iphonesimulator/Horizon.app}"
bundle="$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")"
build="$(python3 -B Tools/companion.py "$app" "$bundle")"
echo "Simulator companion and widget, build $build"
xcrun simctl install "$dev" "$app"
bench="$(swift build -c release --show-bin-path)/HorizonBench"
tmp="$(xcrun simctl get_app_container "$dev" "$bundle" data)/tmp"
mkdir -p "$tmp"
: > "$tmp/viewer-starts"
check_viewer_starts() {
    local starts
    starts="$(wc -c < "$tmp/viewer-starts")"
    if [[ "$starts" -ne 1 ]]; then
        echo "Expected a single viewer for this request, observed $starts" >&2
        exit 1
    fi
    echo "One viewer opened for this request."
}
for pin in client host; do
    if test -f "$tmp/$pin.pin"; then mv "$tmp/$pin.pin" "$tmp/$pin.previous"; fi
done
if [[ "${3:-}" = --background ]]; then
    # Opt out for this simulator launch to exercise an app switch without PiP.
    xcrun simctl launch --terminate-running-process "$dev" "$bundle" --tls-probe "$mode" -automaticPictureInPicture NO
else
    xcrun simctl launch --terminate-running-process "$dev" "$bundle" --tls-probe "$mode"
fi
for i in {1..100}; do
    if test -s "$tmp/client.pin"; then break; fi
    sleep 0.1
done
if [[ "${3:-}" = --background ]]; then
    seconds="${4:-14}"
    if [[ ! "$seconds" =~ ^[1-9][0-9]?$|^[12][0-9][0-9]$ ]] || (( seconds < 14 || seconds > 290 )); then
        echo "Choose a background interval from 14 to 290 seconds." >&2
        exit 1
    fi
    export HORIZON_TEST_BACKGROUND="$seconds"
fi
"$bench" "$mode" "$tmp" &
pid=$!
if [[ "$mode" = "--mac-initiates" ]]; then
    for i in {1..150}; do
        if test -s "$tmp/listener-ready" && cmp -s "$tmp/listener-ready" "$tmp/client.pin"; then break; fi
        if ! kill -0 "$pid" 2>/dev/null; then wait "$pid"; exit 1; fi
        sleep 0.1
    done
fi
if [[ "${3:-}" = --background ]]; then
    sleep 5
    # Move the simulator viewer out of the foreground without editing any settings.
    xcrun simctl launch "$dev" com.apple.Preferences
    # Cross both ordinary desktop and Monitor liveness deadlines.
    sleep "$seconds"
    xcrun simctl launch "$dev" "$bundle"
    cp "$tmp/client.pin" "$tmp/viewer-returned"
    wait "$pid"
    check_viewer_starts
    exit 0
fi
sleep 3
xcrun simctl io "$dev" screenshot ".build/$dev-early.png"
sips -Z 800 ".build/$dev-early.png" --out ".build/$dev-early-small.png"
if [[ "${HORIZON_TEST_COMPARE:-0}" = 1 ]]; then
    sleep 0.55
    xcrun simctl io "$dev" screenshot ".build/$dev-comparison.png"
fi
sleep 4
xcrun simctl io "$dev" screenshot ".build/$dev.png"
sips -Z 800 ".build/$dev.png" --out ".build/$dev-small.png"
wait "$pid"
check_viewer_starts
