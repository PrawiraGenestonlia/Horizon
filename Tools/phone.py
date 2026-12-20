#!/usr/bin/env python3
"""Install Horizon only on a single trusted physical iPhone over USB."""
import argparse
import json
import os
import plistlib
import re
import subprocess
import tempfile
from pathlib import Path

from package import base, bundle, decode, matching, out, read, root, run, identities, ios

def phone(work):
    report = work/"devices.json"
    read("xcrun","devicectl","list","devices","--json-output",str(report))
    devices = json.loads(report.read_bytes())["result"]["devices"]
    phones = []
    for device in devices:
        h = device["hardwareProperties"]
        c = device["connectionProperties"]
        if h.get("reality")!="physical" or h.get("deviceType")!="iPhone":
            continue
        print("iPhone detected:",h.get("marketingName"),c.get("transportType"),c.get("pairingState"))
        if c.get("transportType")=="wired" and c.get("pairingState")=="paired":
            phones.append(device)
    if len(phones)!=1:
        raise SystemExit("Install stopped. Connect exactly one unlocked, trusted physical iPhone with a USB data cable.")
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

def install(provision=False):
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        target = phone(work)
        udid = target["hardwareProperties"]["udid"]
        identifier = target["identifier"]
        print("Developer Mode:",target["deviceProperties"].get("developerModeStatus","unknown"))
        candidates = [] if provision else [p for p,_ in matching() if udid in p["ProvisionedDevices"]]
        if len(candidates)==1:
            os.environ["HORIZON_PROFILE"]=candidates[0]["UUID"]
            ios(True)
            run("ditto","-x","-k",str(out/"Horizon.ipa"),tmp)
            app = work/"Payload/Horizon.app"
        else:
            app = development_build(udid, provision)
        if plistlib.loads((app/"Info.plist").read_bytes())["CFBundleIdentifier"]!=bundle:
            raise SystemExit("Unexpected app identity.")
        run("codesign","--verify","--strict",str(app))
        embedded = decode(app/"embedded.mobileprovision")
        if udid not in embedded.get("ProvisionedDevices",[]):
            raise SystemExit("The profile does not include this iPhone.")
        if provision and os.getenv("HORIZON_TEAM") and os.environ["HORIZON_TEAM"] not in embedded["TeamIdentifier"]:
            raise SystemExit("Unexpected development team.")
        if phone(work)["identifier"]!=identifier:
            raise SystemExit("The connected phone changed.")
        run("xcrun","devicectl","device","install","app","--device",identifier,str(app))
        run("xcrun","devicectl","device","process","launch","--device",identifier,bundle)
        print("Horizon installed and launched.")

if __name__=="__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--provision", action="store_true",
                        help="Allow Xcode to register the one connected iPhone and provision Horizon with Apple.")
    install(parser.parse_args().provision)
