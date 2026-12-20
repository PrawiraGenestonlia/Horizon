#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
bundle_id="$(python3 Tools/config.py --get HORIZON_MAC_ID)"
identity="$(python3 Tools/config.py --get HORIZON_MAC_LOCAL_ID)"
archs=()
if [[ "${1:-}" = "--universal" ]]; then
    archs=(--arch arm64 --arch x86_64 --scratch-path .build/universal)
fi
swift build -c release ${archs[@]+"${archs[@]}"} --product Horizon
swift build -c release ${archs[@]+"${archs[@]}"} --product HorizonMicrophone
BIN=$(swift build -c release ${archs[@]+"${archs[@]}"} --show-bin-path)
BUNDLE="${HORIZON_MAC_OUTPUT:-.build/Horizon.app}"
APP="$BUNDLE/Contents"
mkdir -p "$APP/MacOS" "$APP/Resources"
cp "$BIN/Horizon" "$APP/MacOS/"
mkdir -p "$APP/Helpers"
cp "$BIN/HorizonMicrophone" "$APP/Helpers/"
codesign --force --sign "${identity:--}" "$APP/Helpers/HorizonMicrophone"
cat > "$APP/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>org.example.Horizon</string>
<key>NSBonjourServices</key><array><string>_horizon-rd._tcp</string></array>
<key>NSCameraUsageDescription</key><string>Scan the other device’s Horizon pairing code locally. Camera images are never stored or sent.</string>
<key>NSAudioCaptureUsageDescription</key><string>Route only the Horizon voice helper’s audio to Horizon Microphone while you allow viewer voice.</string>
<key>NSMicrophoneUsageDescription</key><string>Send voice to the approved Mac only while you hold Talk.</string>
<key>NSLocalNetworkUsageDescription</key><string>Connect to a Mac or share a display with a viewer you approve on your private network.</string>
<key>LSMultipleInstancesProhibited</key><true/>
<key>CFBundleName</key><string>Horizon</string>
<key>CFBundleExecutable</key><string>Horizon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.10.5</string>
<key>CFBundleVersion</key><string>18</string>
<key>CFBundleIconFile</key><string>Horizon</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
</dict></plist>
PLIST
plutil -replace CFBundleIdentifier -string "$bundle_id" "$APP/Info.plist"
if test -f Artwork/Horizon.icns; then cp Artwork/Horizon.icns "$APP/Resources/"; fi
codesign --force --sign "${identity:--}" "$BUNDLE"
