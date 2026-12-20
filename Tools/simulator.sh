#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
dev="$1"
mode="${2:---mac-initiates}"
bundle="$(plutil -extract CFBundleIdentifier raw .build/iOS/Build/Products/Release-iphonesimulator/Horizon.app/Info.plist)"
xcrun simctl install "$dev" .build/iOS/Build/Products/Release-iphonesimulator/Horizon.app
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
    # Opt out for this simulator launch to exercise the no-PiP fallback.
    xcrun simctl launch --terminate-running-process "$dev" "$bundle" --tls-probe "$mode" -automaticPictureInPicture NO
else
    xcrun simctl launch --terminate-running-process "$dev" "$bundle" --tls-probe "$mode"
fi
for i in {1..100}; do
    if test -s "$tmp/client.pin"; then break; fi
    sleep 0.1
done
if [[ "${3:-}" = --background ]]; then export HORIZON_TEST_BACKGROUND=1; fi
"$(swift build -c release --show-bin-path)/HorizonBench" "$mode" "$tmp" &
pid=$!
if [[ "${3:-}" = --background ]]; then
    sleep 5
    # Move the simulator viewer out of the foreground without editing any settings.
    xcrun simctl launch "$dev" com.apple.Preferences
    wait "$pid"
    check_viewer_starts
    exit 0
fi
sleep 3
xcrun simctl io "$dev" screenshot ".build/$dev-early.png"
sips -Z 800 ".build/$dev-early.png" --out ".build/$dev-early-small.png"
sleep 4
xcrun simctl io "$dev" screenshot ".build/$dev.png"
sips -Z 800 ".build/$dev.png" --out ".build/$dev-small.png"
wait "$pid"
check_viewer_starts
