#!/usr/bin/env python3
"""Build iPhone and source packages. Mac distribution uses Xcode and the App Store."""
import argparse
import base64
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
        "-derivedDataPath", ".build/archive", f"HZ_BASE_ID={bundle}",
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

def pilot_capabilities():
    # Inspect the signed app and its actual profile. Project settings alone
    # cannot prove that the installed development build can receive remote pushes.
    phone = root / ".build/phone/Build/Products/Release-iphoneos/Horizon.app"
    try:
        embedded = decode(phone / "embedded.mobileprovision")
        signed = plistlib.loads(read("codesign", "-d", "--entitlements", ":-", str(phone)))
        read("codesign", "--verify", "--deep", "--strict", str(phone))
        info = plistlib.loads((phone / "Info.plist").read_bytes())
        push = signed.get("aps-environment")
        now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
        if info["CFBundleIdentifier"] != bundle or embedded["ExpirationDate"] <= now:
            print("iPhone push entitlement unverified for this profile")
        elif push in ("development", "production") and embedded["Entitlements"].get("aps-environment") == push:
            print("iPhone push entitlement", push, "· provider delivery needs separate verification")
        else:
            print("iPhone push entitlement missing or mismatched")
    except (OSError, KeyError, subprocess.CalledProcessError, plistlib.InvalidFileException):
        print("iPhone push entitlement unavailable for inspection")


def validate(profile, identifier=bundle):
    ent = profile["Entitlements"]
    app = ent["application-identifier"].split(".",1)[1]
    if app != identifier and not (app.endswith("*") and identifier.startswith(app[:-1])):
        return False
    return (profile.get("ProvisionedDevices") and "iOS" in profile.get("Platform", [])
            and not profile.get("ProvisionsAllDevices",False) and ent.get("get-task-allow") is False
            and profile["ExpirationDate"] > datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None))

def matching(identifier=bundle):
    valid = identities("Apple Distribution") | identities("iPhone Distribution")
    candidates = {}
    for home in ("Developer/Xcode/UserData", "MobileDevice"):
        for path in (Path.home()/"Library"/home/"Provisioning Profiles").glob("*.mobileprovision"):
            try:
                profile = decode(path)
                if not validate(profile, identifier):
                    continue
                for certificate in profile["DeveloperCertificates"]:
                    fingerprint = hashlib.sha1(certificate).hexdigest().upper()
                    if fingerprint in valid and (identifier != bundle or os.getenv("HORIZON_PROFILE",profile["UUID"]) == profile["UUID"]):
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

def preview():
    """Export the private demo with its sample images. No app settings or user profiles."""
    page = (root/"Marketing/index.html").read_text()
    images = {"dashboard.png", "dashboard-narrow.png", "desktop.png", "iphone.png", "reading.png", "paired.png",
              "../Artwork/Horizon.iconset/icon_128x128@2x.png"}
    def embed(match):
        name = match.group(1)
        path = root/"Marketing"/name
        if name not in images or path.is_symlink() or not path.resolve().is_relative_to(root):
            raise SystemExit("Unexpected preview image")
        return 'src="data:image/png;base64,'+base64.b64encode(path.read_bytes()).decode("ascii")+'"'
    # The standalone preview has no adjacent Artwork folder. Omit only our
    # local tab icon and keep the external link check below strict.
    page = page.replace('<link rel="icon" type="image/png" sizes="128x128" href="../Artwork/Horizon.iconset/icon_128x128.png">', '')
    content = re.sub(r'src="([^"]+)"', embed, page)
    # Website navigation has no target in the offline single-file demo.
    content = re.sub(r'<a href="/(?:help|privacy|downloads)">[^<]*</a>\.?', '', content)
    if '<script' in content.lower() or '<form' in content.lower() or re.search(r'href="(?!#)',content):
        raise SystemExit("Check external links before sharing this demo")
    target = out/"Horizon-Preview.html"
    target.write_text(content)
    checksum(target)

def source_kit():
    # Explicit source allowlist. Do not ship a developer's selected team,
    # provisioning material, local Xcode state, device reports or build logs.
    files = [Path(p) for p in ("Tools/horizon-watch", "Package.swift", "MobileInfo.plist", "Config/Phone.entitlements",
                               "Widget/Info.plist", "Widget/HealthWidget.swift", "README.md", "TESTER-GUIDE.md",
                               "SECURITY.md", "PRIVACY.md", "Horizon.xcodeproj/project.pbxproj", "Config/Signing.xcconfig",
                               "Config/MacPlans.storekit", "StoreTests/MacPlanTests.swift", "StoreTests/AppleCatalogTests.swift",
                               "Store/MacSubscription.swift",
                               "Store/PrivacyInfo.xcprivacy", "Services/Discovery/Store/package.json",
                               "Services/Discovery/Store/pnpm-lock.yaml",
                               "Config/MacStoreInfo.plist", "Config/Store.entitlements", "Config/PhoneAlerts.entitlements",
                               "Horizon.xcodeproj/xcshareddata/xcschemes/HorizonStore.xcscheme",
                               "Horizon.xcodeproj/xcshareddata/xcschemes/HorizonSandbox.xcscheme",
                               "Horizon.xcodeproj/xcshareddata/xcschemes/StoreHostTests.xcscheme", "Marketing/STORE.md", "Marketing/APP-REVIEW.md",
                               "Horizon.xcodeproj/xcshareddata/xcschemes/Horizon.xcscheme",
                               "Horizon.xcodeproj/xcshareddata/xcschemes/MacPlanTests.xcscheme",
                               "Marketing/index.html", "Marketing/help.html", "Marketing/downloads.html", "Marketing/positioning.md", "Marketing/LAUNCH.md", "Marketing/PILOT.md",
                               "Marketing/dashboard.png", "Marketing/dashboard-narrow.png", "Marketing/desktop.png",
                               "Marketing/iphone.png", "Marketing/reading.png", "Marketing/paired.png",
                               ".env.example", ".gitignore", ".swift-format", "CONTRIBUTING.md", "RELEASE-REVIEW.md")]
    for folder, suffixes in {"Sources": (".swift", ".png", ".json", ".xcprivacy", ".h", ".m", ".c"), "Tests": (".swift",),
                             "Services/Discovery": (".mjs", ".jsonc", ".md"),
                             "Artwork": (".png", ".icns"), "Tools": (".sh", ".swift", ".py", ".entitlements")}.items():
        files.extend(p for p in Path(folder).rglob("*")
                     if p.suffix in suffixes and not any(part.startswith(".") for part in p.parts)
                     and "node_modules" not in p.parts and p.name != "store.bundle.mjs")
    if (root / ".git").exists():
        # Exclude scratch tools and local files, even when their extension is allowed.
        tracked = set(read("git", "ls-files", "-z").decode().split("\0"))
        files = [path for path in files if path.as_posix() in tracked]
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

def ios(signed):
    signing = ["CODE_SIGNING_ALLOWED=NO"]
    if signed:
        candidates = matching()
        if len(candidates)!=1:
            raise SystemExit("Need one matching Ad Hoc profile and distribution identity. Use HORIZON_PROFILE for a profile UUID.")
        p,certificate = candidates[0]
        team = p["TeamIdentifier"][0]
        widget_id = bundle+".healthwidget"
        widgets = [w for w,cert in matching(widget_id) if cert == certificate and w["TeamIdentifier"][0] == team
                   and set(p["ProvisionedDevices"]).issubset(w["ProvisionedDevices"])]
        if len(widgets)!=1:
            raise SystemExit("Provide a matching Ad Hoc profile for the Mac Health widget and the same devices.")
        widget = widgets[0]
        signing = ["CODE_SIGN_STYLE=Manual", f"CODE_SIGN_IDENTITY={certificate}",
                   f"HZ_APP_PROFILE={p['UUID']}", f"HZ_WIDGET_PROFILE={widget['UUID']}", f"DEVELOPMENT_TEAM={team}"]
    name = "Horizon-iOS" if signed else "Horizon-iOS-Unsigned"
    target = out/(name+".xcarchive")
    with tempfile.TemporaryDirectory(dir=out) as work:
        work = Path(work)
        archive = work/(name+".xcarchive")
        run(*base,*signing,"-archivePath",str(archive),"archive")
        app = archive/"Products/Applications/Horizon.app"
        info = plistlib.loads((app/"Info.plist").read_bytes())
        manifest = plistlib.loads((app/"PrivacyInfo.xcprivacy").read_bytes())
        required = {item["NSPrivacyAccessedAPIType"]:item["NSPrivacyAccessedAPITypeReasons"]
                    for item in manifest["NSPrivacyAccessedAPITypes"]}
        if manifest.get("NSPrivacyTracking") is not False or "CA92.1" not in required.get("NSPrivacyAccessedAPICategoryUserDefaults", []) or "35F9.1" not in required.get("NSPrivacyAccessedAPICategorySystemBootTime", []):
            raise SystemExit("Verify the archive’s required-reason declarations")
        if info["CFBundleIdentifier"]!=bundle or sorted(info["UIDeviceFamily"])!=[1,2]:
            raise SystemExit("Unexpected archive identifier or device families")
        if signed:
            options = dict(method="release-testing",signingStyle="manual",teamID=team,
                           signingCertificate=certificate,provisioningProfiles={bundle:p["UUID"],widget_id:widget["UUID"]},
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
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["check","archive","ios","simulator","source","preview"])
    mode = parser.parse_args().mode
    if mode=="preview":
        preview()
    elif mode=="source":
        source_kit()
    elif mode=="check":
        print("Apple Distribution identities",len(identities("Apple Distribution")))
        print("Matching Ad Hoc profiles",len(matching()))
        pilot_capabilities()
    elif mode=="simulator":
        run("Tools/ios.sh")
        zip_app(root/".build/iOS/Build/Products/Release-iphonesimulator/Horizon.app","Horizon-Simulator.zip")
    else:
        ios(mode=="ios")
