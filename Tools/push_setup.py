#!/usr/bin/env python3
"""Check the exported companion and install its first production provider key.

Offline by default. Never logs provider material or sends a notification.
"""
import argparse
from base64 import b64decode, b64encode
import json
import os
from pathlib import Path
import plistlib
import re
import stat
import subprocess
import tempfile
import zipfile

from config import ROOT, settings
from store_check import require


WORKER = "horizon-direct-setup"
HOST = "horizon.x-dream.tech"


def check_target(ipa, config):
    topic, team = config["HORIZON_IOS_ID"], config["HORIZON_TEAM"]
    require(ipa.is_file() and ipa.suffix == ".ipa" and not ipa.is_symlink(), "Choose the signed Store IPA.")
    with zipfile.ZipFile(ipa) as z:
        app = "Payload/Horizon.app/"
        info = plistlib.loads(z.read(app + "Info.plist"))
        profile = z.read(app + "embedded.mobileprovision")
    decoded = subprocess.run(["/usr/bin/security", "cms", "-D"], input=profile, capture_output=True,
                             check=True, timeout=15)
    profile = plistlib.loads(decoded.stdout)
    rights = profile["Entitlements"]
    require(info["CFBundleIdentifier"] == topic and info["HorizonPushEnvironment"] == "production"
            and info["HorizonSetupHost"] == config["HORIZON_SETUP_HOST"] == HOST
            and team in profile["TeamIdentifier"] and not rights.get("get-task-allow")
            and rights["application-identifier"].partition(".")[2] == topic
            and rights["aps-environment"] == "production" and "ProvisionedDevices" not in profile
            and not profile.get("ProvisionsAllDevices"), "Expected this team’s production companion and service.")
    return {"APNS_TEAM_ID": team, "APNS_TOPIC": topic, "APNS_ENVIRONMENT": "production"}


def read_apple_key(key):
    require(not key.resolve().is_relative_to(ROOT), "Keep the original Apple key outside the project.")
    with os.fdopen(os.open(key, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as file:
        info = os.fstat(file.fileno())
        require(stat.S_ISREG(info.st_mode) and info.st_uid == os.getuid() and info.st_nlink == 1
                and not info.st_mode & 0o077 and 0 < info.st_size <= 2048, "Use an owner-only Apple key file.")
        raw = file.read(2049)
    # OpenSSL reads only the first PEM object. Never send trailing text or
    # another private key to the provider as part of the same secret.
    message = "Choose one unmodified Apple PKCS#8 key."
    require(len(raw) == info.st_size, message)
    pem = re.fullmatch(rb"-----BEGIN PRIVATE KEY-----\r?\n([A-Za-z0-9+/=\r\n]+?)\r?\n"
                       rb"-----END PRIVATE KEY-----(?:\r?\n)?", raw)
    require(pem, message)
    encoded = b"".join(pem[1].splitlines())
    try:
        der = b64decode(encoded, validate=True)
    except ValueError:
        raise ValueError(message) from None
    require(b64encode(der) == encoded and len(der) >= 2 and der[0] == 0x30, message)
    # Require one complete DER sequence within the small file size bound.
    width = der[1] - 128 if der[1] >= 128 else 0
    require(width <= 2 and der[1] != 128 and len(der) > 2 + width, message)
    length = int.from_bytes(der[2:2 + width], "big") if width else der[1]
    require(len(der) == 2 + width + length, message)
    # Check the public curve without putting private key data on a command line.
    public = subprocess.run(["/usr/bin/openssl", "pkey", "-passin", "pass:", "-pubout", "-outform", "der"],
                            input=raw, capture_output=True, check=True, timeout=10).stdout
    require(public.startswith(bytes.fromhex("3059301306072a8648ce3d020106082a8648ce3d030107")),
            "Expected an Apple P-256 signing key.")
    return raw.decode("ascii")


def private_settings(key, target):
    key_id = re.fullmatch(r"AuthKey_([A-Z0-9]{10})\.p8", key.name)
    require(key_id, "Choose the original Apple push key.")
    return {**target, "APNS_KEY_ID": key_id[1], "APNS_PRIVATE_KEY": read_apple_key(key)}


def install(wrangler, account, values, *, required_secrets=()):
    require(wrangler.is_absolute() and wrangler.is_file() and re.fullmatch(r"[a-f0-9]{32}", account),
            "Supply the installed Wrangler executable and the approved Cloudflare account.")
    # Do not inherit alternate API endpoints, project secrets, debug flags or
    # injected Node options. Use the operator’s existing Cloudflare login.
    env = {k: os.environ[k] for k in ("PATH", "HOME", "USER", "TMPDIR", "LANG") if k in os.environ}
    env.update(CLOUDFLARE_ACCOUNT_ID=account, WRANGLER_WRITE_LOGS="false", WRANGLER_LOG_SANITIZE="true",
               WRANGLER_SEND_METRICS="false", WRANGLER_HIDE_BANNER="true", CI="true")
    with tempfile.TemporaryDirectory() as folder:
        def names():
            reply = subprocess.run([wrangler, "secret", "list", "--name", WORKER, "--format", "json"],
                                   cwd=folder, env=env, input=b"", capture_output=True, check=True, timeout=40)
            return {item["name"]: item["type"] for item in json.loads(reply.stdout)}

        before = names()
        require(all(before.get(k) == "secret_text" for k in required_secrets),
                "The target is missing required secrets. No change attempted.")
        require(not before.keys() & values.keys(), "Existing settings detected. No overwrite attempted.")
        # One merge patch. No private file in the workspace, terminal or log.
        try:
            subprocess.run([wrangler, "secret", "bulk", "--name", WORKER], cwd=folder, env=env,
                           input=json.dumps(values).encode(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                           check=True, timeout=60)
            after = names()
        except (OSError, subprocess.SubprocessError, ValueError, KeyError) as exc:
            raise ValueError("Unconfirmed update. Verify Worker secret names before another attempt.") from exc
        require(after == {**before, **dict.fromkeys(values, "secret_text")},
                "Secret names changed unexpectedly. Verify the Worker before proceeding.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("key", type=Path)
    parser.add_argument("--wrangler", type=Path)
    parser.add_argument("--apply", action="store_true", help="Install only on the existing Horizon Worker.")
    args = parser.parse_args()
    values = private_settings(args.key, check_target(args.ipa, settings()))
    if not args.apply:
        print("Local target, production profile and key format checked. No network change.")
        return
    require(args.wrangler, "Choose the local Wrangler executable.")
    install(args.wrangler, os.environ.get("CLOUDFLARE_ACCOUNT_ID", ""), values)
    print("Production secret names verified. No host enrolled and no alert sent.")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        # Never show CLI output, malformed key bytes, provider identifiers or paths.
        reason = str(exc) if type(exc) is ValueError and str(exc).startswith(
            ("Existing settings", "Unconfirmed update", "Secret names changed")) else type(exc).__name__
        raise SystemExit("Push setup stopped. " + reason) from None
