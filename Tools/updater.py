"""Historical updater checks. App Store releases never use this tool."""
import base64
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit

from config import ROOT, settings

VERSION = "2.11.1"
DIGEST = "a2117a9371eae8058cee212525e16c0613b553ab068e66e70642e3b0a3ef9628"
ARCHIVE = "Sparkle-for-Swift-Package-Manager.zip"
STAGE = ROOT / ".build" / "verified-updater"
FRAMEWORK = STAGE / "Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"


def configuration(values, server=False):
    feed = values.get("HORIZON_SERVER_UPDATE_FEED" if server else "HORIZON_UPDATE_FEED", "")
    other = values.get("HORIZON_UPDATE_FEED" if server else "HORIZON_SERVER_UPDATE_FEED", "")
    if other and feed.rpartition("/")[0].casefold() == other.rpartition("/")[0].casefold():
        raise SystemExit("Use separate update directories for standard and home server releases.")
    url = urlsplit(feed)
    key = values.get("HORIZON_UPDATE_PUBLIC_KEY", "")
    if (url.scheme != "https" or not re.fullmatch(r"(?:[a-z0-9](?:[a-z0-9-]*[a-z0-9])?\.)+[a-z]{2,}", url.netloc)
            or not re.fullmatch(r"/(?:[a-zA-Z0-9_-]+/)*[a-zA-Z0-9_-]+\.xml", url.path)
            or feed != url.geturl() or url.query or url.fragment):
        raise SystemExit("Set a public HTTPS appcast URL without credentials or query parameters.")
    if (not re.fullmatch(r"[A-Za-z0-9+/]{43}=", key)
            or base64.b64encode(base64.b64decode(key)).decode() != key
            or not any(base64.b64decode(key))):
        raise SystemExit("Set the Sparkle public key. Keep the signing key in Keychain.")
    return dict(HorizonUpdateChannel="server" if server else "standard",
                SUFeedURL=feed, SUPublicEDKey=key, SURequireSignedFeed=True,
                SUVerifyUpdateBeforeExtraction=True, SURequireFeedBundleIdentifier=True,
                SUSignedFeedFailureExpirationInterval=0, SUAllowsKeyRotationBeforeExtraction=False,
                SUEnableAutomaticChecks=True, SUAutomaticallyUpdate=True, SUAllowsPackageUpdates=False,
                SUSendProfileInfo=False)


def verify_components(app, server, updates):
    def read(*args):
        return subprocess.check_output(args, stderr=subprocess.DEVNULL)

    if set(read("lipo", "-archs", str(app / "Contents/MacOS/Horizon")).decode().split()) != {"arm64", "x86_64"}:
        raise SystemExit("Missing Mac architecture")
    # Packaging a helper is not evidence that the host linked the other features.
    for arch in ("arm64", "x86_64"):
        symbols = read("nm", "-arch", arch, str(app / "Contents/MacOS/Horizon")).splitlines()
        names = {row.split()[-1] for row in symbols if row.split()}
        for name in (b"_OBJC_CLASS_$_HZPhoneDisplay", b"_HZReadSensors"):
            if (name in names) != server:
                raise SystemExit(f"Unexpected server features for {arch}")
        libraries = read("otool", "-arch", arch, "-L", str(app / "Contents/MacOS/Horizon"))
        if (b"@rpath/Sparkle.framework/" in libraries) != updates:
            raise SystemExit(f"Unexpected updater linkage for {arch}")
    if (app / "Contents/Frameworks/Sparkle.framework").exists() != updates:
        raise SystemExit("Unexpected updater contents")
    helper = app / "Contents/Helpers/HorizonMicrophone"
    if set(read("lipo", "-archs", str(helper)).decode().split()) != {"arm64", "x86_64"}:
        raise SystemExit("Missing microphone architecture")
    daemon = app/"Contents/Helpers/HorizonPower"
    job = app/"Contents/Library/LaunchDaemons/HorizonPower.plist"
    if server != daemon.exists() or server != job.exists():
        raise SystemExit("Unexpected lid helper contents")
    if server and set(read("lipo", "-archs", str(daemon)).decode().split()) != {"arm64", "x86_64"}:
        raise SystemExit("Missing power helper architecture")


def run(*args):
    subprocess.run(list(map(str, args)), check=True)


def prepare():
    cache = STAGE.parent / ARCHIVE
    cache.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=STAGE.parent) as tmp:
        if not cache.exists():
            source = f"https://github.com/sparkle-project/Sparkle/releases/download/{VERSION}/{ARCHIVE}"
            run("curl", "--fail", "--location", "--proto", "=https", "--max-time", "150",
                "--output", Path(tmp) / ARCHIVE, source)
            (Path(tmp) / ARCHIVE).replace(cache)
        data = cache.read_bytes()
        if hashlib.sha256(data).hexdigest() != DIGEST:
            raise SystemExit("Updater checksum mismatch. Discard the cached archive and verify its source.")
        verified = Path(tmp) / "verified.zip"
        verified.write_bytes(data)
        fresh = Path(tmp) / "verified"
        run("ditto", "-xk", verified, fresh)
        run("codesign", "--verify", "--deep", "--strict", fresh / FRAMEWORK.relative_to(STAGE))
        if STAGE.exists():
            STAGE.replace(Path(tmp) / "old")
        fresh.replace(STAGE)


def embed(app, enabled):
    framework = app / "Frameworks/Sparkle.framework"
    notice = app / "Resources/Sparkle-LICENSE.txt"
    if framework.exists():
        shutil.rmtree(framework)
    notice.unlink(missing_ok=True)
    if not enabled:
        return
    info = app / "Info.plist"
    meta = plistlib.loads(info.read_bytes())
    features = [os.environ.get("HORIZON_LOCAL_" + f, "0") for f in ("POWER", "DISPLAY", "SENSORS")]
    if len(set(features)) != 1 or features[0] not in ("0", "1"):
        raise SystemExit("Choose one complete release variant before embedding the updater.")
    meta.update(configuration(settings(), server=features[0] == "1"))
    framework.parent.mkdir(exist_ok=True)
    run("ditto", FRAMEWORK, framework)
    shutil.copyfile(STAGE / "LICENSE", notice)
    info.write_bytes(plistlib.dumps(meta))


def sign(app, identity):
    # Developer ID signing happens from the inside out. No deep re-sign.
    framework = app / "Contents/Frameworks/Sparkle.framework"
    folder = framework / "Versions/B"
    for component in [folder / "XPCServices/Downloader.xpc", folder / "XPCServices/Installer.xpc",
                      folder / "Autoupdate", folder / "Updater.app", framework]:
        run("codesign", "--force", "--preserve-metadata=identifier,entitlements", "--options", "runtime",
            "--timestamp", "--sign", identity, component)
    run("codesign", "--verify", "--deep", "--strict", framework)


if __name__ == "__main__":
    raise SystemExit("Standalone Mac updates are retired. Use the Mac App Store.")
