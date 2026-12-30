#!/usr/bin/env python3
"""Install Horizon only on a single trusted physical iPhone over USB."""
import argparse
import json
import os
from companion import prepared_pair, verify_devices, verify_pair
from config import settings
import plistlib
import re
import subprocess
import tempfile
from pathlib import Path

from package import base, bundle, decode, matching, out, read, root, run, identities, ios

def phone(work):
    report = work/"devices.json"
    report.unlink(missing_ok=True)  # A failed refresh must never reuse the previous target.
    read("xcrun","devicectl","list","devices","--timeout","20","--json-output",str(report))
    devices = json.loads(report.read_bytes())["result"]["devices"]
    phones = []
    for device in devices:
        h = device["hardwareProperties"]
        c = device["connectionProperties"]
        if h.get("reality")!="physical" or h.get("deviceType")!="iPhone":
            continue
        if c.get("transportType")=="wired" and c.get("pairingState")=="paired":
            phones.append(device)
    if len(phones)!=1:
        raise SystemExit("Install stopped. Connect exactly one unlocked, trusted physical iPhone with a USB data cable.")
    if not phones[0].get("identifier") or not phones[0]["hardwareProperties"].get("udid"):
        raise SystemExit("Xcode could not verify the connected iPhone.")
    return phones[0]

def development_build(udid, provision):
    args = list(base)
    if provision:
        args[args.index("generic/platform=iOS")] = f"platform=iOS,id={udid}"
    args[args.index(".build/archive")] = ".build/phone"
    team = os.getenv("HORIZON_TEAM", "")
    if team:
        if not re.fullmatch("[A-Z0-9]{10}", team):
            raise SystemExit("Check the 10-character HORIZON_TEAM identifier.")
        args.append(f"DEVELOPMENT_TEAM={team}")
    if provision:
        args.extend(["CODE_SIGN_STYLE=Automatic", "-allowProvisioningUpdates",
                     "-allowProvisioningDeviceRegistration"])
    elif not identities("Apple Development"):
        raise SystemExit("No matching Ad Hoc profile or Apple Development signing identity is installed.")
    args.extend(["-destination-timeout", "75", "-quiet", "build"])
    result = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if result.returncode:
        if "Developer Mode disabled" in result.stdout:
            raise SystemExit("Xcode reports Developer Mode disabled. Enable it on the iPhone and restart.")
        for line in result.stdout.splitlines():
            if "error:" in line:
                print(line.replace(udid,"[iPhone]")[:320])
        raise SystemExit("Development build failed. Check Xcode → Settings → Apple Accounts and the Horizon signing team.")
    return root/".build/phone/Build/Products/Release-iphoneos/Horizon.app"

def install(provision=False, prepared=None, check_only=False):
    if (check_only and not prepared) or (prepared and provision):
        raise ValueError("Check a prepared pair separately from provisioning.")
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        if check_only:
            prepared_pair(prepared, settings(), work)
            print("Signed Mac, iPhone and widget test copies match. No iPhone queried or updated.")
            return
        target = phone(work)
        udid = target["hardwareProperties"]["udid"]
        identifier = target["identifier"]
        if prepared and target.get("deviceProperties", {}).get("developerModeStatus") == "disabled":
            raise SystemExit("The signed test companion needs Developer Mode on the iPhone.")
        candidates = [] if provision or prepared else [p for p,_ in matching() if udid in p["ProvisionedDevices"]]
        if prepared:
            app = prepared_pair(prepared, settings(), work, udid)
        elif len(candidates)==1:
            os.environ["HORIZON_PROFILE"]=candidates[0]["UUID"]
            ios(True)
            run("ditto","-x","-k",str(out/"Horizon.ipa"),tmp)
            app = work/"Payload/Horizon.app"
        else:
            app = development_build(udid, provision)
        try:
            verify_pair(app, bundle, "iPhoneOS")
            verify_devices([decode(p / "embedded.mobileprovision")
                            for p in (app, app / "PlugIns/HorizonHealth.appex")], udid, os.getenv("HORIZON_TEAM"))
        except ValueError as issue:
            raise SystemExit(f"Update rejected. {issue}") from None
        current = phone(work)
        if current["identifier"]!=identifier or current["hardwareProperties"]["udid"] != udid:
            raise SystemExit("The connected phone changed.")
        # Keep device identifiers, container paths and verbose errors out of the output.
        read("xcrun","devicectl","device","install","app","--device",identifier,str(app))
        try:
            read("xcrun","devicectl","device","process","launch","--device",identifier,bundle)
        except subprocess.CalledProcessError:
            raise SystemExit("Horizon installed. Xcode couldn’t launch it. Open the app on the iPhone.") from None
        print("Horizon installed and launched.")

if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--provision", action="store_true",
                        help="Allow Xcode to register the one connected iPhone and provision Horizon with Apple.")
    source.add_argument("--prepared", type=Path, help="Install the matching iPhone build from a private Device-Tests folder.")
    parser.add_argument("--check-only", action="store_true", help="Verify the prepared pair without using an iPhone.")
    args = parser.parse_args()
    if args.check_only and not args.prepared:
        parser.error("--check-only needs --prepared")
    try:
        install(args.provision, args.prepared, args.check_only)
    except (ValueError, KeyError, OSError, subprocess.SubprocessError, plistlib.InvalidFileException) as issue:
        # devicectl and signing errors can include profile paths or device identifiers.
        reason = str(issue) if type(issue) is ValueError else type(issue).__name__
        raise SystemExit("Device step stopped. " + reason) from None
