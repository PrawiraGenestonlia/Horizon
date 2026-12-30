"""Offline release checks. Run with python3 Tools/test_release.py."""
import base64
from pathlib import Path
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zipfile

import stage_update
import updater


class ReleaseChecks(unittest.TestCase):
    def setUp(self):
        self.key = base64.b64encode(bytes(range(32))).decode()
        self.url = "https://example.invalid/releases/appcast.xml"

    def config(self, url, key):
        return updater.configuration(dict(HORIZON_UPDATE_FEED=url, HORIZON_UPDATE_PUBLIC_KEY=key))

    def test_release_policy(self):
        p = self.config(self.url, self.key)
        for field in ("SURequireSignedFeed", "SUVerifyUpdateBeforeExtraction", "SURequireFeedBundleIdentifier",
                      "SUEnableAutomaticChecks", "SUAutomaticallyUpdate"):
            self.assertIs(p[field], True)
        for field in ("SUAllowsKeyRotationBeforeExtraction", "SUAllowsPackageUpdates", "SUSendProfileInfo"):
            self.assertIs(p[field], False)
        self.assertEqual(p["SUSignedFeedFailureExpirationInterval"], 0)

    def test_update_channels_cannot_replace_each_other(self):
        values = {"HORIZON_UPDATE_FEED": self.url, "HORIZON_UPDATE_PUBLIC_KEY": self.key}
        with self.assertRaises(SystemExit):
            updater.configuration(values, server=True)
        values["HORIZON_SERVER_UPDATE_FEED"] = "https://example.invalid/server/appcast.xml"
        standard = updater.configuration(values)
        server = updater.configuration(values, server=True)
        self.assertEqual(stage_update.distribution_channel(standard, values), "standard")
        self.assertEqual(stage_update.distribution_channel(server, values), "server")
        for bad in [dict(server, HorizonUpdateChannel="standard"), dict(server, HorizonUpdateChannel=None),
                    dict(standard, SUFeedURL=server["SUFeedURL"]), dict(server, SURequireSignedFeed=False)]:
            with self.assertRaises(SystemExit):
                stage_update.distribution_channel(bad, values)

    def test_channels_must_not_share_an_archive_directory(self):
        for url in [self.url, self.url.replace("appcast", "other"), self.url.replace("releases", "RELEASES")]:
            values = dict(HORIZON_UPDATE_FEED=self.url, HORIZON_SERVER_UPDATE_FEED=url,
                          HORIZON_UPDATE_PUBLIC_KEY=self.key)
            for server in (False, True):
                with self.assertRaises(SystemExit):
                    updater.configuration(values, server=server)

    def test_reject_unsafe_configuration(self):
        for url in ("", "http://example.invalid/feed.xml", "file:///tmp/feed.xml",
                    "https://user:pass@example.invalid/feed.xml", "https://host..invalid/feed.xml",
                    "https://example.invalid//feed.xml", self.url+"?data=1", self.url+"#secret",
                    self.url+"\n", "https://example.invalid/../feed.xml"):
            with self.subTest(url=url), self.assertRaises(SystemExit):
                self.config(url, self.key)
        for key in ("", "test", "A"*43+"=", self.key+"=", self.key*2):
            with self.assertRaises(SystemExit):
                self.config(self.url, key)

    @unittest.skipUnless((updater.STAGE / "bin/sign_update").is_file(), "Prepare the verified updater first.")
    def test_signatures(self):
        # The ephemeral signing key passes through stdin only. No Keychain, files or real release.
        private = subprocess.check_output(["swift", "-e", "import CryptoKit; "
                                           "print(Curve25519.Signing.PrivateKey().rawRepresentation.base64EncodedString())"])

        def sign(*args):
            return subprocess.run([updater.STAGE / "bin/sign_update", "--ed-key-file", "-", *args],
                                  input=private, capture_output=True, check=True).stdout.decode()

        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            info = dict(CFBundleVersion="42", CFBundleShortVersionString="0.1", LSMinimumSystemVersion="26.0",
                        SUFeedURL=self.url, CFBundleIdentifier="org.example.pilot")
            archive = folder / "Horizon-42.zip"
            with zipfile.ZipFile(archive, "w") as kit:
                kit.writestr("example.txt", "Only a test")
            feed = stage_update.create_feed(folder, info, archive, sign)
            tree = ET.parse(feed)
            ns = "{"+stage_update.NS+"}"
            self.assertEqual(tree.findtext("channel/"+ns+"bundleIdentifier"), info["CFBundleIdentifier"])
            package = tree.find("channel/item/enclosure")
            self.assertEqual(package.get("url"), "https://example.invalid/releases/Horizon-42.zip")
            self.assertEqual(int(package.get("length")), archive.stat().st_size)
            self.assertEqual(tree.findtext("channel/item/"+ns+"version"), "42")
            archive.write_bytes(b"changed")
            with self.assertRaises(subprocess.CalledProcessError):
                sign("--verify", archive, package.get(ns+"edSignature"))
            feed.write_bytes(feed.read_bytes().replace(b"org.example.pilot", b"org.example.other"))
            with self.assertRaises(subprocess.CalledProcessError):
                sign("--verify", feed)


if __name__ == "__main__":
    unittest.main()
