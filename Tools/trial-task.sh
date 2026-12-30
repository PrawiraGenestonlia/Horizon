#!/bin/bash
# Harmless job for a supervised product trial. No app, desktop, or network access.
set -euC
umask 077
marker=${HORIZON_NEEDS_INPUT_FILE:-}
case "$marker" in
    /*/horizon-task-*/run/waiting) ;;
    *) echo "Start with Copy Command Prefix on the Mac." >&2; exit 64 ;;
esac
folder=${marker%/*}
if [[ ! -d "$folder" || ! -O "$folder" || -L "$folder" || ! -O "$folder/live" || -L "$folder/live" ]]; then
    echo "Start a new command watch on the Mac." >&2
    exit 65
fi
echo "Running for ten seconds. Open Monitor on the phone."
/bin/sleep 10
if [[ ! -f "$folder/live" ]]; then exit 66; fi
: > "$marker"
echo "Waiting for input. Press Return here to finish."
IFS= read -r _
echo "Finished."
