"""Build a Mac development app and query Apple for plans without initiating a purchase."""
import argparse
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile

from config import ROOT, settings
from store_check import check_resources, require

DEVELOPMENT_NAME = "Horizon Development"
DEVELOPMENT_APP = DEVELOPMENT_NAME + ".app"
LEGACY_TEST_NAME = "Horizon Store Test"
CATALOG = ROOT / ".build" / "AppleStoreCatalog"


def unregister_build_products():
    # Xcode registers even the XCTest host as an application. Keep those two
    # transient paths out of Open With. Never unregister by bundle identifier.
    tool = Path("/System/Library/Frameworks/CoreServices.framework/Frameworks/"
                "LaunchServices.framework/Support/lsregister")
    if not tool.is_file():
        return
    for config in ("Debug", "Release"):
        app = CATALOG / "Build" / "Products" / config / DEVELOPMENT_APP
        if not app.is_dir() or app.resolve() != app:
            continue
        try:
            subprocess.run([tool, "-u", app], check=True, capture_output=True, timeout=8)
        except (OSError, subprocess.SubprocessError):
            print("Xcode’s temporary Mac app may still appear in Open With.", file=sys.stderr)


def check_profile(profile, team, bundle, device, now):
    allowed = profile.get("Entitlements", {})
    expires = profile.get("ExpirationDate")
    prefix = profile.get("ApplicationIdentifierPrefix", [])
    require(team in profile.get("TeamIdentifier", []) and len(prefix) == 1
            and allowed.get("com.apple.application-identifier") == f"{prefix[0]}.{bundle}"
            and allowed.get("com.apple.developer.team-identifier") == team,
            "Require a development profile for this exact Mac app and team.")
    require(device and device in profile.get("ProvisionedDevices", [])
            and not profile.get("ProvisionsAllDevices") and isinstance(expires, datetime)
            and expires.replace(tzinfo=timezone.utc) > now,
            "The development profile must be current and include this Mac.")


def check_development_name(info, *, archived_pair=False):
    # Previous signed device-test pairs can still validate an iPhone upgrade.
    # They are never valid inputs for a new Mac installation.
    version = info.get("CFBundleVersion")
    legacy = archived_pair and isinstance(version, str) and bool(re.fullmatch("[1-9][0-9]{0,2}", version)) and int(version) <= 112
    name = info.get("CFBundleDisplayName")
    require(info.get("HorizonStoreHost") is True and info.get("CFBundleExecutable") == "Horizon"
            and ((name == DEVELOPMENT_NAME and info.get("CFBundleName") == DEVELOPMENT_NAME)
                 or (legacy and name == LEGACY_TEST_NAME)),
            "Use the signed Horizon Development target for Mac testing.")


def check_app(path, values, *, testing=False, archived_pair=False):
    contents = path / "Contents"
    bundle, team = values["HORIZON_STORE_MAC_ID"], values["HORIZON_TEAM"]
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == bundle, "Unexpected Mac app identifier.")
    check_development_name(info, archived_pair=archived_pair)
    if testing:
        check_test_bundle(path)
    else:
        require(not list(contents.rglob("*.storekit")) and not list(contents.rglob("*.xctest")),
                "Unexpected test resources in the development app.")
    subprocess.run(["codesign", "--verify", "--strict", "--deep", "-R=anchor apple generic", path],
                   check=True, capture_output=True)
    signed = subprocess.run(["codesign", "-dv", "--verbose=4", "--entitlements", ":-", path],
                            check=True, capture_output=True)
    rights = plistlib.loads(signed.stdout)
    require(b"Authority=Apple Development:" in signed.stderr
            and rights.get("com.apple.security.app-sandbox") is True
            and rights.get("com.apple.developer.team-identifier") == team,
            "Expected a sandboxed Apple Development build for this team.")
    profile = plistlib.loads(subprocess.run(
        ["security", "cms", "-D", "-i", contents / "embedded.provisionprofile"],
        check=True, capture_output=True).stdout)
    device = json.loads(subprocess.run(["system_profiler", "-json", "SPHardwareDataType"],
                                        check=True, capture_output=True).stdout)["SPHardwareDataType"][0]
    check_profile(profile, team, bundle, device["provisioning_UDID"], datetime.now(timezone.utc))
    require(rights.get("com.apple.application-identifier") == profile["Entitlements"]["com.apple.application-identifier"],
            "The signed application identifier differs from the development profile.")


def check_test_bundle(app):
    # Derived data can retain a previous scheme's plug-ins between builds.
    bundles = list(app.rglob("*.xctest"))
    require(bundles == [app / "Contents/PlugIns/StoreCatalogTests.xctest"] and bundles[0].is_dir()
            and not bundles[0].is_symlink()
            and not list(app.rglob("*.storekit")),
            "Use fresh catalog build products without a simulated store or purchase tests.")


def catalog_groups(apple_id, fixture):
    groups = fixture.get("subscriptionGroups") or []
    sample_id = groups[0].get("id") if len(groups) == 1 else None
    require(all(isinstance(g, str) and re.fullmatch(r"[1-9][0-9]{0,18}", g)
                for g in (apple_id, sample_id)) and apple_id != sample_id,
            "Supply the real App Store Connect subscription group with --group-id.")
    return apple_id, sample_id


def trial_cutoff(value, now):
    if value is None:
        return 0
    require(re.fullmatch(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z", value),
            "Use a UTC trial start time such as 2026-12-27T18:00:00Z.")
    start = datetime.strptime(value, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    require(0 < start.timestamp() <= now.timestamp(), "Choose a trial start time in the past.")
    return int(start.timestamp())


def checked_result(log, code, cutoff, *, require_renewal=False):
    require(not re.search(r"(exceeded execution time allowance|test timed out|timed out waiting for .*test runner)",
                          log, re.IGNORECASE),
            "Apple test did not finish. Unlock the Mac, check for a pending App Store prompt and retry "
            "only the read-only check. Do not repeat checkout.")
    require("Sample subscription group returned" not in log,
            "The local test store is still active. In Xcode run HorizonSandbox on My Mac "
            "with StoreKit Configuration set to None. Stop that run and repeat this check before checkout.")
    require("No verified Apple sandbox trial since the requested time." not in log,
            "No verified Apple sandbox trial since the requested time. Check the signed-in test account "
            "and the time before retrying verification. Do not repeat the purchase.")
    require("Several trials matched." not in log,
            "Several trials matched. Use a more recent start time. Do not repeat the purchase.")
    for reason in ("Missing Apple subscription group.", "Unexpected subscription group.",
                   "Storefront did not return both plans.", "Missing introductory offer.",
                   "Unexpected simulator resources in the test host."):
        require(reason not in log, reason + " Do not proceed to checkout.")
    require(code == 0 and re.search(r"AppleCatalogTests testPublishedPlanTerms\]' passed", log),
            "The signed check did not pass. Inspect both products and introductory offers in App Store Connect.")
    regions = set(re.findall(r"^Horizon catalog storefront ([A-Z]{3})\s*$", log, re.M))
    require(len(regions) == 1, "Could not confirm a single storefront for this run.")
    trials = re.findall(r"^Horizon verified sandbox trial horizon\.mac\.(monthly|annual)\s*$", log, re.M)
    require(len(trials) == int(cutoff > 0), "Missing or ambiguous test purchase evidence.")
    renewals = re.findall(r"^Horizon verified sandbox renewal horizon\.mac\.(monthly|annual)\s*$", log, re.M)
    require(not renewals or renewals == trials, "Renewal evidence does not match the trial.")
    require(not require_renewal or renewals,
            "A matching renewal has not been verified yet. Recheck later. Do not repeat the purchase.")
    return regions.pop(), trials[0] if trials else None, bool(renewals)


def verified_expiry(log, plan):
    expired = re.findall(r"^Horizon verified sandbox expiry horizon\.mac\.(monthly|annual)\s*$", log, re.M)
    require(not expired or (expired == [plan] and "Horizon verified sandbox access " not in log
                            and "Horizon trial seconds remaining " not in log),
            "Conflicting subscription expiry evidence. Review the signed test records.")
    return bool(expired)


def trial_status(log, plan):
    active = re.findall(r"^Horizon verified sandbox access horizon\.mac\.(monthly|annual)\s*$", log, re.M)
    require(not active or active == [plan], "Current test access does not match the trial.")
    remaining = re.findall(r"^Horizon trial seconds remaining ([0-9]{1,9})\s*$", log, re.M)
    require(not remaining or (len(remaining) == 1 and active), "Inconsistent trial duration evidence.")
    once = re.search(r"^Horizon repeat trial unavailable\s*$", log, re.M)
    return bool(active), bool(once), int(remaining[0]) if remaining else None


def monthly_evidence(log):
    def confirmed(kind):
        lines = re.findall(rf"^Horizon monthly sandbox {kind} verified\s*$", log, re.M)
        require(len(lines) <= 1, "Duplicate monthly evidence. Check the test run.")
        return bool(lines)

    require(confirmed("purchase"), "No verified monthly test purchase. Do not repeat checkout.")
    access, expiry = confirmed("access"), confirmed("expiry")
    require(not (access and expiry), "Inconsistent monthly subscription state.")
    return confirmed("renewal"), access, expiry


def hosting_evidence(log):
    _, active, _ = monthly_evidence(log)
    require(active, "No active monthly test access. No hosting request confirmed. Do not repeat checkout.")
    require(len(re.findall(r"^Horizon monthly sandbox hosting verified\s*$", log, re.M)) == 1,
            "No unique test service approval. Check the test account and service configuration.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--build-only", action="store_true",
                        help="Build the signed Horizon Development app without launching or testing it.")
    parser.add_argument("--group-id", default=os.environ.get("HORIZON_STORE_GROUP_ID"),
                        help="Numeric subscription group in App Store Connect. May also use HORIZON_STORE_GROUP_ID.")
    parser.add_argument("--allow-provisioning-updates", action="store_true",
                        help="Allow Xcode to refresh profiles for a previously registered Mac.")
    parser.add_argument("--test-local-input", action="store_true",
                        help="Also send one tagged click and keystroke to the test process only. Requires user-granted access.")
    parser.add_argument("--test-hosting", action="store_true",
                        help="Send the current verified monthly test purchase to Horizon’s sandbox for one connection grant. "
                             "Requires --monthly-since. No alert, new purchase or desktop session.")
    history = parser.add_mutually_exclusive_group()
    history.add_argument("--trial-since", metavar="UTC",
                         help="Also require a verified Apple test trial since YYYY-MM-DDTHH:MM:SSZ. Read-only.")
    history.add_argument("--monthly-since", metavar="UTC",
                         help="Check a monthly checkout since YYYY-MM-DDTHH:MM:SSZ even after a prior trial. Read-only.")
    parser.add_argument("--require-renewal", action="store_true",
                        help="Require a later Apple test renewal for the same trial and plan. Needs --trial-since.")
    parser.add_argument("--require-expiry", action="store_true",
                        help="Require verified expired status for that Apple test trial. Needs --trial-since.")
    args = parser.parse_args()
    if args.build_only and any((args.test_hosting, args.test_local_input, args.monthly_since, args.trial_since,
                                args.require_renewal, args.require_expiry)):
        parser.error("Run tests separately from --build-only.")
    if args.test_hosting and (not args.monthly_since or args.test_local_input):
        parser.error("Hosted verification needs --monthly-since and a separate run from local input.")
    if (args.require_renewal or args.require_expiry) and not args.trial_since:
        parser.error("Renewal and expiry checks need --trial-since")
    cutoff = trial_cutoff(args.trial_since, datetime.now(timezone.utc))
    monthly = trial_cutoff(args.monthly_since, datetime.now(timezone.utc))
    fixture = json.loads((ROOT / "Config/MacPlans.storekit").read_text())
    group, sample = ("", "") if args.build_only else catalog_groups(args.group_id, fixture)
    values = settings()
    team, identifier = values.get("HORIZON_TEAM"), values["HORIZON_STORE_MAC_ID"]
    require(team and not identifier.startswith("org.example.") and identifier != values.get("HORIZON_MAC_ID"),
            "Configure the Apple team and separate registered Store identifier first.")
    os.environ.setdefault("DEVELOPER_DIR", "/Applications/Xcode.app/Contents/Developer")
    os.chdir(ROOT)
    work = CATALOG
    work.mkdir(mode=0o700, parents=True, exist_ok=True)
    entitlements = plistlib.loads((ROOT / "Config/Store.entitlements").read_bytes())
    entitlements.update({"com.apple.application-identifier": "$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)",
                         "com.apple.developer.team-identifier": "$(DEVELOPMENT_TEAM)"})
    with tempfile.TemporaryDirectory(dir=work) as temp:
        path = Path(temp) / "Development.entitlements"
        path.write_bytes(plistlib.dumps(entitlements))
        common = ["xcodebuild", "-project", "Horizon.xcodeproj", "-scheme", "HorizonSandbox",
                  "-derivedDataPath", str(work), "-destination", "platform=macOS,arch=" + os.uname().machine,
                  "HZ_STORE_ENTITLEMENTS=" + str(path), "CODE_SIGN_IDENTITY=Apple Development",
                  "HZ_STORE_GROUP_ID=" + group, "HZ_SAMPLE_GROUP_ID=" + sample,
                  "HZ_STORE_TRIAL_SINCE=" + str(cutoff),
                  "HZ_STORE_MONTHLY_SINCE=" + str(monthly),
                  "HZ_TEST_HOSTING=" + ("1" if args.test_hosting else "0"),
                  "HZ_RUN_LOCAL_INPUT=" + ("1" if args.test_local_input else "0"),
                  "HZ_STORE_DEBUG_ID=" + identifier]
        if args.allow_provisioning_updates:
            common.append("-allowProvisioningUpdates")
        test = ["-only-testing:StoreCatalogTests/AppleCatalogTests/testPublishedPlanTerms"]
        if args.test_local_input:
            test.append("-only-testing:StoreCatalogTests/AppleCatalogTests/testTaggedLocalInput")
        # The ordinary Release build can retain local development paths in
        # the Mach-O symbol table. Strip before Xcode signs. Keep test symbols.
        for action, params in (("build", ["-configuration", "Release", "DEPLOYMENT_POSTPROCESSING=YES",
                                          "STRIP_INSTALLED_PRODUCT=YES", "COPY_PHASE_STRIP=YES"]),
                               ("build-for-testing", test), ("test-without-building", test)):
            # A locked Mac or a pending App Store sign-in can leave the test host
            # waiting indefinitely. Give XCTest time to shut it down cleanly.
            reading = action == "test-without-building"
            deadlines = ["-test-timeouts-enabled", "YES", "-default-test-execution-time-allowance", "60",
                         "-maximum-test-execution-time-allowance", "60"] if reading else []
            try:
                result = subprocess.run(common + params + deadlines + [action], capture_output=True, text=True,
                                        errors="replace", timeout=150 if reading else 900, umask=0o022)
            except subprocess.TimeoutExpired:
                if reading:
                    raise ValueError("Apple test did not finish. Unlock the Mac and retry the read-only check. "
                                     "Do not repeat checkout.") from None
                raise
            log = result.stdout + result.stderr
            if action == "build":
                require(result.returncode == 0, "Check the Mac registration and signed development profile in Xcode.")
                app = work / "Build/Products/Release" / DEVELOPMENT_APP
                check_app(app, values)
                check_resources(app)
                print("Verified the signed development app and this Mac’s profile.")
                if args.build_only:
                    print("Ready:", app.relative_to(ROOT))
                    return
            elif action == "build-for-testing":
                require(result.returncode == 0, "Could not build the isolated Mac catalog test.")
                check_app(work / "Build/Products/Debug" / DEVELOPMENT_APP, values, testing=True)
                print("Verified the signed test host and absence of the simulated store.")
            else:
                if args.test_local_input:
                    require("The signed Store test host has no event permission." not in log,
                            "Control permission is unavailable for this signed test process. No events were sent.")
                    require("Horizon sandbox received both tagged events in its own process" in log
                            and "testTaggedLocalInput]' passed" in log,
                            "Click or keystroke delivery in the test process remains unconfirmed.")
                    print("Tagged click and keystroke received inside the sandbox test host only.")
                if monthly:
                    if args.test_hosting:
                        for issue in ("prerequisites missing", "grant mismatch", "denied", "at capacity",
                                      "keychain unavailable", "route unavailable", "response unconfirmed"):
                            reason = "Sandbox hosting " + issue + "."
                            require(reason not in log, reason + " Do not repeat checkout.")
                    for message in ("No monthly record returned by Apple.",
                                    "Only older monthly records returned by Apple.",
                                    "No matching verified monthly test record."):
                        require(message not in log, message + " Check the test account. Do not repeat checkout.")
                    require("No verified monthly sandbox purchase in the selected interval." not in log,
                            "No verified monthly test purchase in that interval. Check the tester and time. Do not repeat checkout.")
                    require("Multiple monthly purchases in the selected interval." not in log,
                            "Several monthly purchases matched. Use a narrower interval.")
                region, trial, renewed = checked_result(log, result.returncode, cutoff,
                                                       require_renewal=args.require_renewal)
                print(f"Both plans passed the {region} catalog check. No purchase or restore was attempted.")
                status = re.findall(r"^Registered host input preflight (permitted|view only)\s*$", log, re.M)
                require(len(status) == 1, "Missing registered Mac input preflight.")
                print("Sandbox input preflight " + status[0] + ". No events sent to other apps.")
                if monthly:
                    renewal, active, expired = monthly_evidence(log)
                    print("Verified the monthly sandbox purchase.")
                    print("Matching renewal verified." if renewal else "No matching monthly renewal verified.")
                    print("Current monthly access verified." if active else
                          "Monthly expiry verified." if expired else "Current monthly access unconfirmed.")
                    if args.test_hosting:
                        hosting_evidence(log)
                        print("Test service verified the monthly plan and approved connections only.")
                if trial:
                    active, once, seconds = trial_status(log, trial)
                    expired = verified_expiry(log, trial)
                    require(not args.require_expiry or expired, "No matching signed expiry. Do not repeat checkout.")
                    print(f"Verified the initial sandbox trial for the {trial} plan.")
                    print("Verified a matching sandbox renewal." if renewed else "No matching renewal verified yet.")
                    print("Current test access verified." if active else
                          "Verified expired subscription." if expired else "Current test access not verified.")
                    print("Repeat trial unavailable." if once else "Recheck introductory eligibility.")
                    if seconds is not None:
                        print(f"Test trial time remaining at observation: {seconds} seconds.")
                print("Test app:", app.relative_to(ROOT))


if __name__ == "__main__":
    try:
        main()
        unregister_build_products()
    except (KeyError, OSError, ValueError, plistlib.InvalidFileException, subprocess.SubprocessError) as error:
        reason = str(error) if type(error) is ValueError else type(error).__name__
        sys.exit("Sandbox check stopped. " + reason)
