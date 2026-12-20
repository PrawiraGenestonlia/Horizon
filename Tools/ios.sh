#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
# The simulator needs Xcode's local signature for Keychain entitlements.
signing=(CODE_SIGNING_ALLOWED=NO)
if [[ "${1:-iOS Simulator}" = "iOS Simulator" ]]; then
    signing=(CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-)
fi
bundle_id="$(python3 Tools/config.py --get HORIZON_IOS_ID)"
xcodebuild -project Horizon.xcodeproj -scheme Horizon -configuration Release -destination "generic/platform=${1:-iOS Simulator}" -derivedDataPath .build/iOS "${signing[@]}" "PRODUCT_BUNDLE_IDENTIFIER=$bundle_id" build
