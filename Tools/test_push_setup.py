import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import push_setup


class PushSetupTests(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.cli = Path(temporary.name) / "wrangler"
        self.cli.touch()
        self.account = "1" * 32
        self.values = {"APNS_TOPIC": "org.example.Horizon", "APNS_PRIVATE_KEY": "synthetic data"}

    @staticmethod
    def listing(*names):
        rows = [{"name": n, "type": "secret_text"} for n in names]
        return subprocess.CompletedProcess([], 0, stdout=json.dumps(rows).encode())

    def test_private_pipe_preserves_unrelated_settings(self):
        sequence = [self.listing("OTHER"), None, self.listing("OTHER", *self.values)]
        with patch("push_setup.subprocess.run", side_effect=sequence) as run:
            push_setup.install(self.cli, self.account, self.values)
        self.assertEqual(len(run.call_args_list), 3)
        update = run.call_args_list[1]
        self.assertEqual(update.args[0], [self.cli, "secret", "bulk", "--name", push_setup.WORKER])
        self.assertEqual(update.kwargs["env"]["WRANGLER_WRITE_LOGS"], "false")
        self.assertNotIn("synthetic data", str(update.kwargs["env"]))
        self.assertEqual(update.kwargs["stdout"], subprocess.DEVNULL)
        self.assertEqual(update.kwargs["stderr"], subprocess.DEVNULL)
        self.assertEqual(json.loads(update.kwargs["input"]), self.values)

    def test_no_overwrite_on_repeat_or_partial_job(self):
        for existing in self.values:
            with patch("push_setup.subprocess.run", return_value=self.listing(existing)) as run:
                with self.assertRaisesRegex(ValueError, "No overwrite"):
                    push_setup.install(self.cli, self.account, self.values)
                self.assertEqual(run.call_count, 1)

    def test_no_retry_after_unconfirmed_update(self):
        failure = subprocess.TimeoutExpired("wrangler", 60, stderr=b"private error")
        with patch("push_setup.subprocess.run", side_effect=[self.listing(), failure]) as run:
            with self.assertRaisesRegex(ValueError, "Unconfirmed update") as message:
                push_setup.install(self.cli, self.account, self.values)
            self.assertNotIn("private", str(message.exception))
            self.assertEqual(run.call_count, 2)

    def test_no_settings_lost_silently(self):
        replies = [self.listing("OTHER"), None, self.listing(*self.values)]
        with patch("push_setup.subprocess.run", side_effect=replies):
            with self.assertRaisesRegex(ValueError, "Secret names changed"):
                push_setup.install(self.cli, self.account, self.values)

    def test_key_cannot_be_world_readable_or_linked(self):
        key = self.cli.parent / "AuthKey_EXAMPLE123.p8"
        key.write_bytes(b"fixture")
        key.chmod(0o644)
        with self.assertRaisesRegex(ValueError, "owner-only"):
            push_setup.private_settings(key, {})
        link = self.cli.parent / "AuthKey_EXAMPLE124.p8"
        link.symlink_to(key)
        with self.assertRaises(OSError):
            push_setup.private_settings(link, {})
