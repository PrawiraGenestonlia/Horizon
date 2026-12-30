#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
lab="$PWD/.build/direct-lab"
mkdir -p "$lab"
(
    cd Prototypes/DirectOnly/Coordinator
    export GOWORK=off GOTOOLCHAIN=local
    go test -mod=readonly .
    go build -mod=readonly -o "$lab/meet" .
)
sources=(Sources/Core/{Scene,Codec,Wire,StreamProfile}.swift Prototypes/DirectOnly/Client/*.swift)
arch="$(uname -m)"
xcrun --sdk macosx swiftc -swift-version 6 -parse-as-library -target "$arch-apple-macos26.0" \
    "${sources[@]}" -o "$lab/peer"
if [[ "${1:-}" == --simulator ]]; then
    app="$lab/DirectLab.app"
    mkdir -p "$app"
    xcrun --sdk iphonesimulator swiftc -swift-version 6 -parse-as-library \
        -target "$arch-apple-ios26.0-simulator" -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
        "${sources[@]}" -o "$app/DirectLab"
    python3 - "$app/Info.plist" <<'PY'
import plistlib, sys
with open(sys.argv[1], "wb") as output:
    plistlib.dump(dict(CFBundleIdentifier="org.example.HorizonDirectLab",
                       CFBundleName="DirectLab", CFBundleExecutable="DirectLab",
                       CFBundleShortVersionString="1.0", CFBundleVersion="1",
                       CFBundlePackageType="APPL", UILaunchScreen={}), output)
PY
    codesign -s - --force "$app"
fi
