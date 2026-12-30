#!/bin/bash
# One local Mac host, built from the same sandboxed target as the Store archive.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
if [[ "$#" != 0 || -n "${HORIZON_MAC_OUTPUT:-}" ]]; then
    echo "Use Tools/mac.sh without options for Horizon Development. Distribute only through the Mac App Store." >&2
    exit 2
fi
unset HORIZON_LOCAL_DISPLAY HORIZON_LOCAL_SENSORS HORIZON_LOCAL_POWER HORIZON_UPDATES HORIZON_LOCK_CHECK
python3 -B Tools/config.py
exec python3 -B Tools/store_sandbox.py --build-only
