"""Check an iPhone app and its widget before installing either one."""
from datetime import datetime, timezone
from pathlib import Path
import os
import plistlib
import re
import subprocess
import sys


def require(condition, reason):
    if not condition:
        raise ValueError(reason)


def inspect_pair(app, bundle, platform):
    plugins = app / "PlugIns"
    widget = plugins / "HorizonHealth.appex"
    # The Xcode simulator baseline may also contain its test unit and symbols.
    extras = {"MacPlanTests.xctest", "MacPlanTests.xctest.dSYM"} if platform == "iPhoneSimulator" else set()
    require(not plugins.is_symlink() and plugins.is_dir()
            and {p.name for p in plugins.iterdir()} - extras == {widget.name},
            "The companion needs its matching Health widget.")
    versions = []
    for package, identity, executable in ((app, bundle, "Horizon"), (widget, bundle + ".healthwidget", "HorizonHealth")):
        info = package / "Info.plist"
        binary = package / executable
        require(not package.is_symlink() and not info.is_symlink() and info.is_file(),
                "The companion package is incomplete.")
        p = plistlib.loads(info.read_bytes())
        require(p.get("CFBundleIdentifier") == identity and p.get("CFBundleSupportedPlatforms") == [platform],
                "The app or widget has the wrong identity or platform.")
        require(p.get("CFBundleExecutable") == executable and not binary.is_symlink() and binary.is_file()
                and binary.stat().st_size > 0 and os.access(binary, os.X_OK), "Missing app or widget executable.")
        if package == widget:
            require(p.get("NSExtension", {}).get("NSExtensionPointIdentifier") == "com.apple.widgetkit-extension",
                    "Unexpected extension type.")
        versions.append((p.get("CFBundleVersion"), p.get("CFBundleShortVersionString")))
    require(versions[0] == versions[1] and all(versions[0]), "App and widget versions differ.")
    return versions[0][0]


def verify_pair(app, bundle, platform):
    version = inspect_pair(app, bundle, platform)
    subprocess.run(["codesign", "--verify", "--strict", "--deep", str(app)], check=True)
    return version


def verify_devices(profiles, udid, team):
    teams = set()
    for profile in profiles:
        require(udid in profile.get("ProvisionedDevices", []), "Both profiles must include this iPhone.")
        identifiers = profile.get("TeamIdentifier", [])
        require(len(identifiers) == 1 and identifiers[0], "Missing signing team.")
        teams.add(identifiers[0])
    require(len(profiles) == 2 and len(teams) == 1 and (not team or team in teams),
            "This app and widget need the same signing team.")


def check_development_pair(host, pair, profiles, config, project, now):
    """A pre-export archive is not necessarily installable on a test device."""
    from store_check import check_companion

    require(len(pair) == len(profiles) == 2, "Provide the signed app and widget.")
    infos, signatures = zip(*pair)
    for key, setting in (("CFBundleVersion", "CURRENT_PROJECT_VERSION"),
                         ("CFBundleShortVersionString", "MARKETING_VERSION")):
        versions = set(re.findall(rf"(?m)^\s*{setting}\s*=\s*([\d.]+);", project))
        require(versions == {host[key]} and all(p[key] == host[key] for p in infos),
                "Rebuild the test pair for the current project version.")
    require(host["CFBundleIdentifier"] == config["HORIZON_STORE_MAC_ID"]
            and host.get("HorizonSetupHost") == infos[0].get("HorizonSetupHost")
            == config["HORIZON_SETUP_HOST"], "The Store test apps must use the configured service.")
    check_companion([host, *infos], [{}, *signatures])
    team = config["HORIZON_TEAM"]
    for (info, signature), suffix, profile in zip(pair, ("", ".healthwidget"), profiles):
        rights = signature["entitlements"]
        allowed = profile["Entitlements"]
        expires = profile.get("ExpirationDate")
        require(isinstance(expires, datetime) and expires.replace(tzinfo=timezone.utc) > now
                and "iOS" in profile.get("Platform", []) and not profile.get("ProvisionsAllDevices"),
                "Check the iOS development profile and its expiration.")
        require(signature["team"] == rights.get("com.apple.developer.team-identifier")
                == allowed.get("com.apple.developer.team-identifier") == team
                and profile.get("TeamIdentifier") == [team] and signature.get("certificate")
                and signature["certificate"] in profile["DeveloperCertificates"]
                and info["CFBundleIdentifier"] == config["HORIZON_IOS_ID"] + suffix
                and allowed.get("application-identifier") == rights["application-identifier"]
                and rights.get("get-task-allow") is True and allowed.get("get-task-allow") is True
                and not signature["distribution"], "Wrong profile, development signer or app identity.")
        if "aps-environment" in rights:
            require(rights["aps-environment"] == allowed.get("aps-environment") == "development",
                    "A development build needs development notifications.")
    require(set(profiles[0].get("ProvisionedDevices", [])).intersection(profiles[1].get("ProvisionedDevices", [])),
            "No common test device for the iPhone app and widget.")


def prepared_pair(directory, config, work, udid=None):
    """Check the exact private test copies without launching them, registering devices or signing."""
    from store_check import ROOT, check_resources, inspect, read
    from store_sandbox import check_app, DEVELOPMENT_APP, LEGACY_TEST_NAME

    mac = directory / DEVELOPMENT_APP
    archived = not mac.exists() and not mac.is_symlink()
    if archived:
        mac = directory / (LEGACY_TEST_NAME + ".app")
    app = directory / "iPhone" / "Horizon.app"
    require(not mac.is_symlink() and not app.parent.is_symlink(), "Expected a local device-test pair.")
    check_app(mac, config, archived_pair=archived)
    check_resources(mac)
    host = plistlib.loads((mac / "Contents/Info.plist").read_bytes())
    inspect_pair(app, config["HORIZON_IOS_ID"], "iPhoneOS")
    signer = work / "signature"
    read("xcrun", "swiftc", ROOT / "Tools/StoreSignature.swift", "-o", signer)
    pair, profiles = [], []
    for package in (app, app / "PlugIns/HorizonHealth.appex"):
        read("codesign", "--verify", "--strict", "-R=anchor apple generic", package)
        pair.append(inspect(signer, package, "iPhoneOS"))
        profiles.append(plistlib.loads(read("security", "cms", "-D", "-i", package / "embedded.mobileprovision")))
    project = (ROOT / "Horizon.xcodeproj/project.pbxproj").read_text()
    check_development_pair(host, pair, profiles, config, project, datetime.now(timezone.utc))
    if udid is not None:
        verify_devices(profiles, udid, config["HORIZON_TEAM"])
    return app


if __name__ == "__main__":
    try:
        print(verify_pair(Path(sys.argv[1]), sys.argv[2], "iPhoneSimulator"))
    except (ValueError, OSError, plistlib.InvalidFileException, subprocess.CalledProcessError) as issue:
        sys.exit(f"Update rejected. {issue}")
