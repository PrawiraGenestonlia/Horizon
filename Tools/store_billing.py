#!/usr/bin/env python3
"""Stage the first Horizon sandbox billing credentials. Offline unless --apply is explicit."""
import argparse
from base64 import b64encode
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import time

from config import ROOT, settings
import push_setup
import store_readiness
from store_check import check_catalog, require
from store_sandbox import catalog_groups


APPLE_ROOT_G3 = "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179"
PUSH = ("APNS_ENVIRONMENT", "APNS_KEY_ID", "APNS_PRIVATE_KEY", "APNS_TEAM_ID", "APNS_TOPIC")


def prepare(key, certificate, config, environ):
    match = re.fullmatch(r"SubscriptionKey_([A-Z0-9]{10})\.p8", key.name)
    require(match, "Use a separate In-App Purchase key with its original filename.")
    bundle = config["HORIZON_STORE_MAC_ID"]
    require(config["HORIZON_SETUP_HOST"] == store_readiness.HOST == push_setup.HOST
            and re.fullmatch(r"[a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+", bundle)
            and not bundle.startswith("org.example.")
            and bundle not in (config["HORIZON_MAC_ID"], config["HORIZON_IOS_ID"], config.get("HORIZON_MAC_LOCAL_ID")),
            "Check the Store Mac bundle and Horizon endpoint.")
    catalog = json.loads((ROOT / "Config/MacPlans.storekit").read_text())
    check_catalog(catalog)
    group, _ = catalog_groups(environ.get("HORIZON_STORE_GROUP_ID"), catalog)
    issuer = environ.get("HORIZON_STORE_ISSUER", "")
    app = environ.get("HORIZON_STORE_APP_ID", "")
    require(re.fullmatch(r"[1-9][0-9]{0,15}", app) and int(app) < 2**53 and app != group
            and re.fullmatch(r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}", issuer),
            "Check the Mac app ID and issuer.")
    require(certificate.is_file() and certificate.stat().st_size <= 8192, "Use the Apple G3 root in DER format.")
    root = certificate.read_bytes()
    require(sha256(root).hexdigest() == APPLE_ROOT_G3, "Apple G3 root does not match.")
    return {"STORE_APP_ID": app, "STORE_GROUP": group, "STORE_ISSUER": issuer, "STORE_BUNDLE": bundle,
            "STORE_ROOT_G3": b64encode(root).decode("ascii"), "STORE_KEY_ID": match[1],
            "STORE_IAP_KEY": push_setup.read_apple_key(key)}


def check_stage(report, *, activated):
    checks = report["checks"]
    production = checks["/membership"]
    sandbox = checks["/membership/sandbox"]
    require(report["host"] == store_readiness.HOST and all(checks[p]["pass"] for p in store_readiness.PAGES)
            and production["http"] == 404 and production.get("noStore") and production.get("noMarker"),
            "Check the beta site and disabled production route.")
    if activated:
        require(sandbox["pass"], "Unconfirmed update. Inspect sandbox readiness before another attempt.")
    else:
        require(sandbox["http"] == 503 and sandbox.get("noStore") and sandbox.get("noMarker"),
                "Only the unconfigured sandbox route is eligible.")


def activate(wrangler, account, values):
    # No web form, receipt, session, or change to the environment or notification switches.
    check_stage(store_readiness.check(), activated=False)
    push_setup.install(wrangler, account, values, required_secrets=PUSH)
    # Secrets can be visible in the control plane before the updated Worker
    # serves this location. Only re-read the public endpoints. Never reapply.
    for delay in (1, 2, 4, 8):
        status = store_readiness.check()
        if status["checks"]["/membership/sandbox"].get("http") != 503:
            check_stage(status, activated=True)
            return
        check_stage(status, activated=False)
        time.sleep(delay)
    check_stage(store_readiness.check(), activated=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("key", type=Path)
    parser.add_argument("root", type=Path)
    parser.add_argument("--wrangler", type=Path)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    values = prepare(args.key, args.root, settings(), os.environ)
    if not args.apply:
        print("Local billing inputs checked. No connection or purchase attempted.")
        return
    require(args.wrangler, "Select the installed Wrangler executable.")
    activate(args.wrangler, os.environ.get("CLOUDFLARE_ACCOUNT_ID", ""), values)
    print("Sandbox probe passed. Production remains closed. Apple purchase verification is still required.")


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        # CLI messages can contain provider IDs and paths. Never echo them.
        reason = str(exc) if type(exc) is ValueError and str(exc).startswith(
            ("Existing settings", "Only the unconfigured", "Unconfirmed update", "Secret names changed",
             "Check the beta", "The target is missing")) else type(exc).__name__
        raise SystemExit("Sandbox setup stopped. " + reason) from None
