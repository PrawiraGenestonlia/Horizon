import hashlib
from base64 import b64encode, b64decode
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import store_billing as billing


class StoreBillingTests(unittest.TestCase):
    def setUp(self):
        area = tempfile.TemporaryDirectory()
        self.addCleanup(area.cleanup)
        self.key = Path(area.name) / "SubscriptionKey_ABC1234567.p8"
        self.root = self.key.with_suffix(".cer")
        self.root.write_bytes(b"synthetic root")
        self.config = dict(HORIZON_STORE_MAC_ID="tech.test.app.mac", HORIZON_MAC_ID="tech.test.personal",
                           HORIZON_IOS_ID="tech.test.phone", HORIZON_SETUP_HOST=billing.store_readiness.HOST)
        self.values = dict(HORIZON_STORE_GROUP_ID="212345678", HORIZON_STORE_APP_ID="1234567890",
                           HORIZON_STORE_ISSUER="00000000-0000-0000-0000-000000000001")

    def prepare(self):
        return billing.prepare(self.key, self.root, self.config, self.values)

    def fresh_local_key(self):
        # LibreSSL's genpkey embeds explicit parameters. Apple uses a named curve.
        generated = subprocess.run(["/usr/bin/openssl", "ecparam", "-name", "prime256v1", "-genkey", "-noout"],
                                   capture_output=True, check=True)
        encoded = subprocess.run(["/usr/bin/openssl", "pkcs8", "-topk8", "-nocrypt"],
                                 input=generated.stdout, capture_output=True, check=True)
        with self.key.open("xb") as file:
            self.key.chmod(0o600)
            file.write(encoded.stdout)
        return encoded.stdout

    def test_real_local_key_parser_and_exact_destination_fields(self):
        raw = self.fresh_local_key()
        with patch.object(billing, "APPLE_ROOT_G3", hashlib.sha256(self.root.read_bytes()).hexdigest()):
            settings = self.prepare()
            self.assertEqual(set(settings), {"STORE_APP_ID", "STORE_GROUP", "STORE_ISSUER", "STORE_BUNDLE",
                                             "STORE_ROOT_G3", "STORE_KEY_ID", "STORE_IAP_KEY"})
            self.assertEqual(settings["STORE_BUNDLE"], self.config["HORIZON_STORE_MAC_ID"])
            self.assertTrue(settings["STORE_IAP_KEY"].encode() == raw)
            self.key.chmod(0o644)
            with self.assertRaises(ValueError):
                self.prepare()

    def test_only_one_credential_can_reach_the_private_pipe(self):
        raw = self.fresh_local_key()
        lines = raw.splitlines()
        data = b64decode(b"".join(lines[1:-1]))
        mixed = b"\n".join((lines[0], b64encode(data + data), lines[-1]))
        self.key.write_bytes(raw.replace(b"\n", b"\r\n"))
        self.assertTrue(billing.push_setup.read_apple_key(self.key).encode() == self.key.read_bytes())
        for index, value in enumerate((raw + raw, raw + b"unrelated secret", mixed, raw[:-10],
                                       raw.replace(lines[1], b"invalid==base64"), b"other\n" + raw)):
            with self.subTest(case=index):
                self.key.write_bytes(value)
                with self.assertRaisesRegex(ValueError, "one unmodified"):
                    billing.push_setup.read_apple_key(self.key)

    def test_wrong_root_and_push_key_never_read_a_private_key(self):
        with patch.object(billing.push_setup, "read_apple_key") as read:
            with self.assertRaisesRegex(ValueError, "root does not match"):
                self.prepare()
            self.key = self.key.with_name("AuthKey_ABC1234567.p8")
            with self.assertRaisesRegex(ValueError, "In-App Purchase"):
                self.prepare()
            read.assert_not_called()

    def test_wrong_target_and_simulated_group_denied(self):
        sample = json.loads((billing.ROOT / "Config/MacPlans.storekit").read_text())["subscriptionGroups"][0]["id"]
        for change in (dict(HORIZON_STORE_MAC_ID=self.config["HORIZON_IOS_ID"]),
                       dict(HORIZON_SETUP_HOST="other.invalid"), dict(HORIZON_STORE_MAC_ID="org.example.Host")):
            with self.assertRaisesRegex(ValueError, "bundle"):
                billing.prepare(self.key, self.root, self.config | change, self.values)
        for change in (dict(HORIZON_STORE_ISSUER="x"), dict(HORIZON_STORE_APP_ID="9007199254740992"),
                       dict(HORIZON_STORE_GROUP_ID=sample)):
            with self.assertRaisesRegex(ValueError, "issuer|group"):
                billing.prepare(self.key, self.root, self.config, self.values | change)

    @staticmethod
    def report(ready=False):
        checks = {p: {"pass": True} for p in billing.store_readiness.PAGES}
        checks["/membership"] = {"http": 404, "noStore": True, "noMarker": True, "pass": False}
        checks["/membership/sandbox"] = {"http": 204 if ready else 503, "noStore": True,
                                        "noMarker": not ready, "pass": ready}
        return {"host": billing.store_readiness.HOST, "checks": checks}

    def test_no_changes_if_production_open_or_sandbox_unexpected(self):
        for path, change in [("/membership", {"http": 204}), ("/privacy", {"pass": False}),
                             ("/membership/sandbox", {"http": 404}), ("/membership/sandbox", {"noStore": False}),
                             ("/membership/sandbox", {"noMarker": False})]:
            result = self.report()
            result["checks"][path].update(change)
            with patch.object(billing.store_readiness, "check", return_value=result), \
                    patch.object(billing.push_setup, "install") as write:
                with self.assertRaises(ValueError):
                    billing.activate("cli", "account", {})
                write.assert_not_called()

    def test_protects_existing_service_and_checks_after_one_write(self):
        for ready in [True, False]:
            with patch.object(billing.store_readiness, "check", side_effect=[self.report()] + [self.report(ready)] * 5), \
                    patch.object(billing.time, "sleep") as pause, \
                    patch.object(billing.push_setup, "install") as write:
                if ready:
                    billing.activate("cli", "account", {})
                    pause.assert_not_called()
                else:
                    with self.assertRaisesRegex(ValueError, "Unconfirmed"):
                        billing.activate("cli", "account", {})
                    self.assertEqual(pause.call_count, 4)
                write.assert_called_once_with("cli", "account", {}, required_secrets=billing.PUSH)

    def test_propagation_reads_again_without_replacing_secrets(self):
        probes = [self.report(), self.report(), self.report(), self.report(True)]
        with patch.object(billing.store_readiness, "check", side_effect=probes), \
                patch.object(billing.time, "sleep") as pause, \
                patch.object(billing.push_setup, "install") as write:
            billing.activate("cli", "account", {})
            self.assertEqual(pause.call_count, 2)
            write.assert_called_once()

    def test_no_wait_if_an_unexpected_environment_becomes_available(self):
        for path, change in [("/membership", {"http": 204}), ("/privacy", {"pass": False}),
                             ("/membership/sandbox", {"http": 200}), ("/membership/sandbox", {"noMarker": False})]:
            unsafe = self.report()
            unsafe["checks"][path].update(change)
            with patch.object(billing.store_readiness, "check", side_effect=[self.report(), unsafe]), \
                    patch.object(billing.time, "sleep") as pause, \
                    patch.object(billing.push_setup, "install") as write:
                with self.assertRaises(ValueError):
                    billing.activate("cli", "account", {})
                pause.assert_not_called()
                write.assert_called_once()

    def test_wrong_worker_cannot_receive_secrets(self):
        wrangler = self.root.with_suffix(".cli")
        wrangler.touch()
        with patch.object(billing.push_setup.subprocess, "run",
                          return_value=subprocess.CompletedProcess([], 0, stdout=b"[]")) as run:
            with self.assertRaisesRegex(ValueError, "missing required secrets"):
                billing.push_setup.install(wrangler, "1"*32, {"STORE_GROUP": "123"}, required_secrets=billing.PUSH)
            self.assertEqual(run.call_count, 1)
