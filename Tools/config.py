"""Load an explicit list of build settings. Never execute .env as shell code."""
import argparse
import os
from pathlib import Path
import re
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_ID = "org.example.Horizon"
FIELDS = ("HORIZON_STORE_MAC_ID", "HORIZON_PUSH_ENVIRONMENT", "HORIZON_TEAM", "HORIZON_IOS_ID", "HORIZON_MAC_ID", "HORIZON_MAC_LOCAL_ID",
          "HORIZON_MAC_CERT", "HORIZON_PROFILE", "HORIZON_SETUP_HOST", "HORIZON_UPDATE_FEED",
          "HORIZON_SERVER_UPDATE_FEED", "HORIZON_UPDATE_PUBLIC_KEY")


def valid_setup_host(host):
    # Match InternetDiscovery.serviceURL, including existing self-hosted Workers.
    label = r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"
    return isinstance(host, str) and (
        host == "horizon.x-dream.tech" or bool(re.fullmatch(rf"{label}\.{label}\.workers\.dev", host))
    )


def settings():
    path = ROOT / ".env"
    values = {}
    if path.exists():
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            name, sep, value = line.partition("=")
            name = name.strip()
            if not sep or name not in FIELDS or name in values:
                raise SystemExit(f"Invalid or duplicate .env setting on line {number}")
            values[name] = value.strip()
    for name in FIELDS:
        if name in os.environ:
            values[name] = os.environ[name]
    values = {k: v for k, v in values.items() if v}
    values.setdefault("HORIZON_STORE_MAC_ID", "org.example.Horizon.Store")
    for name in ("HORIZON_STORE_MAC_ID", "HORIZON_IOS_ID", "HORIZON_MAC_ID"):
        value = values.setdefault(name, DEFAULT_ID)
        if not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", value):
            raise SystemExit(f"Invalid {name}")
    if "HORIZON_TEAM" in values and not re.fullmatch(r"[A-Z0-9]{10}", values["HORIZON_TEAM"]):
        raise SystemExit("Invalid HORIZON_TEAM")
    if "HORIZON_SETUP_HOST" in values and not valid_setup_host(values["HORIZON_SETUP_HOST"]):
        raise SystemExit("Invalid discovery hostname")
    if "HORIZON_PUSH_ENVIRONMENT" in values:
        if values["HORIZON_PUSH_ENVIRONMENT"] not in {"development", "production"}:
            raise SystemExit("Invalid push environment")
        if "HORIZON_SETUP_HOST" not in values:
            raise SystemExit("Configure the alert provider before enabling push.")
    return values


def write_xcode(config):
    # Build settings contain only public application configuration.
    lines = ["// Generated locally. Do not commit.", "HZ_BASE_ID = " + config["HORIZON_IOS_ID"]]
    lines.append("HZ_STORE_MAC_ID = " + config["HORIZON_STORE_MAC_ID"])
    if "HORIZON_SETUP_HOST" in config:
        lines.append("HORIZON_SETUP_HOST = " + config["HORIZON_SETUP_HOST"])
    if "HORIZON_TEAM" in config:
        lines.append("DEVELOPMENT_TEAM = " + config["HORIZON_TEAM"])
    if "HORIZON_PUSH_ENVIRONMENT" in config:
        lines.append("HZ_PHONE_ENTITLEMENTS = Config/PhoneAlerts.entitlements")
        lines.append("HORIZON_PUSH_ENVIRONMENT = " + config["HORIZON_PUSH_ENVIRONMENT"])
    output = ROOT / "Config" / "Local.xcconfig"
    with tempfile.NamedTemporaryFile(mode="w", dir=output.parent, delete=False) as f:
        f.write("\n".join(lines) + "\n")
    Path(f.name).replace(output)
    print("Updated the ignored Config/Local.xcconfig")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--get", choices=FIELDS)
    args = parser.parse_args()
    config = settings()
    if args.get:
        print(config.get(args.get, ""))
    else:
        write_xcode(config)
