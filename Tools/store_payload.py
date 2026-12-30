"""Inspect local Release payloads before signing. Never authorizes an upload."""
import argparse
import json
import os
from pathlib import Path
import subprocess

from store_check import ROOT, app, check_archive, check_catalog, inspect_payload, require


def check_pair(mac, phone, widget):
    products = (mac, phone, widget)
    require(len({(p["CFBundleShortVersionString"], p["CFBundleVersion"]) for p in products}) == 1,
            "Use matching versions and builds.")
    require(widget["CFBundleIdentifier"] == phone["CFBundleIdentifier"] + ".healthwidget"
            and len({p["CFBundleIdentifier"] for p in products}) == 3, "Review product identities.")
    require(all(p.get("HorizonSetupHost") == "horizon.x-dream.tech" for p in (mac, phone)),
            "Check the Horizon service address on both apps.")
    require(all(p.get("HorizonPushEnvironment") == "production" for p in (mac, phone))
            and not widget.get("HorizonPushEnvironment"), "Check release notification settings.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mac", type=Path)
    parser.add_argument("iphone", type=Path)
    args = parser.parse_args()
    os.environ.setdefault("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")
    check_catalog(json.loads((ROOT / "Config/MacPlans.storekit").read_text()))
    mac, phone = app(args.mac), app(args.iphone)
    widget = phone / "PlugIns/HorizonHealth.appex"
    require(widget.is_dir() and not widget.is_symlink(), "Missing embedded health widget.")
    host = inspect_payload(mac, "MacOSX")
    companion = inspect_payload(phone, "iPhoneOS")
    extension = inspect_payload(widget, "iPhoneOS")
    check_pair(host, companion, extension)
    check_archive(args.mac, [(mac, host)])
    check_archive(args.iphone, [(phone, companion), (widget, extension)])
    print("Static payload checks passed for", host["CFBundleShortVersionString"], "build", host["CFBundleVersion"])
    print("Mac subscription content, free companion and widget, privacy manifests and service addresses checked.")
    print("HOLD for signed export checks with store_check.py --distribution and real device testing.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, OSError, subprocess.SubprocessError) as exc:
        raise SystemExit("Static preflight failed. " + (str(exc) if type(exc) is ValueError else type(exc).__name__))
