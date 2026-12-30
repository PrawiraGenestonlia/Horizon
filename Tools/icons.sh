#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
mkdir -p .build
xcrun swiftc -parse-as-library Sources/Core/Brand.swift Tools/Icon.swift -o .build/RenderBrand
.build/RenderBrand
iconutil -c icns Artwork/Horizon.iconset -o Artwork/Horizon.icns
