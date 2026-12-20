"""Load an explicit list of build settings. Never execute .env as shell code."""
import argparse
import os
from pathlib import Path
import re
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_ID = "org.example.Horizon"
FIELDS = ("HORIZON_TEAM", "HORIZON_IOS_ID", "HORIZON_MAC_ID", "HORIZON_MAC_LOCAL_ID",
          "HORIZON_MAC_CERT", "HORIZON_PROFILE")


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
    for name in ("HORIZON_IOS_ID", "HORIZON_MAC_ID"):
        value = values.setdefault(name, DEFAULT_ID)
        if not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", value):
            raise SystemExit(f"Invalid {name}")
    if "HORIZON_TEAM" in values and not re.fullmatch(r"[A-Z0-9]{10}", values["HORIZON_TEAM"]):
        raise SystemExit("Invalid HORIZON_TEAM")
    return values


def write_xcode(config):
    # Only the bundle identifier and team belong in the Xcode build settings.
    lines = ["// Generated locally. Do not commit.", "PRODUCT_BUNDLE_IDENTIFIER = " + config["HORIZON_IOS_ID"]]
    if "HORIZON_TEAM" in config:
        lines.append("DEVELOPMENT_TEAM = " + config["HORIZON_TEAM"])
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
