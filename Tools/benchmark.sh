#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p Reports
report="$PWD/Reports/$(date +%Y%m%d-%H%M%S).txt"
open -n -W --stdout "$report" .build/Horizon.app --args --demo --benchmark --stats
tail -14 "$report"
