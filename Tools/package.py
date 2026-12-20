#!/usr/bin/env python3
"""Build offline packages or export with existing local Apple signing material."""
import argparse
import datetime
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import zipfile

from config import settings

root = Path(__file__).resolve().parent.parent
os.chdir(root)
os.environ.setdefault("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")
out = root / "Releases"
out.mkdir(exist_ok=True)
os.environ.update(settings())
bundle = os.environ["HORIZON_IOS_ID"]
if not re.fullmatch(r"[A-Za-z0-9.-]+", bundle):
    raise SystemExit("Invalid iOS bundle identifier")
base = ["xcodebuild", "-project", "Horizon.xcodeproj", "-scheme", "Horizon",
        "-configuration", "Release", "-destination", "generic/platform=iOS",
        "-derivedDataPath", ".build/archive", f"PRODUCT_BUNDLE_IDENTIFIER={bundle}",
        "DEBUG_INFORMATION_FORMAT=dwarf-with-dsym"]

def run(*args):
    subprocess.run(args, check=True)

def read(*args):
    return subprocess.check_output(args, stderr=subprocess.DEVNULL)

def identities(label):
    raw = read("security", "find-identity", "-v", "-p", "codesigning").decode()
    return {key for key, name in re.findall(r'([0-9A-F]{40}) "([^"]+)"', raw) if name.startswith(label + ":")}

def decode(path):
    return plistlib.loads(read("security", "cms", "-D", "-i", str(path)))

def validate(profile):
    ent = profile["Entitlements"]
    app = ent["application-identifier"].split(".",1)[1]
    if app != bundle and not (app.endswith("*") and bundle.startswith(app[:-1])):
        return False
    return (profile.get("ProvisionedDevices") and "iOS" in profile.get("Platform", [])
            and not profile.get("ProvisionsAllDevices",False) and ent.get("get-task-allow") is False
            and profile["ExpirationDate"] > datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None))

def matching():
    valid = identities("Apple Distribution") | identities("iPhone Distribution")
    candidates = {}
    for home in ("Developer/Xcode/UserData", "MobileDevice"):
        for path in (Path.home()/"Library"/home/"Provisioning Profiles").glob("*.mobileprovision"):
            try:
                profile = decode(path)
                if not validate(profile):
                    continue
                for certificate in profile["DeveloperCertificates"]:
                    fingerprint = hashlib.sha1(certificate).hexdigest().upper()
                    if fingerprint in valid and os.getenv("HORIZON_PROFILE",profile["UUID"]) == profile["UUID"]:
                        candidates[profile["UUID"]] = (profile,fingerprint)
            except (KeyError, ValueError, subprocess.CalledProcessError, plistlib.InvalidFileException):
                continue
    return list(candidates.values())

def zip_app(app, name):
    target = out/name
    with tempfile.TemporaryDirectory(dir=out) as work:
        temp = Path(work)/name
        run("ditto","-c","-k","--keepParent",str(app),str(temp))
        with zipfile.ZipFile(temp) as z:
            if z.testzip() is not None:
                raise SystemExit("ZIP verification failed")
        temp.replace(target)
    checksum(target)

def checksum(path):
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    path.with_suffix(path.suffix+".sha256").write_text(f"{digest}  {path.name}\n")
    print("Verified",path)

def source_kit():
    # Explicit source allowlist. Do not ship a developer's selected team,
    # provisioning material, local Xcode state, device reports or build logs.
    files = [Path(p) for p in ("Package.swift", "MobileInfo.plist", "README.md", "TESTER-GUIDE.md",
                               "SECURITY.md", "Horizon.xcodeproj/project.pbxproj", "Config/Signing.xcconfig",
                               ".env.example", ".gitignore", ".swift-format", "CONTRIBUTING.md", "RELEASE-REVIEW.md")]
    for folder, suffixes in {"Sources": (".swift", ".png", ".json"), "Tests": (".swift",),
                             "Artwork": (".png", ".icns"), "Tools": (".sh", ".swift", ".py", ".entitlements")}.items():
        files.extend(p for p in Path(folder).rglob("*") if p.suffix in suffixes)
    target = out/"Horizon-Source.zip"
    with tempfile.TemporaryDirectory(dir=out) as tmp:
        path = Path(tmp)/target.name
        with zipfile.ZipFile(path,"w",zipfile.ZIP_DEFLATED) as archive:
            for p in sorted(files):
                if p.is_symlink() or not p.resolve().is_relative_to(root):
                    raise SystemExit("Unexpected source path")
                if p.suffix == ".pbxproj":
                    data = re.sub(r"(?m)^[ \t]*DEVELOPMENT_TEAM = .*?;\n", "", p.read_text())
                    if "DEVELOPMENT_TEAM" in data:
                        raise SystemExit("Check team setting before packaging")
                    archive.writestr("Horizon/"+str(p), data)
                else:
                    archive.write(p,"Horizon/"+str(p))
        with zipfile.ZipFile(path) as archive:
            if archive.testzip() is not None:
                raise SystemExit("Bad source ZIP")
        path.replace(target)
    checksum(target)

def mac(signed):
    if signed:
        ids = identities("Developer ID Application")
        identity = os.getenv("HORIZON_MAC_CERT") or (next(iter(ids)) if len(ids)==1 else None)
        if identity not in ids:
            raise SystemExit("Need one Developer ID Application identity. Use HORIZON_MAC_CERT to select by fingerprint.")
    run("Tools/mac.sh","--universal")
    app = root / os.getenv("HORIZON_MAC_OUTPUT", ".build/Horizon.app")
    if set(read("lipo","-archs",str(app/"Contents/MacOS/Horizon")).decode().split()) != {"arm64","x86_64"}:
        raise SystemExit("Missing Mac architecture")
    helper=app/"Contents/Helpers/HorizonMicrophone"
    if set(read("lipo","-archs",str(helper)).decode().split()) != {"arm64","x86_64"}:
        raise SystemExit("Missing microphone architecture")
    if signed:
        run("codesign","--force","--options","runtime","--timestamp","--sign",identity,str(helper))
        run("codesign","--force","--options","runtime","--timestamp","--entitlements","Tools/Mac.entitlements",
            "--sign",identity,str(app))
    run("codesign","--verify","--strict","--deep",str(app))
    zip_app(app,"Horizon-Mac-DeveloperID.zip" if signed else "Horizon-Mac-Local.zip")

def ios(signed):
    signing = ["CODE_SIGNING_ALLOWED=NO"]
    if signed:
        candidates = matching()
        if len(candidates)!=1:
            raise SystemExit("Need one matching Ad Hoc profile and distribution identity. Use HORIZON_PROFILE for a profile UUID.")
        p,certificate = candidates[0]
        team = p["TeamIdentifier"][0]
        signing = ["CODE_SIGN_STYLE=Manual", f"CODE_SIGN_IDENTITY={certificate}",
                   f"PROVISIONING_PROFILE_SPECIFIER={p['UUID']}", f"DEVELOPMENT_TEAM={team}"]
    name = "Horizon-iOS" if signed else "Horizon-iOS-Unsigned"
    target = out/(name+".xcarchive")
    with tempfile.TemporaryDirectory(dir=out) as work:
        work = Path(work)
        archive = work/(name+".xcarchive")
        run(*base,*signing,"-archivePath",str(archive),"archive")
        app = archive/"Products/Applications/Horizon.app"
        info = plistlib.loads((app/"Info.plist").read_bytes())
        if info["CFBundleIdentifier"]!=bundle or sorted(info["UIDeviceFamily"])!=[1,2]:
            raise SystemExit("Unexpected archive identifier or device families")
        if signed:
            options = dict(method="release-testing",signingStyle="manual",teamID=team,
                           signingCertificate=certificate,provisioningProfiles={bundle:p["UUID"]},
                           manageAppVersionAndBuildNumber=False, destination="export")
            config = work/"ExportOptions.plist"
            config.write_bytes(plistlib.dumps(options))
            run("xcodebuild","-exportArchive","-archivePath",str(archive),"-exportOptionsPlist",str(config),
                "-exportPath",str(work/"Export"))
            ipa = work/"Export/Horizon.ipa"
            run("ditto","-x","-k",str(ipa),str(work/"Verify"))
            product = work/"Verify/Payload/Horizon.app"
            run("codesign","--verify","--deep","--strict",str(product))
            embedded = decode(product/"embedded.mobileprovision")
            if not validate(embedded) or embedded["UUID"]!=p["UUID"]:
                raise SystemExit("Unexpected embedded profile")
            final = out/ipa.name
            ipa.replace(final)
            checksum(final)
            print("Registered device count",len(embedded["ProvisionedDevices"]))
        if target.exists():
            old = root/".build"/(name+"-"+str(datetime.datetime.now().timestamp())+".xcarchive")
            target.rename(old)
        archive.rename(target)
        print("Verified",target)

if __name__=="__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("mode", choices=["check","local-mac","archive","mac","ios","simulator","source"])
    mode = parser.parse_args().mode
    if mode=="source":
        source_kit()
    elif mode=="check":
        print("Apple Distribution identities",len(identities("Apple Distribution")))
        print("Matching Ad Hoc profiles",len(matching()))
        print("Developer ID Application identities",len(identities("Developer ID Application")))
    elif mode=="simulator":
        run("Tools/ios.sh")
        zip_app(root/".build/iOS/Build/Products/Release-iphonesimulator/Horizon.app","Horizon-Simulator.zip")
    elif mode in ("mac","local-mac"):
        mac(mode=="mac")
    else:
        ios(mode=="ios")
