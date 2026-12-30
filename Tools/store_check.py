#!/usr/bin/env python3
"""Check real Store artifacts locally. This never exports or uploads either app."""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile
from uuid import UUID

from config import settings, valid_setup_host
from public_payload import check_public_file

ROOT = Path(__file__).resolve().parents[1]
CATALOG = {"horizon.mac.monthly": ("P1M", "4.99"), "horizon.mac.annual": ("P1Y", "49.99")}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def check_catalog(catalog):
    group, = catalog["subscriptionGroups"]
    plans = group["subscriptions"]
    require(len(plans) == 2 and {plan["productID"] for plan in plans} == CATALOG.keys()
            and not catalog["products"] and not catalog["nonRenewingSubscriptions"],
            "Offer must contain only the two billing periods.")
    for plan in plans:
        require((plan["recurringSubscriptionPeriod"], plan["displayPrice"]) == CATALOG[plan["productID"]]
                and plan["subscriptionGroupID"] == group["id"] and plan["groupNumber"] == 1,
                "Check price, billing period and group.")
        localized = [item for item in plan.get("localizations", []) if item.get("locale") == "en_US"]
        require(len(localized) == 1 and 0 < len(localized[0]["displayName"].strip()) <= 35
                and 0 < len(localized[0]["description"].strip()) <= 55,
                "Check the US subscription name and description against App Store Connect.")
        require(plan.get("familyShareable") is False, "Sharing a device must not share a purchase.")
        trial = plan["introductoryOffer"]
        require(trial["paymentMode"] == "free" and trial["subscriptionPeriod"] == "P2W",
                "Both periods need the same two-week trial.")


def read(*args):
    return subprocess.check_output(args, stderr=subprocess.DEVNULL)


def app(path):
    if path.suffix == ".xcarchive":
        path = path / "Products/Applications/Horizon.app"
    require(path.is_dir() and path.suffix == ".app" and not path.is_symlink(), "Expected a built app or archive.")
    return path.resolve()


def build_ids(path):
    """Map every Mach-O slice to the UUID used to symbolicate its crash reports."""
    ids = {}
    for line in read("xcrun", "dwarfdump", "--uuid", path).decode().splitlines():
        match = re.fullmatch(r"UUID: ([a-fA-F0-9-]{36}) \(([^)]+)\) .+", line)
        require(match, "Unreadable binary or crash symbol identifier.")
        identifier, arch = match.groups()
        require(arch not in ids, "Repeated architecture in crash symbol report.")
        ids[arch] = UUID(identifier)
    require(ids, "No binary or crash symbol identifiers found.")
    return ids


def check_archive(archive, products):
    if archive.suffix != ".xcarchive":
        return  # A bare .app can still be checked locally without its archive.
    require(not archive.is_symlink() and not (archive / "Info.plist").is_symlink()
            and not (archive / "dSYMs").is_symlink(), "Expected a self-contained archive.")
    props = plistlib.loads((archive / "Info.plist").read_bytes())["ApplicationProperties"]
    main = products[0][1]
    require(props["ApplicationPath"] == "Applications/Horizon.app" and all(
        props[key] == main[key] for key in ("CFBundleIdentifier", "CFBundleShortVersionString", "CFBundleVersion")
    ), "Archive metadata differs from the signed app.")
    for bundle, info in products:
        symbols = archive / "dSYMs" / (bundle.name + ".dSYM")
        require(symbols.is_dir() and not symbols.is_symlink(), f"Missing crash symbols for {bundle.name}.")
        require(not any(part.is_symlink() for part in symbols.rglob("*")),
                "Crash symbols must be stored inside the archive.")
        directory = bundle / "Contents/MacOS" if info["CFBundleSupportedPlatforms"] == ["MacOSX"] else bundle
        ids = build_ids(directory / info["CFBundleExecutable"])
        require(set(ids) == set(props["Architectures"]) and ids == build_ids(symbols),
                f"Crash symbols or architecture mismatch for {bundle.name}.")
    print("Verified archive metadata and crash symbols for", ", ".join(p.name for p, _ in products))


def symbol_sources(mac, phone, exported_from, distribution):
    # Organizer may re-sign the apps at export. Inspect the signatures of the
    # supplied products and compare their executables with the original dSYMs.
    if exported_from:
        require(mac.suffix == phone.suffix == ".app", "Use --symbols-from with two exported apps.")
    sources = exported_from or (mac, phone)
    if distribution or exported_from:
        require(all(p.suffix == ".xcarchive" for p in sources),
                "Provide both Xcode archives or add --symbols-from MAC PHONE for exported apps.")
    return sources


def check_privacy(manifest, *, store_mac=False):
    require(manifest.get("NSPrivacyTracking") is False and manifest.get("NSPrivacyTrackingDomains") == [],
            "Review tracking declarations.")
    collected = manifest.get("NSPrivacyCollectedDataTypes", [])
    expected = {"NSPrivacyCollectedDataType" + kind for kind in
                ("UserID", "DeviceID", "PurchaseHistory")} if store_mac else set()
    require(isinstance(collected, list) and len(collected) == len(expected)
            and all(isinstance(entry, dict)
                    and entry.get("NSPrivacyCollectedDataTypeLinked") is True
                    and entry.get("NSPrivacyCollectedDataTypeTracking") is False
                    and entry.get("NSPrivacyCollectedDataTypePurposes") ==
                    ["NSPrivacyCollectedDataTypePurposeAppFunctionality"] for entry in collected)
            and {entry.get("NSPrivacyCollectedDataType") for entry in collected} == expected,
            "Review the purchase and account disclosures for this platform.")
    entries = manifest["NSPrivacyAccessedAPITypes"]
    declared = {entry["NSPrivacyAccessedAPIType"]: set(entry["NSPrivacyAccessedAPITypeReasons"]) for entry in entries}
    reasons = {"UserDefaults": {"CA92.1"}, "SystemBootTime": {"35F9.1"}, "DiskSpace": {"85F4.1"},
               "FileTimestamp": {"3B52.1", "C617.1"}}
    require(len(entries) == len(declared) and declared == {"NSPrivacyAccessedAPICategory" + name: values
            for name, values in reasons.items()}, "Review privacy API reasons for this release.")


def check_companion(info, signatures, *, preparing_export=False):
    # Prefixes can predate the team ID. Read each actual signed identity.
    shared = set()
    for position in (1, 2):
        item = info[position]
        rights = signatures[position]["entitlements"]
        app_id = rights["application-identifier"]
        prefix, _, name = app_id.partition(".")
        require(prefix and name == item["CFBundleIdentifier"], "Unexpected signed application identifier.")
        group = prefix + "." + info[1]["CFBundleIdentifier"] + ".health"
        require(item.get("HorizonHealthGroup") == group and
                set(rights["keychain-access-groups"]) == {app_id, group}, "Check widget access to health records.")
        shared.add(group)
    require(len(shared) == 1, "Different health record groups.")
    require("aps-environment" not in signatures[2]["entitlements"], "The widget must never register for push.")
    target = info[1].get("HorizonPushEnvironment") or ""
    phone = signatures[1]
    signed = phone["entitlements"].get("aps-environment") or ""
    # Xcode creates a development-signed archive, then signs the actual
    # distribution package with the production entitlement. Never allow
    # this intermediate state on an exported app or for --distribution.
    pending = (preparing_export and target == "production" and signed == "development"
               and not phone["distribution"] and phone["entitlements"].get("get-task-allow") is True
               and phone.get("profile_push") == "development")
    require(target in {"", "development", "production"}
            and (info[0].get("HorizonPushEnvironment") or "") == target and (target == signed or pending),
            "The Mac, iPhone and signed notification environment must agree.")
    if pending:
        print("Pre-export archive only. Verify production push in the signed IPA before distribution.")


def profile_ready(profile, info, signature, now):
    # Inspect the profile in the exported app. A local match alone never
    # replaces Apple validation of the actual signed upload.
    if (not profile or "ProvisionedDevices" in profile or profile.get("ProvisionsAllDevices")
            or profile.get("ExpirationDate", datetime.min) <= now
            or signature["team"] not in profile.get("TeamIdentifier", [])
            or not signature.get("certificate")
            or signature["certificate"] not in profile.get("DeveloperCertificates", [])):
        return False
    allowed = profile.get("Entitlements", {})
    identity = allowed.get("application-identifier") or allowed.get("com.apple.application-identifier")
    if not identity or identity.partition(".")[2] != info["CFBundleIdentifier"]:
        return False
    effective = signature["entitlements"]
    signed_id = effective.get("application-identifier") or effective.get("com.apple.application-identifier")
    # The app and widget both need the health group in the actual export.
    # Only accept exact grants or a wildcard scoped to this app's ID prefix.
    groups = effective.get("keychain-access-groups", [])
    grants = allowed.get("keychain-access-groups", [])
    prefix = identity.partition(".")[0] + "."
    if not isinstance(groups, list) or not isinstance(grants, list):
        return False
    for group in groups:
        if (not isinstance(group, str) or not group.startswith(prefix) or "*" in group
                or (group not in grants and prefix + "*" not in grants)):
            return False
    return bool(identity == signed_id and not allowed.get("get-task-allow")
                and not allowed.get("com.apple.security.get-task-allow")
                and allowed.get("aps-environment") == effective.get("aps-environment"))


def check_hosting_binary(binary, *, store_mac):
    # These are public protocol markers. Billing and push provider keys
    # belong only to the service, never in a client app or widget.
    require(not any(item in binary for item in (
        b"-----BEGIN PRIVATE KEY-----", b"-----BEGIN EC PRIVATE KEY-----", b"-----BEGIN RSA PRIVATE KEY-----",
        b"STORE_IAP_KEY", b"APNS_PRIVATE_KEY")), "Check for embedded provider credentials.")
    markers = (b"Horizon.Store.Hosting.v1", b"Horizon/store/1/", b"https://horizon.x-dream.tech/membership",
               b"https://horizon.x-dream.tech/membership/sandbox")
    require(all((item in binary) == store_mac for item in markers),
            "Check Store hosting membership is present only in the Mac build.")
    if store_mac:
        require(markers[-2] in binary.replace(markers[-1], b""), "Missing distinct production membership endpoint.")


def check_store_hardware(binary):
    # Also reject a dormant privileged registration path, even if the helper
    # itself was left out of the bundle. Both checks run before and after export.
    require(not any(item in binary for item in (
        b"CGVirtualDisplay", b"IOHIDEventSystemClient", b"AppleSMC",
        b"HorizonPower.plist", b"/usr/bin/pmset")),
        "Experimental hardware or power helper code in the Mac App Store build.")
    require(all(item in binary for item in (
        b"SCContentSharingPicker", b"IOPSCopyExternalPowerAdapterDetails", b"IOPSGetPowerSourceDescription")),
        "Missing a required screen sharing or power source integration.")


def check_resources(path):
    """Reject local credentials, diagnostic exports and links outside the product."""
    root = path.resolve(strict=True)
    reserved = {".env", ".git", ".dev.vars", ".npmrc", ".netrc", ".wrangler", "local.xcconfig",
                "horizonpower", "horizonmicrophone", "horizon-watch", "sparkle.framework"}
    private = {".storekit", ".xctest", ".p8", ".p12", ".pem", ".key", ".pfx",
               ".keychain", ".keychain-db", ".cer", ".csr", ".har", ".log", ".ips", ".trace",
               ".mobileconfig", ".sqlite", ".xcconfig", ".xcresult", ".xcarchive", ".dsym"}
    for item in root.rglob("*"):
        if item.is_symlink():
            try:
                contained = item.resolve(strict=True).is_relative_to(root)
            except (OSError, RuntimeError):
                contained = False
            require(contained, "Broken or external link inside the product.")
        name = item.name.casefold()
        require(not (name in reserved or item.suffix.lower() in private
                     or name.startswith((".env.", ".dev.vars.", "authkey_", "subscriptionkey_"))),
                "Unexpected test, private or direct-only resource.")
        if not item.is_symlink() and not item.is_dir():
            check_public_file(item)


def check_shortcut_descriptions(metadata):
    # Apple can report ITMS-90626 during processing, after Validate App passes.
    # Check the generated description fields, not Swift names or spoken phrases.
    actions = metadata.get("actions") if isinstance(metadata, dict) else None
    require(isinstance(actions, dict) and {"ConnectSavedMac", "MonitorSavedMac"} <= actions.keys(),
            "The companion is missing its desktop or monitoring shortcut.")
    for action in actions.values():
        details = action.get("descriptionMetadata") if isinstance(action, dict) else None
        description = details.get("descriptionText") if isinstance(details, dict) else None
        text = description.get("key") if isinstance(description, dict) else None
        require(isinstance(text, str) and text.strip(), "Missing shortcut description.")
        require(not re.search(r"\bmac\b", text, re.IGNORECASE),
                "ITMS-90626. Remove the device name from the App Intent description.")


def version(value):
    require(isinstance(value, str) and bool(re.fullmatch(r"[0-9]+(?:[.][0-9]+){0,2}", value)),
            "Unexpected version format.")
    parts = tuple(map(int, value.split(".")))
    return parts + (0,) * (3 - len(parts))


def check_store_marker(info, platform):
    build = version(info.get("CFBundleVersion"))
    if platform == "MacOSX" and build >= (107, 0, 0):
        require(info.get("HorizonStoreHost") is True, "Missing Store host capability marker.")
        require(info.get("CFBundleDisplayName", "Horizon") == "Horizon"
                and info.get("CFBundleName", "Horizon") == "Horizon", "Unexpected Store display name.")


def inspect_payload(path, platform):
    """Static checks shared by unsigned preflight and final signature verification."""
    directory = path / "Contents" if platform == "MacOSX" else path
    check_resources(path)
    info = plistlib.loads((directory / "Info.plist").read_bytes())
    name = info.get("CFBundleExecutable")
    require(isinstance(name, str) and name and Path(name).name == name and name != "..",
            "Invalid executable name.")
    require(info["CFBundleSupportedPlatforms"] == [platform], "Wrong platform. Use a device Release build.")
    check_store_marker(info, platform)
    executable = directory / info["CFBundleExecutable"]
    if platform == "MacOSX":
        executable = directory / "MacOS" / info["CFBundleExecutable"]
    linked = read("otool", "-arch", "all", "-L", executable)
    binary = executable.read_bytes()
    check_hosting_binary(binary, store_mac=platform == "MacOSX")
    require(not any(b in linked for b in (b"StoreKitTest.", b"XCTest.", b"Sparkle.")), "Unexpected test or updater link.")
    if platform == "MacOSX":
        require(b"/StoreKit.framework/" in linked and all(key.encode() in binary for key in CATALOG),
                "Missing the Mac subscription implementation.")
        require(set(read("lipo", "-archs", executable).split()) == {b"arm64", b"x86_64"},
                "The release archive must include both Mac architectures.")
        require(not any(k.startswith("SU") for k in info), "Remove direct update configuration.")
        require(not any((directory / p).exists() for p in ("Helpers", "Library/LaunchDaemons", "PlugIns"))
                and (directory / "Resources/Horizon.icns").is_file(), "Check the Store resources.")
        check_store_hardware(binary)
    else:
        require(b"/StoreKit.framework/" not in linked and not any(k.encode() in binary for k in CATALOG),
                "The companion and widget must stay free of checkout.")
    if path.suffix == ".app":
        if platform == "iPhoneOS":
            check_shortcut_descriptions(json.loads((directory / "Metadata.appintents/extract.actionsdata").read_bytes()))
        resources = directory / "Resources" if platform == "MacOSX" else directory
        manifest = plistlib.loads((resources / "PrivacyInfo.xcprivacy").read_bytes())
        check_privacy(manifest, store_mac=platform == "MacOSX")
        expected = ROOT / ("Store" if platform == "MacOSX" else "Sources/App") / "PrivacyInfo.xcprivacy"
        require(manifest == plistlib.loads(expected.read_bytes()),
                "Reconcile the shipped privacy manifest.")
    return info


def inspect(signer, path, platform):
    read("codesign", "--verify", "--strict", "--deep", path)
    signature = plistlib.loads(read(signer, path))
    if signature["distribution"]:
        # A matching certificate label alone is insufficient.
        read("codesign", "--verify", "--strict", "-R=anchor apple generic", path)
    info = inspect_payload(path, platform)
    directory = path / "Contents" if platform == "MacOSX" else path
    if platform == "MacOSX":
        rights = signature["entitlements"]
        baseline = plistlib.loads((ROOT / "Config/Store.entitlements").read_bytes())
        require(baseline["com.apple.security.app-sandbox"] is True and baseline.items() <= rights.items(),
                "Missing Mac sandbox or declared permissions.")
        extra = set(rights) - set(baseline)
        require(extra <= {"com.apple.application-identifier", "com.apple.developer.team-identifier",
                          "com.apple.security.get-task-allow", "keychain-access-groups", "application-identifier",
                          "com.apple.developer.associated-application-identifier"},
                "Review unexpected Mac permissions.")
    embedded = directory / ("embedded.provisionprofile" if platform == "MacOSX" else "embedded.mobileprovision")
    if embedded.exists():
        profile = plistlib.loads(read("security", "cms", "-D", "-i", embedded))
        signature["profile_push"] = profile.get("Entitlements", {}).get("aps-environment")
        signature["store_profile"] = profile_ready(profile, info, signature, datetime.now(timezone.utc).replace(tzinfo=None))
    else:
        # The personal Mac build can run without a profile. This check is
        # specifically for our Store exports, which require all three.
        signature["store_profile"] = False
    return info, signature


def blockers(info, signatures):
    missing = []
    for label, data, signature in zip(("Mac", "iPhone", "Widget"), info, signatures, strict=True):
        if not signature.get("store_profile"):
            missing.append(label + " needs a valid App Store profile matching its signature.")
        if data["CFBundleIdentifier"].startswith("org.example."):
            missing.append(label + " uses a placeholder app identifier.")
        if not signature["distribution"] or not signature["team"]:
            missing.append(label + " needs a distribution signature.")
        if any(signature["entitlements"].get(key) for key in ("get-task-allow", "com.apple.security.get-task-allow")):
            missing.append(label + " still has the debugger entitlement.")
    if len({signature["team"] for signature in signatures}) > 1:
        missing.append("Use the same registered Apple team for all three targets.")
    if not valid_setup_host(info[0].get("HorizonSetupHost")) or info[0].get("HorizonSetupHost") != info[1].get("HorizonSetupHost"):
        missing.append("Set matching discovery services.")
    elif info[0].get("HorizonSetupHost") != "horizon.x-dream.tech":
        missing.append("Store purchases can only be verified on the approved Horizon domain.")
    if (signatures[1]["entitlements"].get("aps-environment") != "production"
        or any(item.get("HorizonPushEnvironment") != "production" for item in info[:2])):
        missing.append("Background task alerts lack matching production push configuration.")
    return missing


def check_upgrade(previous, current):
    """Compare *signed* access and product identities across the update."""
    require(len(previous) == len(current) == 3, "Supply all three update targets.")
    # Matching unsigned products or a mixed-team baseline prove nothing
    # about the Keychain data a customer will be able to read after updating.
    teams = {sig["team"] for products in (previous, current) for _, sig in products}
    require(len(teams) == 1 and all(teams), "Verify the same signing team on all six products.")
    for products in (previous, current):
        require(len({(item["CFBundleVersion"], item["CFBundleShortVersionString"])
                     for item, _ in products}) == 1, "Mixed builds in the update comparison.")
    for (old, before), (new, after) in zip(previous, current):
        require(old["CFBundleIdentifier"] == new["CFBundleIdentifier"]
                and old["CFBundleSupportedPlatforms"] == new["CFBundleSupportedPlatforms"],
                "A product or platform changed.")
        require(version(old["CFBundleVersion"]) < version(new["CFBundleVersion"])
                and version(old["CFBundleShortVersionString"]) <= version(new["CFBundleShortVersionString"]),
                "An update must advance the build without rolling back the release.")
        require(before["team"] == after["team"], "Signing team changed. Verify migration before updating.")
        for permission in ("application-identifier", "com.apple.application-identifier",
                           "com.apple.security.app-sandbox", "keychain-access-groups",
                           "com.apple.security.application-groups"):
            def normalized(rights):
                value = rights.get(permission)
                return sorted(value) if isinstance(value, list) else value
            require(normalized(before["entitlements"]) == normalized(after["entitlements"]),
                    "Access to previously saved data may change.")
        require(old.get("HorizonHealthGroup") == new.get("HorizonHealthGroup"),
                "Widget data location changed.")
        for key in ("LSMinimumSystemVersion", "MinimumOSVersion"):
            if key in old:
                require(key in new and version(new[key]) <= version(old[key]),
                        "Review the new minimum system version before removing support for existing devices.")
        require(set(old.get("UIDeviceFamily", [])) <= set(new.get("UIDeviceFamily", [])),
                "An existing device family can no longer update.")
        for key in ("aps-environment", "com.apple.security.network.server", "com.apple.security.network.client"):
            original = before["entitlements"].get(key)
            require(not original or after["entitlements"].get(key) == original,
                    "A previously authorized connection or notification capability changed.")
        for key in ("HorizonSetupHost", "HorizonPushEnvironment"):
            require(not old.get(key) or new.get(key) == old[key],
                    "Review discovery and push continuity before upgrading.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mac", type=Path)
    parser.add_argument("iphone", type=Path)
    parser.add_argument("--distribution", action="store_true", help="Fail on local signatures or missing release configuration.")
    parser.add_argument("--symbols-from", nargs=2, type=Path, metavar=("MAC", "PHONE"),
                        help="Check exported signed apps against the crash symbols from their original Xcode archives.")
    parser.add_argument("--upgrade-from", nargs=2, type=Path, metavar=("MAC", "PHONE"),
                        help="Compare the previous signed Mac, companion and embedded widget with this release.")
    args = parser.parse_args()
    mac_symbols, phone_symbols = symbol_sources(args.mac, args.iphone, args.symbols_from, args.distribution)
    os.environ.setdefault("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")
    check_catalog(json.loads((ROOT / "Config/MacPlans.storekit").read_text()))
    mac, phone = app(args.mac), app(args.iphone)
    widget = phone / "PlugIns/HorizonHealth.appex"
    config = settings()
    with tempfile.TemporaryDirectory() as temp:
        signer = Path(temp) / "signature"
        read("xcrun", "swiftc", ROOT / "Tools/StoreSignature.swift", "-o", signer)
        items = [inspect(signer, p, kind) for p, kind in (
            (mac, "MacOSX"), (phone, "iPhoneOS"), (widget, "iPhoneOS"))]
        check_archive(mac_symbols, [(mac, items[0][0])])
        check_archive(phone_symbols, [(phone, items[1][0]), (widget, items[2][0])])
        if args.upgrade_from:
            old_mac, old_phone = map(app, args.upgrade_from)
            previous = []
            for path, directory in ((old_mac, old_mac / "Contents"), (old_phone, old_phone),
                                    (old_phone / "PlugIns/HorizonHealth.appex", old_phone / "PlugIns/HorizonHealth.appex")):
                read("codesign", "--verify", "--strict", "--deep", path)
                previous.append((plistlib.loads((directory / "Info.plist").read_bytes()),
                                 plistlib.loads(read(signer, path))))
            check_upgrade(previous, items)
            print("Upgrade preflight passed for all three identities, signed storage access and version order.")
    info, signatures = zip(*items)
    if config.get("HORIZON_TEAM"):
        require(all(not s["team"] or s["team"] == config["HORIZON_TEAM"] for s in signatures),
                "Signed product belongs to a different team than the local project.")
    require(len({(i["CFBundleShortVersionString"], i["CFBundleVersion"]) for i in info}) == 1, "Versions differ.")
    require([i["CFBundleIdentifier"] for i in info] == [config["HORIZON_STORE_MAC_ID"],
            config["HORIZON_IOS_ID"], config["HORIZON_IOS_ID"] + ".healthwidget"], "Unexpected app identity.")
    require(config["HORIZON_STORE_MAC_ID"] not in {
            config["HORIZON_MAC_ID"], config["HORIZON_IOS_ID"], config["HORIZON_IOS_ID"] + ".healthwidget"},
            "Use a separate identifier for the Store Mac app.")
    check_companion(info, signatures, preparing_export=(
        not args.distribution and args.mac.suffix == args.iphone.suffix == ".xcarchive"))
    print("Local package checks passed for", info[0]["CFBundleShortVersionString"], "build", info[0]["CFBundleVersion"])
    missing = blockers(info, signatures)
    for problem in missing:
        print("HOLD", problem)
    print("A package check cannot approve sales. Verify App Store Connect, delivery, privacy and field results separately.")
    return 1 if args.distribution and missing else 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (KeyError, ValueError, OSError, plistlib.InvalidFileException, subprocess.CalledProcessError) as exc:
        # Do not dump a signing report or local paths into the build log.
        raise SystemExit("Archive check failed. " + (str(exc) if type(exc) is ValueError else type(exc).__name__))
