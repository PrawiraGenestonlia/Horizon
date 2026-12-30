"""Device handoff checks. No signing, registration, installation or launch."""
from contextlib import ExitStack, redirect_stdout
from io import StringIO
import json
import os
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch


def target(identifier="target", udid="test-phone", transport="wired", paired="paired"):
    return dict(identifier=identifier,
                hardwareProperties=dict(udid=udid, reality="physical", deviceType="iPhone"),
                connectionProperties=dict(transportType=transport, pairingState=paired))


class PreparedInstallTests(unittest.TestCase):
    def setUp(self):
        # package.py resolves its build configuration on import.
        stack = ExitStack()
        self.addCleanup(stack.close)
        # A mock must never leave a successful device install in a release log.
        stack.enter_context(redirect_stdout(StringIO()))
        stack.enter_context(patch.dict(os.environ, {"HORIZON_TEAM": "TESTTEAM01"}))
        self.addCleanup(os.chdir, Path.cwd())
        import phone
        self.tool = phone
        self.prepared = Path("Device-Tests")
        self.app = self.prepared / "iPhone/Horizon.app"
        self.devices = [[target()], [target()]]
        self.operations = []
        self.verify = stack.enter_context(patch.object(phone, "prepared_pair", return_value=self.app))
        stack.enter_context(patch.object(phone, "read", side_effect=self.command))
        stack.enter_context(patch.object(phone, "verify_pair", return_value="108"))
        stack.enter_context(patch.object(phone, "decode", return_value=dict(
            ProvisionedDevices=["test-phone"], TeamIdentifier=["TESTTEAM01"])))
        for name in ("matching", "development_build", "ios", "run"):
            stack.enter_context(patch.object(phone, name, side_effect=AssertionError(name)))

    def command(self, *args):
        self.assertEqual(args[:2], ("xcrun", "devicectl"))
        if args[2:4] == ("list", "devices"):
            output = Path(args[-1])
            self.assertFalse(output.exists())
            output.write_text(json.dumps({"result": {"devices": self.devices.pop(0)}}))
        else:
            self.operations.append(args)

    def test_preflight_does_not_contact_a_phone(self):
        self.tool.install(prepared=self.prepared, check_only=True)
        self.verify.assert_called_once()
        self.assertEqual(len(self.devices), 2)
        self.assertFalse(self.operations)

    def test_no_wired_target_or_multiple_phones(self):
        for devices in ([], [target(transport="localNetwork")], [target(paired="unpaired")],
                        [target(), target("another")], [target(udid="")]):
            self.devices = [devices]
            with self.assertRaises(SystemExit):
                self.tool.install(prepared=self.prepared)
        self.verify.assert_not_called()
        self.assertFalse(self.operations)

    def test_recheck_device_after_verification(self):
        for after in ([], [target("another")], [target(udid="other")], [target(transport="localNetwork")]):
            self.devices = [[target()], after]
            with self.assertRaises(SystemExit):
                self.tool.install(prepared=self.prepared)
        self.assertFalse(self.operations)

    def test_rejected_pair_stops_before_install(self):
        self.verify.side_effect = ValueError("expired")
        with self.assertRaisesRegex(ValueError, "expired"):
            self.tool.install(prepared=self.prepared)
        self.assertFalse(self.operations)

    def test_install_once_without_signing_and_launch_only_after_success(self):
        self.tool.install(prepared=self.prepared)
        self.assertEqual(self.verify.call_args.args[-1], "test-phone")
        install, launch = self.operations
        self.assertEqual(install[2:], ("device", "install", "app", "--device", "target", str(self.app)))
        self.assertEqual(launch[2:], ("device", "process", "launch", "--device", "target", self.tool.bundle))

    def test_no_launch_or_retry_if_install_result_is_unknown(self):
        def fail_install(*args):
            self.command(*args)
            if self.operations:
                raise subprocess.CalledProcessError(1, args)
        self.tool.read.side_effect = fail_install
        with self.assertRaises(subprocess.CalledProcessError):
            self.tool.install(prepared=self.prepared)
        self.assertEqual(len(self.operations), 1)
