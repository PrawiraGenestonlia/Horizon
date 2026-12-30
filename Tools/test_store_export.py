import io
import hashlib
from contextlib import redirect_stdout
from pathlib import Path
import plistlib
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import store_export


class StoreExportTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.archives = [self.root / name for name in ("Mac.xcarchive", "Phone.xcarchive")]
        for path in self.archives:
            path.mkdir()
            (path / "Info.plist").write_bytes(plistlib.dumps({"ApplicationProperties": {"Team": "TEAM1"}}))

    def test_local_only_and_same_team(self):
        archive = self.archives[0]
        for team in (None, "", "TEAM2"):
            with self.assertRaises(ValueError):
                store_export.export_options(archive, team)
        options = store_export.export_options(archive, "TEAM1")
        with patch("store_export.subprocess.run", return_value=subprocess.CompletedProcess([], 0)) as run:
            store_export.export(archive, options, self.root, "Mac")
        command = run.call_args.args[0]
        self.assertEqual(run.call_args.kwargs["umask"], 0o022)
        self.assertEqual(command[:2], ["xcodebuild", "-exportArchive"])
        self.assertNotIn("-allowProvisioningUpdates", command)
        self.assertNotIn("-allowProvisioningDeviceRegistration", command)
        sent = plistlib.loads((self.root / "Mac.plist").read_bytes())
        self.assertEqual(sent["teamID"], "TEAM1")
        self.assertEqual(sent["method"], "app-store-connect")
        self.assertEqual(sent["destination"], "export")
        self.assertFalse(sent["uploadSymbols"])
        self.assertFalse(sent["manageAppVersionAndBuildNumber"])

    def test_no_personal_data_in_export_errors(self):
        log = ('error: exportArchive No signing certificate "Mac Installer Distribution" found\n'
               "error: exportArchive No profiles for 'private.test.phone' were found\n"
               "error: exportArchive No profiles for 'private.test.widget' were found\n"
               "user@private.test /private/secret.log")
        reason = store_export.explain_failure(log)
        self.assertIn("Mac Installer Distribution", reason)
        self.assertIn("2 targets", reason)
        self.assertNotIn("private", reason)
        self.assertNotIn("private", store_export.explain_failure("private error: user@private.test"))

    def test_apple_root_only_rejection_identifies_the_packaging_step(self):
        message = store_export.explain_failure(
            "error: exportArchive The installer package includes files that are only readable by the root user. (ID: xyz)")
        self.assertIn("022", message)
        self.assertNotIn("xyz", message)

    def test_expired_session_precedes_certificate_error_and_stays_redacted(self):
        logs = self.root / "HorizonStore.xcdistributionlogs"
        logs.mkdir()
        critical = logs / "IDEDistribution.critical.log"
        critical.write_text("Account hidden@private.test: Your session has expired. Please log in.")
        output = f'Created logs at "{logs}"\nerror: exportArchive No signing certificate found'
        with patch("store_export.tempfile.gettempdir", return_value=str(self.root)):
            reason = store_export.export_failure(output)
            self.assertIn("session in Xcode expired", reason)
            self.assertNotIn("private.test", reason)
            self.assertNotIn("Missing", reason)
            self.assertIn("Missing", store_export.export_failure("error: No signing certificate"))
        with patch("store_export.tempfile.gettempdir", return_value=str(self.root / "elsewhere")):
            self.assertIn("Missing", store_export.export_failure(output))

    def test_automatic_signing_can_never_upload_or_register_a_device(self):
        archive = self.archives[0]
        options = store_export.export_options(archive, "TEAM1")
        with patch("store_export.subprocess.run", return_value=subprocess.CompletedProcess([], 0)) as run:
            for edit in ({"destination": "upload"}, {"uploadSymbols": True}):
                with self.assertRaises(ValueError):
                    store_export.export(archive, {**options, **edit}, self.root, "Mac", allow_provisioning=True)
            run.assert_not_called()
            store_export.export(archive, options, self.root, "Mac", allow_provisioning=True)
        self.assertIn("-allowProvisioningUpdates", run.call_args.args[0])
        self.assertNotIn("-allowProvisioningDeviceRegistration", run.call_args.args[0])

    def test_apple_membership_and_profile_authorization_are_distinct_from_missing_files(self):
        log = ('error: exportArchive Team "Private" does not have permission to create '
               '"App Store" provisioning profiles.\n'
               "error: exportArchive No profiles for 'private.mobile' were found")
        reason = store_export.explain_failure(log)
        self.assertIn("denied profile creation", reason)
        self.assertNotIn("Private", reason)
        self.assertNotIn("lacks eligible", reason)
        reason = store_export.explain_failure(
            "The selected team does not have a program membership that is eligible for this feature.\n" + log)
        self.assertIn("lacks eligible", reason)
        self.assertNotIn("private", reason.lower())
        self.assertNotIn("Missing", reason)

    def test_locked_keychain_does_not_mean_missing_apple_membership(self):
        log = ("Failed to load credentials for example: Code=-25308\n"
               "error: exportArchive No Accounts\nerror: exportArchive No profiles for 'private.app'")
        reason = store_export.explain_failure(log)
        self.assertIn("Unlock the Mac", reason)
        self.assertNotIn("Missing", reason)
        self.assertNotIn("private", reason)

    def test_installer_must_be_trusted_and_match_this_team(self):
        report = ("Status: signed by a certificate trusted by macOS\n"
                  "Certificate Chain:\n    1. 3rd Party Mac Developer Installer: Example (TEAM1)\n")
        store_export.check_installer(report, "TEAM1")
        for invalid in (report.replace("TEAM1", "TEAM2"), report.replace("trusted", "untrusted"),
                        report.replace("3rd Party Mac Developer Installer", "Developer ID Installer"),
                        report.replace("1.", "2."), ""):
            with self.assertRaises(ValueError):
                store_export.check_installer(invalid, "TEAM1")

    def test_previous_release_is_paired_and_unchanged_before_unpacking(self):
        folder = self.root / "Verified"
        folder.mkdir()
        mac, phone = folder / "Horizon.pkg", folder / "Horizon.ipa"
        mac.write_bytes(b"verified-mac")
        phone.write_bytes(b"verified-companion")
        sums = folder / "SHA256SUMS"
        sums.write_text(store_export.package_sums([mac, phone]))
        with patch.object(store_export, "unpack", return_value=("mac", "phone")) as unpack:
            self.assertEqual(store_export.previous_apps(folder, self.root, "TEAM1"), ("mac", "phone"))
            unpack.assert_called_once_with(mac, phone, self.root / "Previous", "TEAM1")
            phone.write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "checksums"):
                store_export.previous_apps(folder, self.root, "TEAM1")
            phone.unlink()
            phone.symlink_to(mac)
            with self.assertRaisesRegex(ValueError, "symbolic"):
                store_export.previous_apps(folder, self.root, "TEAM1")
            self.assertEqual(unpack.call_count, 1)

    def test_one_failed_export_never_leaves_a_partial_pair(self):
        def fake_export(path, options, work, name):
            if name == "Mac":
                return None
            product = work / name
            product.mkdir()
            (product / "Horizon.ipa").write_bytes(b"test")
            return product

        with (patch.object(store_export, "ROOT", self.root),
              patch.object(store_export, "settings", return_value={"HORIZON_TEAM": "TEAM1"}),
              patch("sys.argv", ["store_export.py", *map(str, self.archives)]),
              patch.object(store_export, "export", side_effect=fake_export) as export,
              patch("store_export.subprocess.run") as run):
            self.assertEqual(store_export.main(), 1)
            self.assertEqual(export.call_count, 2)
            self.assertEqual(run.call_count, 1)
        self.assertEqual(list((self.root / "Releases").iterdir()), [])

    def test_installer_must_work_for_a_non_owner(self):
        app = self.root / "Horizon.app"
        contents = app / "Contents"
        signature = contents / "_CodeSignature"
        binary = contents / "Horizon"
        profile = contents / "embedded.provisionprofile"
        resources = signature / "CodeResources"
        for path in (app, contents, signature):
            path.mkdir()
            path.chmod(0o755)
        for path in (profile, resources, binary):
            path.touch()
            path.chmod(0o755 if path == binary else 0o644)
        store_export.check_installed_permissions(app)
        for path, restricted in ((profile, 0o600), (resources, 0o640), (signature, 0o744), (binary, 0o754)):
            original = path.stat().st_mode
            path.chmod(restricted)
            with self.assertRaisesRegex(ValueError, "standard user"):
                store_export.check_installed_permissions(app)
            path.chmod(original)

    def test_apple_issued_store_installer_requires_wwdr_chain_and_team(self):
        report = ("Status: signed by a developer certificate issued by Apple (Development)\n"
                  "Certificate Chain:\n    1. 3rd Party Mac Developer Installer: Example (TEAM1)\n"
                  "    2. Apple Worldwide Developer Relations Certification Authority\n"
                  "    3. Apple Root CA\n")
        store_export.check_installer(report, "TEAM1")
        for invalid in (report.replace("TEAM1", "TEAM2"), report.replace("Development", "Expired"),
                        report.replace("3rd Party Mac Developer Installer", "Apple Development"),
                        report.replace("Apple Root CA", "Untrusted Root"),
                        report.replace("Apple Worldwide", "Other")):
            with self.assertRaises(ValueError):
                store_export.check_installer(invalid, "TEAM1")

    def test_rejected_signed_apps_leave_no_releasable_files(self):
        def fake_export(path, options, work, name):
            destination = work / name
            destination.mkdir()
            (destination / ("Horizon.pkg" if name == "Mac" else "Horizon.ipa")).touch()
            return destination

        with (patch.object(store_export, "ROOT", self.root),
              patch.object(store_export, "settings", return_value={"HORIZON_TEAM": "TEAM1"}),
              patch("sys.argv", ["store_export.py", *map(str, self.archives)]),
              patch.object(store_export, "export", side_effect=fake_export),
              patch.object(store_export, "unpack", return_value=["Mac.app", "Phone.app"]),
              patch("store_export.subprocess.run", side_effect=[None, subprocess.CalledProcessError(1, "check")])):
            with self.assertRaises(subprocess.CalledProcessError):
                store_export.main()
        self.assertEqual(list((self.root / "Releases").iterdir()), [])

    def test_export_rejects_links_in_symbols(self):
        archive = self.archives[0]
        symbols = archive / "dSYMs" / "Horizon.app.dSYM"
        symbols.mkdir(parents=True)
        (symbols / "link").symlink_to(self.root)
        dest = self.root / "out"
        dest.mkdir()
        pkg, ipa = self.root / "test.pkg", self.root / "test.ipa"
        pkg.touch()
        ipa.touch()
        with self.assertRaisesRegex(ValueError, "without links"):
            store_export.retain_release(dest, self.archives, pkg, ipa)

    def test_only_the_validated_pair_checksums_and_matching_symbols_are_retained(self):
        for archive in self.archives:
            (archive / "dSYMs" / "Horizon.app.dSYM").mkdir(parents=True)
            (archive / "dSYMs" / "Other.app.dSYM").mkdir()
        (self.archives[1] / "dSYMs" / "HorizonHealth.appex.dSYM").mkdir()
        def simulate(command, **kwargs):
            if command[0] == "xcodebuild":
                folder = Path(command[command.index("-exportPath") + 1])
                folder.mkdir()
                suffix = ".pkg" if folder.name == "Mac" else ".ipa"
                (folder / ("Horizon" + suffix)).write_bytes(b"fixture")
                (folder / "private.log").touch()
            return subprocess.CompletedProcess(command, 0)

        with (patch.object(store_export, "ROOT", self.root),
              patch.object(store_export, "settings", return_value={"HORIZON_TEAM": "TEAM1"}),
              patch("sys.argv", ["store_export.py", *map(str, self.archives)]),
              patch("store_export.subprocess.run", side_effect=simulate) as run,
              patch.object(store_export, "unpack", return_value=["Mac.app", "Phone.app"]),
              redirect_stdout(io.StringIO())):
            self.assertEqual(store_export.main(), 0)
            final = run.call_args.args[0]
            self.assertEqual(final[2:], ["Mac.app", "Phone.app", "--symbols-from", *self.archives, "--distribution"])
            self.assertTrue(run.call_args.kwargs["check"])
        folder, = (self.root / "Releases").iterdir()
        self.assertEqual({item.name for item in folder.iterdir()},
                         {"Horizon.pkg", "Horizon.ipa", "SHA256SUMS", "Symbols"})
        self.assertEqual(set((folder / "SHA256SUMS").read_text().splitlines()),
                         {hashlib.sha256(b"fixture").hexdigest() + "  Horizon." + ext for ext in ["pkg", "ipa"]})
        self.assertEqual({str(p.relative_to(folder / "Symbols")) for p in folder.rglob("*.dSYM")}, {
            "Mac/Horizon.app.dSYM", "Companion/Horizon.app.dSYM", "Companion/HorizonHealth.appex.dSYM"})
