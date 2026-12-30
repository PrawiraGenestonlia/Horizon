#!/usr/bin/env python3
"""Review a whole private pilot inventory and prepare an offline registry file.

Input consists only of supervised public enrollment requests. Never read a host
key, contact Cloudflare or overwrite an existing operator decision.
"""
import argparse
import json
import os
from pathlib import Path
import re
import time

ROOT = Path(__file__).resolve().parents[1]
DAY = 86400
# Cloudflare's daily free request and KV read limits. Leave space for other use.
DAILY = 100_000


def unique(items):
    result = {}
    for name, value in items:
        if name in result:
            raise ValueError("Duplicate registration field.")
        result[name] = value
    return result


def requests(files, now, allow_alerts):
    seen = set()
    rows = []
    for path in files:
        if path.suffix != ".json" or path.is_symlink() or not path.is_file() or path.stat().st_size > 4096:
            raise ValueError("Use individual public enrollment JSON files.")
        [row] = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique)
        if set(row) != {"key", "value", "expiration"} or not re.fullmatch(r"host-v1:[a-f0-9]{64}", row["key"]):
            raise ValueError("Unexpected registration fields.")
        if row["key"] in seen:
            raise ValueError("Duplicate host.")
        grant = json.loads(row["value"], object_pairs_hook=unique)
        if set(grant) != {"v", "enabled", "from", "until", "wait", "bridge", "alert"}:
            raise ValueError("Check registration scope.")
        if (any(type(x) is not int for x in [grant["v"], grant["from"], grant["until"], row["expiration"]])
                or grant["v"] != 1 or not 0 <= grant["from"] <= now < grant["until"] <= grant["from"] + 14 * DAY
                or grant["until"] != row["expiration"]):
            raise ValueError("Expired or invalid registration period.")
        if (any(grant[scope] is not True for scope in ("enabled", "wait", "bridge"))
                or type(grant["alert"]) is not bool or (grant["alert"] and not allow_alerts)):
            raise ValueError("Unexpected grant or unapproved notification access.")
        seen.add(row["key"])
        # Reconstruct records so unrelated data is never included in the output.
        rows.append(dict(key=row["key"], value=json.dumps(grant, separators=(",", ":")),
                         expiration=grant["until"]))
    return rows


def budget(pairs, polling_minutes, frames, other_requests, held_pairs=0):
    if pairs < 1 or not 0 <= polling_minutes <= 1440 or min(frames, other_requests) < 0:
        raise ValueError("Check the daily workload.")
    # Model first-day listeners plus the two initial room checks. A six-second
    # poll may check both rooms. Count two lookups for each poll. Reserve
    # extra calls for reconnects, alerts, quota errors and unrelated traffic.
    if not 0 <= held_pairs <= pairs:
        raise ValueError("Count only active pairs using completed HTTPS waits.")
    idle = pairs * 292 + (290 * 6 + 8) * held_pairs
    polling = pairs * polling_minutes * 20
    return idle + polling + (frames + 19) // 20 + other_requests


def write_batch(path, rows):
    if path.suffix != ".json" or path.resolve().is_relative_to(ROOT) or path.is_symlink():
        raise ValueError("Use a new private JSON file outside the repository.")
    data = json.dumps(rows, separators=(",", ":"))
    with open(path, "x", encoding="utf-8", opener=lambda name, flags: os.open(name, flags, 0o600)) as file:
        file.write(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("files", nargs="+", type=Path)
    parser.add_argument("--allow-alerts", action="store_true", help="Accept explicit per-host notification requests.")
    parser.add_argument("--pairs", type=int, required=True, help="Total active pairings including existing hosts.")
    parser.add_argument("--held-pairs", type=int, default=0, help="Pairs behind buffering proxies all day.")
    parser.add_argument("--polling-minutes", type=int, required=True, help="Estimated minutes per pair per day.")
    parser.add_argument("--frames", type=int, required=True, help="Daily fallback frames across the whole account.")
    parser.add_argument("--other-requests", type=int, required=True, help="Other daily calls, including planned alerts and retries.")
    parser.add_argument("--save", type=Path, help="Optional operator-approved local file. No upload.")
    args = parser.parse_args()
    try:
        rows = requests(args.files, int(time.time()), args.allow_alerts)
        if args.pairs < len(rows):
            raise ValueError("Include at least one pairing for every test Mac.")
        estimate = budget(args.pairs, args.polling_minutes, args.frames, args.other_requests, args.held_pairs)
        print(f"{len(rows)} hosts · {args.pairs} pairings · estimated daily request allowance used {estimate:,}/{DAILY:,}")
        print("This scenario excludes execution time, storage, other limits and unexpected traffic.")
        if estimate > DAILY * 0.8:
            parser.error("Reduce the planned load. Keep a 20% operating reserve.")
        if args.save:
            write_batch(args.save, rows)
            print("Prepared an offline batch. Review each host independently before activation.")
    except (OSError, ValueError, TypeError, KeyError, RecursionError, IndexError):
        parser.error("Review registration format, validity, scopes, duplicates, workload and output location. No upload.")


if __name__ == "__main__":
    main()
