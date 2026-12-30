from copy import deepcopy
from datetime import datetime, timedelta, timezone
from pathlib import Path
import plistlib
import tempfile
import unittest

from companion import check_development_pair, inspect_pair, verify_devices


class CompanionTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.app = Path(tmp.name) / "Horizon.app"
        self.widget = self.app / "PlugIns" / "HorizonHealth.appex"
        self.widget.mkdir(parents=True)
        self.bundle = "org.example.test"
        for path, suffix, name in [(self.app, "", "Horizon"), (self.widget, ".healthwidget", "HorizonHealth")]:
            info = dict(CFBundleIdentifier=self.bundle + suffix, CFBundleSupportedPlatforms=["iPhoneOS"],
                        CFBundleVersion="104", CFBundleShortVersionString="0.48.6", CFBundleExecutable=name)
            if suffix:
                info["NSExtension"] = dict(NSExtensionPointIdentifier="com.apple.widgetkit-extension")
            (path/"Info.plist").write_bytes(plistlib.dumps(info))
            (path/name).write_bytes(b"fixture")
            (path/name).chmod(0o700)

    def inspect(self):
        return inspect_pair(self.app, self.bundle, "iPhoneOS")

    def test_missing_or_linked_binary(self):
        self.assertEqual(self.inspect(), "104")
        binary = self.app / "Horizon"
        binary.unlink()
        with self.assertRaises(ValueError):
            self.inspect()
        binary.symlink_to(self.widget/"HorizonHealth")
        with self.assertRaises(ValueError):
            self.inspect()

    def test_physical_phone_never_accepts_test_bundles(self):
        (self.widget.parent / "MacPlanTests.xctest").mkdir()
        with self.assertRaises(ValueError):
            self.inspect()

    def test_old_or_foreign_widget(self):
        info = self.widget / "Info.plist"
        original = plistlib.loads(info.read_bytes())
        for change in [dict(CFBundleVersion="103"), dict(CFBundleShortVersionString="0.41"),
                       dict(CFBundleIdentifier="example.other"), dict(NSExtension={}),
                       dict(CFBundleSupportedPlatforms=["iPhoneSimulator"])]:
            info.write_bytes(plistlib.dumps({**original, **change}))
            with self.assertRaises(ValueError):
                self.inspect()

    def test_both_profiles_cover_device_and_team(self):
        a = dict(ProvisionedDevices=["phone"], TeamIdentifier=["A"])
        verify_devices([a, a], "phone", "A")
        for bad in [dict(a, ProvisionedDevices=["other"]), dict(a, TeamIdentifier=["B"]), {}]:
            with self.assertRaises(ValueError):
                verify_devices([a, bad], "phone", None)
        with self.assertRaises(ValueError):
            verify_devices([a, a], "phone", "B")


class PreparedPairTests(unittest.TestCase):
    def setUp(self):
        self.now = datetime(2026, 12, 29, tzinfo=timezone.utc)
        self.config = dict(HORIZON_TEAM="TEAM", HORIZON_STORE_MAC_ID="app.mac",
                           HORIZON_IOS_ID="app.phone", HORIZON_SETUP_HOST="home.example")
        self.project = "CURRENT_PROJECT_VERSION = 108;\nMARKETING_VERSION = 1.0;"
        self.host = dict(CFBundleIdentifier="app.mac", CFBundleShortVersionString="1.0",
                         CFBundleVersion="108", HorizonSetupHost="home.example")
        self.pair, self.profiles = [], []
        group = "PREFIX.app.phone.health"
        for name in ("app.phone", "app.phone.healthwidget"):
            identity = "PREFIX." + name
            info = dict(self.host, CFBundleIdentifier=name, HorizonHealthGroup=group)
            rights = {"application-identifier": identity, "keychain-access-groups": [identity, group],
                      "com.apple.developer.team-identifier": "TEAM", "get-task-allow": True}
            self.pair.append((info, dict(entitlements=rights, team="TEAM", certificate=b"a", distribution=False)))
            self.profiles.append(dict(Platform=["iOS"], ProvisionedDevices=["registered"],
                                      TeamIdentifier=["TEAM"], DeveloperCertificates=[b"a"],
                                      ExpirationDate=self.now + timedelta(days=1), Entitlements=deepcopy(rights)))

    def verify(self):
        check_development_pair(self.host, self.pair, self.profiles, self.config, self.project, self.now)

    def test_host_pair_must_be_current(self):
        self.verify()
        with self.assertRaisesRegex(ValueError, "project version"):
            self.project = self.project.replace("108", "109")
            self.verify()

    def test_only_test_service(self):
        self.host["HorizonSetupHost"] = "wrong.example"
        with self.assertRaisesRegex(ValueError, "service"):
            self.verify()

    def test_widget_still_shares_the_same_keychain_group(self):
        self.pair[1][1]["entitlements"]["keychain-access-groups"] = ["PREFIX.app.phone.healthwidget"]
        with self.assertRaisesRegex(ValueError, "widget"):
            self.verify()

    def test_wrong_signer_or_device_and_expiry(self):
        for change in (dict(Platform=["OSX"]), dict(ExpirationDate=self.now), dict(DeveloperCertificates=[b"b"]),
                       dict(TeamIdentifier=["other"]), dict(ProvisionsAllDevices=True),
                       dict(ProvisionedDevices=["other"])):
            for index in (0, 1):
                with self.subTest(change=change, target=index):
                    before = self.profiles[index]
                    self.profiles[index] = before | change
                    with self.assertRaises(ValueError):
                        self.verify()
                    self.profiles[index] = before

    def test_never_install_an_archive_awaiting_export(self):
        self.profiles[0]["Entitlements"]["aps-environment"] = "development"
        self.pair[0][1]["entitlements"]["aps-environment"] = "development"
        for target in (self.host, self.pair[0][0]):
            target["HorizonPushEnvironment"] = "production"
        with self.assertRaisesRegex(ValueError, "notification environment"):
            self.verify()
        for target in (self.host, self.pair[0][0]):
            target["HorizonPushEnvironment"] = "development"
        self.verify()
        self.profiles[0]["Entitlements"]["aps-environment"] = "production"
        with self.assertRaisesRegex(ValueError, "development notifications"):
            self.verify()
