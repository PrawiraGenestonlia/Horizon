import copy
import json
from pathlib import Path
import unittest

from datetime import datetime, timedelta, timezone
import os
import plistlib
from tempfile import TemporaryDirectory
from unittest.mock import patch
import xml.etree.ElementTree as ET

import config
import store_sandbox
from store_payload import check_pair
from store_check import (blockers, build_ids, check_archive, check_catalog, check_companion, check_resources,
                         check_hosting_binary, check_privacy, check_shortcut_descriptions, check_upgrade,
                         check_store_hardware, check_store_marker, profile_ready, symbol_sources)


class StoreHardwareTests(unittest.TestCase):
    def test_store_marker_required_from_mac_build_107_onward(self):
        check_store_marker({"CFBundleVersion": "106"}, "MacOSX")
        check_store_marker({"CFBundleVersion": "107"}, "iPhoneOS")
        check_store_marker({"CFBundleVersion": "107.1", "HorizonStoreHost": True}, "MacOSX")
        with self.assertRaisesRegex(ValueError, "display name"):
            check_store_marker({"CFBundleVersion": "107", "HorizonStoreHost": True,
                                "CFBundleDisplayName": "Horizon Store Test"}, "MacOSX")
        for value in (False, "YES", 1, None):
            with self.subTest(value=value), self.assertRaisesRegex(ValueError, "capability marker"):
                check_store_marker({"CFBundleVersion": "107", "HorizonStoreHost": value}, "MacOSX")
        for build in (None, 107, "106.untrusted"):
            with self.assertRaisesRegex(ValueError, "version format"):
                check_store_marker({"CFBundleVersion": build}, "MacOSX")

    def test_development_and_store_names_are_distinct(self):
        candidate = dict(CFBundleVersion="112", HorizonStoreHost=True, CFBundleExecutable="Horizon",
                         CFBundleName="Horizon Development", CFBundleDisplayName="Horizon Development")
        store_sandbox.check_development_name(candidate)
        with self.assertRaisesRegex(ValueError, "display name"):
            check_store_marker(candidate, "MacOSX")
        store = dict(candidate, CFBundleName="Horizon", CFBundleDisplayName="Horizon")
        check_store_marker(store, "MacOSX")
        for invalid in [store, dict(candidate, HorizonStoreHost=False), dict(candidate, CFBundleExecutable="Other"),
                        dict(candidate, CFBundleName="Horizon"), dict(candidate, CFBundleDisplayName="Horizon")]:
            with self.assertRaises(ValueError):
                store_sandbox.check_development_name(invalid)
        for field in ("CFBundleDisplayName", "CFBundleName"):
            with self.assertRaises(ValueError):
                check_store_marker(dict(store, **{field: "Horizon Development"}), "MacOSX")

    def test_old_test_name_is_read_only_for_archived_device_pairs(self):
        archived = dict(CFBundleVersion="112", HorizonStoreHost=True, CFBundleExecutable="Horizon",
                        CFBundleName="Horizon", CFBundleDisplayName="Horizon Store Test")
        store_sandbox.check_development_name(archived, archived_pair=True)
        with self.assertRaises(ValueError):
            store_sandbox.check_development_name(archived)
        with self.assertRaises(ValueError):
            store_sandbox.check_development_name(dict(archived, CFBundleVersion="113"), archived_pair=True)

    def test_only_transient_mac_products_are_unregistered(self):
        with TemporaryDirectory() as tmp:
            catalog = Path(tmp).resolve() / "Catalog"
            products = catalog / "Build/Products"
            installed = Path(tmp) / "Applications/Horizon Development.app"
            installed.mkdir(parents=True)
            debug = products / "Debug/Horizon Development.app"
            debug.mkdir(parents=True)
            release = products / "Release/Horizon Development.app"
            release.parent.mkdir()
            release.symlink_to(installed, target_is_directory=True)
            with patch.object(store_sandbox, "CATALOG", catalog), patch.object(Path, "is_file", return_value=True), \
                    patch.object(store_sandbox.subprocess, "run") as run:
                store_sandbox.unregister_build_products()
                self.assertEqual(run.call_count, 1)
                self.assertEqual(run.call_args.args[0][1:], ["-u", debug])

    def test_store_features_without_privileged_registration_or_local_modules(self):
        base = b"SCContentSharingPicker IOPSCopyExternalPowerAdapterDetails IOPSGetPowerSourceDescription"
        check_store_hardware(base)
        for marker in (b"CGVirtualDisplayMode", b"AppleSMC", b"IOHIDEventSystemClientCreate",
                       b"HorizonPower.plist", b"/usr/bin/pmset"):
            with self.subTest(marker=marker), self.assertRaises(ValueError):
                check_store_hardware(base + marker)
        for item in base.split():
            with self.subTest(missing=item), self.assertRaises(ValueError):
                check_store_hardware(base.replace(item, b""))


class StoreChecks(unittest.TestCase):
    def test_apple_sandbox_rejects_stale_wildcard_or_unrelated_profiles(self):
        now = datetime(2026, 12, 27, tzinfo=timezone.utc)
        grant = {"com.apple.application-identifier": "PREFIX.example.horizon",
                 "com.apple.developer.team-identifier": "TEAM"}
        profile = {"TeamIdentifier": ["TEAM"], "ApplicationIdentifierPrefix": ["PREFIX"],
                   "Entitlements": grant, "ProvisionedDevices": ["registered"],
                   "ExpirationDate": now.replace(tzinfo=None) + timedelta(days=1)}
        store_sandbox.check_profile(profile, "TEAM", "example.horizon", "registered", now)
        for change in ({"ProvisionedDevices": ["different"]}, {"TeamIdentifier": ["OTHER"]},
                       {"ProvisionsAllDevices": True}, {"ExpirationDate": now.replace(tzinfo=None)},
                       {"ApplicationIdentifierPrefix": ["OTHER"]},
                       {"Entitlements": {**grant, "com.apple.application-identifier": "PREFIX.*"}},
                       {"Entitlements": {**grant, "com.apple.developer.team-identifier": "OTHER"}}):
            with self.assertRaises(ValueError):
                store_sandbox.check_profile({**profile, **change}, "TEAM", "example.horizon", "registered", now)

    def setUp(self):
        self.offer = json.loads((Path(__file__).resolve().parents[1] / "Config/MacPlans.storekit").read_text())
        self.info = [dict(CFBundleIdentifier=f"test.release.{name}", HorizonSetupHost="horizon.x-dream.tech",
                          HorizonPushEnvironment="production") for name in ("mac", "phone", "widget")]
        self.signatures = [dict(distribution=True, team="Unit", store_profile=True, entitlements={}) for _ in self.info]
        self.signatures[1]["entitlements"]["aps-environment"] = "production"

    def test_generated_shortcut_metadata_must_be_valid_for_apple_processing(self):
        def action(text):
            return {"title": {"key": "Check Mac Health"},
                    "descriptionMetadata": {"descriptionText": {"key": text}}}

        actions = {"ConnectSavedMac": action("Connect to the saved desktop."),
                   "MonitorSavedMac": action("Check your server’s health.")}
        check_shortcut_descriptions({"actions": actions})
        for name in actions:
            for invalid in ("your Mac.", "MAC", "mac’s battery", "", None):
                with self.assertRaises(ValueError):
                    check_shortcut_descriptions({"actions": {**actions, name: action(invalid)}})
        with self.assertRaises(ValueError):
            check_shortcut_descriptions({"actions": {}})

    def test_shared_schemes_archive_only_the_apps_and_isolate_checkout(self):
        schemes = Path(__file__).resolve().parents[1] / "Horizon.xcodeproj/xcshareddata/xcschemes"
        for name in ("HorizonStore", "Horizon"):
            scheme = ET.parse(schemes / (name + ".xcscheme"))
            self.assertEqual(scheme.find("ArchiveAction").get("buildConfiguration"), "Release")
            archives = scheme.findall(".//BuildActionEntry[@buildForArchiving='YES']/BuildableReference")
            self.assertEqual([ref.get("BlueprintName") for ref in archives], [name])
            if name == "HorizonStore":
                self.assertIsNotNone(scheme.find("TestAction//CommandLineArgument[@argument='--store-test'][@isEnabled='YES']"))
                self.assertIsNotNone(scheme.find("TestAction//BuildableReference[@BlueprintName='StoreHostTests']"))
            else:
                self.assertIsNone(scheme.find(".//StoreKitConfigurationFileReference"))

    def test_apple_sandbox_uses_store_target_without_simulated_checkout(self):
        schemes = Path(__file__).resolve().parents[1] / "Horizon.xcodeproj/xcshareddata/xcschemes"
        scheme = ET.parse(schemes / "HorizonSandbox.xcscheme")
        self.assertIsNone(scheme.find(".//StoreKitConfigurationFileReference"))
        self.assertEqual(scheme.find("LaunchAction").get("buildConfiguration"), "Release")
        self.assertEqual(scheme.find("LaunchAction//BuildableReference").get("BlueprintName"), "HorizonStore")
        self.assertEqual([t.get("Identifier") for t in scheme.findall("TestAction//SelectedTests/Test")],
                         ["AppleCatalogTests"])
        references = scheme.findall("TestAction/Testables//BuildableReference")
        self.assertEqual([t.get("BlueprintName") for t in references], ["StoreCatalogTests"])
        self.assertIsNotNone(scheme.find("TestAction//EnvironmentVariable[@key='HORIZON_EXPECTED_GROUP'][@value='$(HZ_STORE_GROUP_ID)']"))
        self.assertIsNotNone(scheme.find("TestAction//EnvironmentVariable[@key='HORIZON_TRIAL_SINCE'][@value='$(HZ_STORE_TRIAL_SINCE)']"))
        self.assertIsNotNone(scheme.find("TestAction//EnvironmentVariable[@key='HORIZON_MONTHLY_SINCE'][@value='$(HZ_STORE_MONTHLY_SINCE)']"))
        self.assertIsNone(scheme.find("LaunchAction//EnvironmentVariable[@key='HORIZON_MONTHLY_SINCE']"))
        self.assertIsNotNone(scheme.find("TestAction//EnvironmentVariable[@key='HORIZON_TEST_HOSTING'][@value='$(HZ_TEST_HOSTING)']"))
        self.assertIsNone(scheme.find("LaunchAction//EnvironmentVariable[@key='HORIZON_TEST_HOSTING']"))
        catalog_test = (config.ROOT / "StoreTests/AppleCatalogTests.swift").read_text()
        for disallowed in ("import StoreKitTest", "SKTestSession", ".purchase(", ".restore(", "AppStore.sync("):
            self.assertNotIn(disallowed, catalog_test)
        self.assertIsNotNone(scheme.find("TestAction//EnvironmentVariable[@key='HORIZON_APPLE_CATALOG_TEST'][@value='1']"))
        self.assertIsNotNone(scheme.find("TestAction//EnvironmentVariable[@key='HORIZON_LOCAL_INPUT_TEST'][@value='$(HZ_RUN_LOCAL_INPUT)']"))
        self.assertIsNone(scheme.find("LaunchAction//EnvironmentVariable[@key='HORIZON_LOCAL_INPUT_TEST']"))
        self.assertIsNone(scheme.find(".//BuildActionEntry[@buildForArchiving='YES']"))
        local = ET.parse(schemes / "HorizonStore.xcscheme")
        self.assertIsNone(local.find("TestAction//EnvironmentVariable[@key='HORIZON_APPLE_CATALOG_TEST']"))
        self.assertIsNone(local.find(".//EnvironmentVariable[@key='HORIZON_TEST_HOSTING']"))
        self.assertIsNotNone(local.find("LaunchAction/StoreKitConfigurationFileReference"))

    def test_apple_trial_uses_explicit_utc_cutoff(self):
        now = datetime(2026, 12, 27, 18, tzinfo=timezone.utc)
        self.assertEqual(store_sandbox.trial_cutoff(None, now), 0)
        self.assertEqual(store_sandbox.trial_cutoff("2026-12-27T17:59:59Z", now), int(now.timestamp()) - 1)
        for value in ("", "1970-01-01T00:00:00Z", "2026-12-27", "2026-12-27T18:00:01Z",
                      "2026-12-27T17:59:00", "2026-11-31T00:00:00Z"):
            with self.assertRaises(ValueError):
                store_sandbox.trial_cutoff(value, now)

    def test_monthly_purchase_after_trial_requires_separate_evidence(self):
        line = lambda state: f"Horizon monthly sandbox {state} verified\n"
        purchase = line("purchase")
        self.assertEqual(store_sandbox.monthly_evidence(purchase), (False, False, False))
        self.assertEqual(store_sandbox.monthly_evidence(purchase + line("access")), (False, True, False))
        self.assertEqual(store_sandbox.monthly_evidence(purchase + line("renewal") + line("expiry")),
                         (True, False, True))
        for invalid in ("", "Horizon verified sandbox trial horizon.mac.annual\n",
                        purchase.replace("sandbox", "production"), line("renewal"), line("access"),
                        purchase * 2, purchase + line("renewal") * 2, purchase + line("access") + line("expiry")):
            with self.assertRaises(ValueError):
                store_sandbox.monthly_evidence(invalid)

    def test_hosting_needs_unique_active_monthly_test_purchase_and_service_approval(self):
        def confirmed(state):
            return f"Horizon monthly sandbox {state} verified\n"
        purchase, active, approval = map(confirmed, ("purchase", "access", "hosting"))
        store = purchase + active
        store_sandbox.hosting_evidence(store + approval)
        store_sandbox.hosting_evidence(store + confirmed("renewal") + approval)
        for invalid in (store, approval, purchase + approval, active + approval,
                        purchase + confirmed("expiry") + approval, store + approval * 2,
                        store + approval + confirmed("expiry"), store + approval.replace("monthly", "annual"),
                        store + approval.replace("sandbox", "production")):
            with self.subTest(log=invalid), self.assertRaises(ValueError):
                store_sandbox.hosting_evidence(invalid)

    def test_hosting_check_requires_its_own_explicit_monthly_run(self):
        since = "2026-12-27T17:59:59Z"
        for extra in ([], ["--trial-since", since], ["--monthly-since", since, "--test-local-input"]):
            with self.subTest(flags=extra), patch("sys.argv", ["store_sandbox.py", "--test-hosting", *extra]), \
                    patch("sys.stderr"), patch("store_sandbox.settings") as config_reader, \
                    self.assertRaises(SystemExit) as failure:
                store_sandbox.main()
            self.assertEqual(failure.exception.code, 2)
            config_reader.assert_not_called()

    def test_interrupted_catalog_lookup_must_not_suggest_another_charge(self):
        for reason in ("Test timed out", "Exceeded execution time allowance of 60 seconds",
                       "Timed out waiting for the test runner"):
            with self.subTest(reason=reason), self.assertRaisesRegex(ValueError, "Do not repeat checkout"):
                store_sandbox.checked_result(reason, 65, 0)

    def test_apple_catalog_cannot_stand_in_for_a_trial(self):
        success = "Test Case '-[StoreCatalogTests.AppleCatalogTests testPublishedPlanTerms]' passed (1.0 seconds).\n"
        result = "Horizon catalog storefront SGP\n" + success
        self.assertEqual(store_sandbox.checked_result(result, 0, 0), ("SGP", None, False))
        for period in ("monthly", "annual"):
            trial = f"Horizon verified sandbox trial horizon.mac.{period}\n"
            self.assertEqual(store_sandbox.checked_result(result + trial, 0, 1), ("SGP", period, False))
            expiry = f"Horizon verified sandbox expiry horizon.mac.{period}\n"
            self.assertTrue(store_sandbox.verified_expiry(result + trial + expiry, period))
            self.assertFalse(store_sandbox.verified_expiry(result + trial, period))
            for extra in (expiry, "Horizon verified sandbox access horizon.mac.monthly\n",
                          "Horizon trial seconds remaining 12\n"):
                with self.assertRaises(ValueError):
                    store_sandbox.verified_expiry(expiry + extra, period)
            with self.assertRaises(ValueError):
                store_sandbox.verified_expiry(expiry, "monthly" if period == "annual" else "annual")
            renewal = f"Horizon verified sandbox renewal horizon.mac.{period}\n"
            access = f"Horizon verified sandbox access horizon.mac.{period}\n"
            duration = "Horizon trial seconds remaining 42\n"
            inactive = "Horizon repeat trial unavailable\n"
            self.assertEqual(store_sandbox.trial_status(trial, period), (False, False, None))
            self.assertEqual(store_sandbox.trial_status(access + inactive + duration, period), (True, True, 42))
            self.assertEqual(store_sandbox.checked_result(result + trial + renewal, 0, 1, require_renewal=True),
                             ("SGP", period, True))
            other = "annual" if period == "monthly" else "monthly"
            for invalid in (duration, access + access, access.replace(period, other), access + duration * 2):
                with self.assertRaises(ValueError):
                    store_sandbox.trial_status(invalid, period)
            for extra in ("", renewal * 2, renewal.replace(period, other), renewal.replace("sandbox", "xcode")):
                with self.assertRaises(ValueError):
                    store_sandbox.checked_result(result + trial + extra, 0, 1, require_renewal=True)
            with self.assertRaises(ValueError):
                store_sandbox.checked_result(result + renewal, 0, 0)
            for code, log, since in ((0, result, 1), (1, result + trial, 1), (0, result + trial, 0),
                                     (0, result + trial * 2, 1), (0, success + trial, 1),
                                     (0, result + "Horizon catalog storefront USA\n", 0),
                                     (0, result.replace("passed", "skipped"), 0),
                                     (0, result + trial.replace("sandbox", "xcode"), 1)):
                with self.assertRaises(ValueError):
                    store_sandbox.checked_result(log, code, since)
        with self.assertRaisesRegex(ValueError, "HorizonSandbox"):
            store_sandbox.checked_result("Sample subscription group returned.", 1, 0)
        with self.assertRaisesRegex(ValueError, "Do not repeat the purchase"):
            store_sandbox.checked_result("No verified Apple sandbox trial since the requested time.", 1, 1)

    def test_apple_catalog_needs_a_real_group_distinct_from_the_fixture(self):
        sample = self.offer["subscriptionGroups"][0]["id"]
        self.assertEqual(store_sandbox.catalog_groups("9876543", self.offer), ("9876543", sample))
        for group in (None, "", "0", "123\n", "1;2", 123, "001", sample, "X123", "1" * 20):
            with self.assertRaises(ValueError):
                store_sandbox.catalog_groups(group, self.offer)
        for fixture in ({}, {"subscriptionGroups": [{"id": "1"}, {"id": "2"}]}):
            with self.assertRaises(ValueError):
                store_sandbox.catalog_groups("9876543", fixture)

    def test_mac_simulations_and_registered_store_app_have_distinct_identities(self):
        project = (config.ROOT / "Horizon.xcodeproj/project.pbxproj").read_text()
        store = project.split("/* Sandboxed Mac App Store host.", 1)[1].split("/* Local StoreKit tests.", 1)[0]
        debug, release = store.split("name = Debug;", 1)
        self.assertIn('PRODUCT_BUNDLE_IDENTIFIER = "$(HZ_STORE_DEBUG_ID)";', debug)
        self.assertIn('PRODUCT_BUNDLE_IDENTIFIER = "$(HZ_STORE_MAC_ID)";', release)
        defaults = (config.ROOT / "Config/Signing.xcconfig").read_text()
        self.assertIn("HZ_STORE_DEBUG_ID = org.example.Horizon.StoreSimulation", defaults)
        setup = (config.ROOT / "StoreTests/MacPlanTests.swift").read_text().split("func testCheckout", 1)[0]
        self.assertIn('org.example.Horizon.StoreSimulation', setup)
        self.assertNotIn('XCTSkip', setup)

    def test_apple_catalog_rejects_stale_simulator_content_in_the_signed_host(self):
        with TemporaryDirectory() as tmp:
            app = Path(tmp) / "Horizon.app"
            test = app / "Contents/PlugIns/StoreCatalogTests.xctest"
            with self.assertRaises(ValueError):
                store_sandbox.check_test_bundle(app)
            test.mkdir(parents=True)
            store_sandbox.check_test_bundle(app)
            (test.parent / "StoreHostTests.xctest").mkdir()
            with self.assertRaises(ValueError):
                store_sandbox.check_test_bundle(app)
            (test.parent / "StoreHostTests.xctest").rmdir()
            (test / "MacPlans.storekit").touch()
            with self.assertRaises(ValueError):
                store_sandbox.check_test_bundle(app)

    def test_distribution_needs_symbols_for_each_signed_product(self):
        apps = (Path("Mac.app"), Path("Phone.app"))
        archives = (Path("Mac.xcarchive"), Path("Phone.xcarchive"))
        self.assertEqual(symbol_sources(*apps, None, False), apps)
        self.assertEqual(symbol_sources(*apps, archives, True), archives)
        self.assertEqual(symbol_sources(*archives, None, True), archives)
        for inputs, sources in ((apps, None), (apps, apps), (archives, archives),
                                (apps, (archives[0], apps[1]))):
            with self.assertRaises(ValueError):
                symbol_sources(*inputs, sources, True)

    @patch("store_check.read")
    def test_symbols_require_distinct_architectures_and_parseable_ids(self, read):
        arm = b"UUID: 12345678-1234-1234-1234-123456789abc (arm64) Horizon\n"
        intel = arm.replace(b"arm64", b"x86_64").replace(b"9abc", b"9def")
        read.return_value = intel + arm
        self.assertEqual(set(build_ids("Mac")), {"arm64", "x86_64"})
        for report in (b"", arm + arm, intel + b"missing\n", b"UUID: incorrect (arm64) test\n"):
            read.return_value = report
            with self.assertRaises(ValueError):
                build_ids("Mac")

    @patch("store_check.build_ids")
    def test_archive_rejects_stale_metadata_missing_or_unrelated_widget_symbols(self, get_ids):
        with TemporaryDirectory() as folder:
            archive = Path(folder) / "Phone.xcarchive"
            dsym = archive / "dSYMs"
            (dsym / "Horizon.app.dSYM").mkdir(parents=True)
            info = dict(CFBundleIdentifier="unit.example", CFBundleVersion="24", CFBundleShortVersionString="1.0")
            props = dict(info, ApplicationPath="Applications/Horizon.app", Architectures=["arm64"])
            (archive / "Info.plist").write_bytes(plistlib.dumps(dict(ApplicationProperties=props)))
            main = dict(info, CFBundleExecutable="Horizon", CFBundleSupportedPlatforms=["iPhoneOS"])
            widget = dict(main, CFBundleExecutable="HorizonHealth")
            products = [(Path("Horizon.app"), main), (Path("HorizonHealth.appex"), widget)]
            get_ids.return_value = {"arm64": 1}
            with self.assertRaisesRegex(ValueError, "Missing crash symbols"):
                check_archive(archive, products)
            (dsym / "HorizonHealth.appex.dSYM").mkdir()
            for wrong in ({"arm64": 1}, {"x86_64": 2}, {}):
                get_ids.side_effect = [{"arm64": 1}, {"arm64": 1}, {"arm64": 2}, wrong]
                with self.assertRaisesRegex(ValueError, "mismatch"):
                    check_archive(archive, products)
            get_ids.side_effect = [{"arm64": 1}, {"arm64": 1}, {"arm64": 2}, {"arm64": 2}]
            check_archive(archive, products)
            link = dsym / "Horizon.app.dSYM" / "Contents"
            link.symlink_to(Path(folder), target_is_directory=True)
            with self.assertRaisesRegex(ValueError, "inside the archive"):
                check_archive(archive, products)
            link.unlink()
            main["CFBundleVersion"] = "25"
            with self.assertRaisesRegex(ValueError, "metadata"):
                check_archive(archive, products)

    def companion_groups(self):
        for i in (1, 2):
            app = "UNIT." + self.info[i]["CFBundleIdentifier"]
            group = "UNIT.test.release.phone.health"
            self.info[i]["HorizonHealthGroup"] = group
            self.signatures[i]["entitlements"].update({
                "application-identifier": app, "keychain-access-groups": [app, group]})
        return group

    def test_pre_export_push_transition_never_validates_a_development_package(self):
        self.companion_groups()
        phone = self.signatures[1]
        phone.update(distribution=False, profile_push="development", store_profile=False)
        phone["entitlements"].update({"aps-environment": "development", "get-task-allow": True})
        check_companion(self.info, self.signatures, preparing_export=True)
        self.assertTrue(blockers(self.info, self.signatures))
        with self.assertRaises(ValueError):
            check_companion(self.info, self.signatures)
        for update in ({"distribution": True}, {"profile_push": "production"}, {"profile_push": None}):
            changed = copy.deepcopy(self.signatures)
            changed[1].update(update)
            with self.assertRaises(ValueError):
                check_companion(self.info, changed, preparing_export=True)
        phone["entitlements"].pop("get-task-allow")
        with self.assertRaises(ValueError):
            check_companion(self.info, self.signatures, preparing_export=True)

    def test_notify_only_the_phone(self):
        group = self.companion_groups()
        check_companion(self.info, self.signatures)
        for edit in ({"aps-environment": "production"}, {"application-identifier": "UNIT.test.release.phone"},
                     {"keychain-access-groups": [group, "UNIT.test.release.phone"]}):
            modified = copy.deepcopy(self.signatures)
            modified[2]["entitlements"].update(edit)
            with self.assertRaises(ValueError):
                check_companion(self.info, modified)
        self.info[1]["HorizonHealthGroup"] = "another"
        with self.assertRaises(ValueError):
            check_companion(self.info, self.signatures)

    def test_release_resources_exclude_private_artifacts_without_disclosing_names(self):
        with TemporaryDirectory() as temp:
            product = Path(temp) / "App.app"
            product.mkdir()
            (product / "Resources").mkdir()
            (product / "Alias").symlink_to("Resources")
            check_resources(product)
            for name in [".ENV.test", "Local.XCCONFIG", "AuthKey_example.txt", "session.HAR", "test.IPS",
                         "personal.Keychain-db", "stats.sqlite", "secret.p8", "crash.Log", ".dev.vars.test"]:
                item = product / "Resources" / name
                item.touch()
                with self.subTest(name=name), self.assertRaises(ValueError) as err:
                    check_resources(product)
                self.assertNotIn(name, str(err.exception))
                item.unlink()
            (product / "external").symlink_to(temp)
            with self.assertRaisesRegex(ValueError, "external"):
                check_resources(product)

    def test_private_material_is_rejected_in_an_ordinary_resource_across_buffer_edges(self):
        with TemporaryDirectory() as folder:
            resource = Path(folder) / "readme.txt"
            for marker in (b"APNS_PRIVATE_KEY", b"/Users/test-path/", b"-----BEGIN ENCRYPTED PRIVATE KEY-----"):
                resource.write_bytes(b"." * (256 * 1024 - 5) + marker + b"sensitive-test-data")
                with self.assertRaisesRegex(ValueError, "private data") as issue:
                    check_resources(Path(folder))
                self.assertNotIn("sensitive-test-data", str(issue.exception))

    def test_upgrade_preserves_platforms_routing_and_notifications(self):
        for index, info in enumerate(self.info):
            info.update(CFBundleSupportedPlatforms=["iPhoneOS" if index else "MacOSX"],
                        CFBundleVersion="1", CFBundleShortVersionString="1.0")
        self.info[0]["LSMinimumSystemVersion"] = "15.0"
        self.info[1].update(UIDeviceFamily=[1, 2], MinimumOSVersion="18.0")
        self.signatures[0]["entitlements"]["com.apple.security.network.server"] = True
        old = list(zip(self.info, self.signatures))
        new = copy.deepcopy(old)
        for info, _ in new:
            info.update(CFBundleVersion="2", CFBundleShortVersionString="1.0.1")
        check_upgrade(old, new)
        for i, change in [(0, {"LSMinimumSystemVersion":"16.0"}), (1, {"MinimumOSVersion":"19"}),
                          (1, {"UIDeviceFamily":[1]}), (0, {"HorizonSetupHost":"other.invalid"}),
                          (2, {"CFBundleVersion":"3"}), (1, {"HorizonPushEnvironment":""})]:
            attempt = copy.deepcopy(new)
            attempt[i][0].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                check_upgrade(old, attempt)
        for index in (0, 1):
            attempt = copy.deepcopy(new)
            attempt[index][1]["entitlements"].clear()
            with self.assertRaisesRegex(ValueError, "capability"):
                check_upgrade(old, attempt)

    def test_upgrade_preserves_signed_access_and_requires_newer_build(self):
        for index, info in enumerate(self.info):
            info.update(CFBundleSupportedPlatforms=["iPhoneOS" if index else "MacOSX"],
                        CFBundleVersion="9", CFBundleShortVersionString="0.9")
            self.signatures[index]["entitlements"]["keychain-access-groups"] = ["b", "a"]
        old = list(zip(self.info, self.signatures))
        new = copy.deepcopy(old)
        for info, signature in new:
            info.update(CFBundleVersion="10", CFBundleShortVersionString="0.10")
            signature["entitlements"]["keychain-access-groups"].reverse()
        check_upgrade(old, new)
        for team in ("", "Another"):
            before, after = copy.deepcopy((old, new))
            for products in (before, after):
                products[2][1]["team"] = team
            with self.assertRaises(ValueError):
                check_upgrade(before, after)
        for products in (before, after):
            for _, signature in products:
                signature["team"] = ""
        with self.assertRaises(ValueError):
            check_upgrade(before, after)
        for index in range(3):
            for change in ({"CFBundleVersion": "9"}, {"CFBundleShortVersionString": "0.8.9"},
                           {"CFBundleIdentifier": "changed"}, {"HorizonHealthGroup": "changed"}):
                changed = copy.deepcopy(new)
                changed[index][0].update(change)
                with self.assertRaises(ValueError):
                    check_upgrade(old, changed)
            for change in ({"team": "changed"}, {"entitlements": {"keychain-access-groups": ["a"]}}):
                changed = copy.deepcopy(new)
                changed[index][1].update(change)
                with self.assertRaises(ValueError):
                    check_upgrade(old, changed)

    def test_discovery_accepts_only_the_exact_brand_or_a_worker_host(self):
        for name in ["horizon.x-dream.tech", "private.example." + "workers.dev"]:
            with patch.dict(os.environ, {"HORIZON_SETUP_HOST": name}):
                self.assertEqual(config.settings()["HORIZON_SETUP_HOST"], name)
        for name in ["http://horizon.x-dream.tech", "horizon.x-dream.tech.evil", "x-dream.tech",
                     "horizon.x-dream.tech:443", "horizon.x-dream.tech/", "other.x-dream.tech",
                     "bad..workers.dev", "-bad.example." + "workers.dev", "admin@horizon.x-dream.tech"]:
            with self.subTest(name=name), patch.dict(os.environ, {"HORIZON_SETUP_HOST": name}):
                with self.assertRaises(SystemExit):
                    config.settings()
                changed = [dict(item, HorizonSetupHost=name) for item in self.info]
                self.assertIn("Set matching discovery services.", blockers(changed, self.signatures))

    def test_push_settings_require_a_matching_configuration(self):
        with patch.dict(os.environ, {"HORIZON_SETUP_HOST": "", "HORIZON_PUSH_ENVIRONMENT": "development"}):
            with self.assertRaises(SystemExit):
                config.settings()
            os.environ["HORIZON_SETUP_HOST"] = "host.sample." + "workers.dev"
            self.assertEqual(config.settings()["HORIZON_PUSH_ENVIRONMENT"], "development")
            os.environ["HORIZON_PUSH_ENVIRONMENT"] = "sandbox"
            with self.assertRaises(SystemExit):
                config.settings()

    def test_distribution_expiration_adhoc_and_wrong_product(self):
        now = datetime(2030, 3, 1)
        identity = "UNIT.test.release.phone"
        rights = {"application-identifier": identity, "aps-environment": "production"}
        profile = dict(ExpirationDate=now+timedelta(days=1), TeamIdentifier=["Unit"], Entitlements=rights,
                       DeveloperCertificates=[b"other", b"fixture"])
        signature = dict(team="Unit", entitlements=rights, certificate=b"fixture")
        self.assertTrue(profile_ready(profile, self.info[1], signature, now))
        self.assertFalse(profile_ready(profile, self.info[1], {**signature, "certificate": b""}, now))
        for item in (dict(ExpirationDate=now), dict(TeamIdentifier=["Another"]), dict(ProvisionedDevices=["test"]),
                     dict(DeveloperCertificates=[b"other"]), dict(DeveloperCertificates=[]), dict(ProvisionedDevices=[]),
                     dict(ProvisionsAllDevices=True), dict(Entitlements={**rights, "get-task-allow": True}),
                     dict(Entitlements={**rights, "aps-environment": "development"}),
                     dict(Entitlements={**rights, "application-identifier": "UNIT.other"})):
            self.assertFalse(profile_ready({**profile, **item}, self.info[1], signature, now))

    def test_store_profile_must_authorize_the_exact_keychain_groups(self):
        now = datetime(2030, 3, 1)
        identity = "OLDPREFIX.test.release.phone"
        groups = [identity, identity + ".health"]
        rights = {"application-identifier": identity, "keychain-access-groups": groups}
        signature = dict(team="Unit", entitlements=rights, certificate=b"fixture")
        def valid(grants):
            profile = dict(ExpirationDate=now + timedelta(days=1), TeamIdentifier=["Unit"],
                           DeveloperCertificates=[b"fixture"],
                           Entitlements={**rights, "keychain-access-groups": grants})
            return profile_ready(profile, self.info[1], signature, now)
        self.assertTrue(valid(groups))
        self.assertTrue(valid(["OLDPREFIX.*"]))
        for grants in ([identity], ["*"], ["Unit.*"], [], identity):
            self.assertFalse(valid(grants))

    def test_every_store_product_needs_its_own_profile(self):
        self.assertEqual(blockers(self.info, self.signatures), [])
        for index, product in enumerate(("Mac", "iPhone", "Widget")):
            signatures = copy.deepcopy(self.signatures)
            signatures[index].pop("store_profile")
            self.assertEqual(blockers(self.info, signatures),
                             [product + " needs a valid App Store profile matching its signature."])

    def test_membership_is_mac_only_and_provider_credentials_are_server_only(self):
        live = b"Horizon.Store.Hosting.v1 Horizon/store/1/ https://horizon.x-dream.tech/membership"
        marker = live + b" https://horizon.x-dream.tech/membership/sandbox"
        check_hosting_binary(marker, store_mac=True)
        check_hosting_binary(b"companion", store_mac=False)
        for payload, mac in ((marker, False), (b"Horizon/store/1/", True), (live, True), (live+b"/sandbox", True),
                             (marker + b" STORE_IAP_KEY", True), (b"APNS_PRIVATE_KEY", False),
                             (b"-----BEGIN " + b"PRIVATE KEY-----", False)):
            with self.assertRaises(ValueError):
                check_hosting_binary(payload, store_mac=mac)

    def test_static_preflight_rejects_drift_before_signing(self):
        def info(name):
            return dict(CFBundleIdentifier="test."+name, CFBundleShortVersionString="1.0", CFBundleVersion="10",
                        HorizonSetupHost="horizon.x-dream.tech", HorizonPushEnvironment="production")
        apps = [info("mac"), info("phone"), info("phone.healthwidget")]
        apps[2].pop("HorizonPushEnvironment")
        check_pair(*apps)
        for index, change in [(0, dict(HorizonSetupHost="test.invalid")), (1, dict(CFBundleVersion="11")),
                              (0, dict(HorizonPushEnvironment="development")), (2, dict(HorizonPushEnvironment="production")),
                              (2, dict(CFBundleIdentifier="test.different"))]:
            changed = apps.copy()
            changed[index] = {**apps[index], **change}
            with self.assertRaises(ValueError):
                check_pair(*changed)

    def test_mac_purchase_privacy_is_separate_from_the_free_companion(self):
        mac = plistlib.loads((config.ROOT / "Store/PrivacyInfo.xcprivacy").read_bytes())
        check_privacy(mac, store_mac=True)
        with self.assertRaises(ValueError):
            check_privacy(mac)
        for change in ({"NSPrivacyCollectedDataTypeTracking": True},
                       {"NSPrivacyCollectedDataTypeLinked": False},
                       {"NSPrivacyCollectedDataTypePurposes": []},
                       {"NSPrivacyCollectedDataType": "NSPrivacyCollectedDataTypeDeviceID"}):
            broken = copy.deepcopy(mac)
            broken["NSPrivacyCollectedDataTypes"][0].update(change)
            with self.assertRaises(ValueError):
                check_privacy(broken, store_mac=True)
        with self.assertRaises(ValueError):
            check_privacy({**mac, "NSPrivacyCollectedDataTypes": []}, store_mac=True)

    def test_required_reasons_and_no_tracking(self):
        manifest = plistlib.loads((config.ROOT / "Sources/App/PrivacyInfo.xcprivacy").read_bytes())
        check_privacy(manifest)
        for item in (dict(NSPrivacyTracking=True), dict(NSPrivacyTrackingDomains=["test.invalid"]),
                     dict(NSPrivacyAccessedAPITypes=manifest["NSPrivacyAccessedAPITypes"][1:])):
            with self.assertRaises(ValueError):
                check_privacy({**manifest, **item})

    def test_local_offer(self):
        check_catalog(self.offer)
        for field, value in (("productID", "other"), ("displayPrice", "0.99"), ("groupNumber", 2),
                             ("familyShareable", True), ("localizations", []),
                             ("localizations", [{"locale": "en_US", "description": "x" * 56,
                                                 "displayName": "Annual"}]),
                             ("recurringSubscriptionPeriod", "P1W"), ("introductoryOffer", {
                                 "paymentMode": "free", "subscriptionPeriod": "P1W"})):
            with self.subTest(field=field):
                edited = copy.deepcopy(self.offer)
                edited["subscriptionGroups"][0]["subscriptions"][1][field] = value
                with self.assertRaises(ValueError):
                    check_catalog(edited)

    def test_each_target_is_required(self):
        self.assertEqual(blockers(self.info, self.signatures), [])
        for index in range(3):
            with self.subTest(index=index):
                for field, value in (("distribution", False), ("team", ""), ("team", "Different"),
                                     ("entitlements", {"get-task-allow": True})):
                    edited = copy.deepcopy(self.signatures)
                    edited[index][field] = value
                    self.assertTrue(blockers(self.info, edited))
                edited = copy.deepcopy(self.info)
                edited[index]["CFBundleIdentifier"] = "org.example.Unregistered"
                self.assertTrue(blockers(edited, self.signatures))

    def test_mixed_environments_never_pass(self):
        for index in (0, 1):
            for field, value in (("HorizonSetupHost", ""), ("HorizonSetupHost", "other.invalid"),
                                 ("HorizonPushEnvironment", "development")):
                edited = copy.deepcopy(self.info)
                edited[index][field] = value
                self.assertTrue(blockers(edited, self.signatures))
        self.signatures[1]["entitlements"].clear()
        self.assertTrue(blockers(self.info, self.signatures))


if __name__ == "__main__":
    unittest.main()
