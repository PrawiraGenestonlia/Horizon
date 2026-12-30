#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p Reports
report="$PWD/Reports/$(date +%Y%m%d-%H%M%S).txt"
swift run -c release HorizonBench 60 >"$report"
tail -14 "$report"
