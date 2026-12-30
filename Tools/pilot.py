#!/usr/bin/env python3
"""Evaluate the three private pilot phases. Reads anonymous, manually recorded observations only."""
import argparse
import csv
from decimal import Decimal
import os
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
CHOICE = r"yes|no"
ELAPSED = r"miss|(?:0|[1-9][0-9]{0,4})(?:\.[0-9]{1,3})?"
STEP = r"pass|fail|unknown|skip"
COUNT = r"0|[1-9][0-9]{0,2}"
# Each line has a fixed identifier. Blank result cells together mean "not run".
SCHEMAS = {
    "first-use": (10, {
        "unaided": CHOICE, "monitor_seconds": ELAPSED, "recognition_seconds": ELAPSED,
        "accidental_desktop": CHOICE, "saved_mistaken_live": CHOICE,
    }),
    "cellular": (100, {
        "carrier": r"C[1-9][0-9]?", "network": r"H[1-9][0-9]?", "handoff": CHOICE,
        "hours_awake": COUNT, "locked": CHOICE, "display_off": CHOICE,
        "route": r"direct|fallback|unknown", "monitor_seconds": ELAPSED,
        "unlock": STEP + "|blocked", "video": STEP + "|blocked", "input": STEP + "|blocked",
    }),
    "return": (10, {
        "unprompted_days": r"[0-7]", "avoided_interruption": CHOICE,
        "price_choice": r"monthly|annual|neither", "missed_events": COUNT, "duplicate_events": COUNT,
    }),
}


def ids(count):
    prefix = "A" if count == 100 else "P"
    return [f"{prefix}{index:03d}" for index in range(1, count + 1)]


def init(folder):
    folder.mkdir(mode=0o700, parents=True, exist_ok=False)
    for name, (count, fields) in SCHEMAS.items():
        with (folder / f"{name}.csv").open("x", newline="", encoding="utf-8") as output:
            writer = csv.writer(output)
            writer.writerow(["id", *fields])
            for code in ids(count):
                writer.writerow([code, *([""] * len(fields))])


def read(folder, name):
    count, fields = SCHEMAS[name]
    expected = set(ids(count))
    path = folder / f"{name}.csv"
    if path.is_symlink() or not path.is_file() or path.stat().st_size > 65536:
        raise ValueError(f"{name}.csv needs a regular local template under 64 KiB.")
    results = []
    with path.open(newline="", encoding="utf-8-sig") as source:
        reader = csv.reader(source, strict=True)
        if next(reader, []) != ["id", *fields]:
            raise ValueError(f"Restore the original header of {name}.csv.")
        for row in reader:
            where = f"{name}.csv line {reader.line_num}"
            if len(row) != len(fields) + 1 or row[0] not in expected:
                raise ValueError(f"{where} has a duplicate, invalid ID or unexpected column.")
            expected.remove(row[0])
            if not any(row[1:]):
                continue
            record = dict(zip(fields, row[1:]))
            for field, pattern in fields.items():
                if not re.fullmatch(pattern, record[field]):
                    raise ValueError(f"{where} needs a valid {field}. See Marketing/PILOT.md.")
            if name == "cellular":
                stages = [record[k] for k in ("unlock", "video", "input")]
                if "blocked" in stages and (record["locked"] != "yes" or record["monitor_seconds"] == "miss"):
                    raise ValueError(f"{where} requires a fresh locked Monitor reading to verify blocked controls.")
                if record["input"] == "pass" and record["video"] != "pass":
                    raise ValueError(f"{where} needs a confirmed desktop image before testing input.")
                if record["route"] == "unknown" and record["monitor_seconds"] != "miss":
                    raise ValueError(f"{where} needs the route displayed with the fresh reading.")
                if record["locked"] == "no" and record["unlock"] != "skip":
                    raise ValueError(f"{where} must skip unlock on an unlocked host.")
            results.append(record)
    if expected:
        raise ValueError(f"{name}.csv has missing rows. Keep untested IDs with blank results.")
    return results


def within(value, limit):
    return value != "miss" and Decimal(value) <= limit


def summarize(folder, *, store=False):
    first, cellular, week = (read(folder, name) for name in SCHEMAS)
    edition = "Mac App Store" if store else "Unattended desktop"
    lines = [f"Private pilot · {edition} · manually recorded results only", ""]
    phases = []

    def gate(name, recorded, total, reached):
        status = "INCOMPLETE" if recorded < total else ("MET" if reached else "REVIEW")
        phases.append(status)
        lines.append(f"{name} · {recorded}/{total} recorded · {status}")

    first_ok = sum(r["unaided"] == "yes" and within(r["monitor_seconds"], 180) for r in first)
    waiting = sum(within(r["recognition_seconds"], 5) for r in first)
    desktops = sum(r["accidental_desktop"] == "yes" for r in first)
    stale = sum(r["saved_mistaken_live"] == "yes" for r in first)
    gate("1  First use", len(first), 10, first_ok >= 9 and waiting == 10 and not (desktops or stale))
    lines += [f"  Unaided in 180s {first_ok}/10 · Waiting task in 5s {waiting}/10",
              f"  Accidental desktops {desktops} · Mistook a saved reading for live {stale}", ""]

    quick = [r for r in cellular if within(r["monitor_seconds"], 30)]
    # A second carrier with only timeouts does not establish coverage.
    carriers = len({r["carrier"] for r in quick})
    networks = len({r["network"] for r in quick})
    moves = sum(r["handoff"] == "yes" for r in quick)
    overnight = [r for r in cellular if int(r["hours_awake"]) >= 24 and
                 r["locked"] == r["display_off"] == "yes"]
    ready = sum(within(r["monitor_seconds"], 30) for r in overnight)
    control = sum(within(r["monitor_seconds"], 30) and r["unlock"] == r["video"] == r["input"] == "pass"
                  for r in overnight)
    # The Store build can control an unlocked console. A sleeping display
    # and a locked console are separate experiences. Report both without
    # crediting either one as evidence for the other.
    display_asleep = [r for r in cellular if int(r["hours_awake"]) >= 24 and
                      r["locked"] == "no" and r["display_off"] == "yes"]
    resumed = sum(within(r["monitor_seconds"], 30) and r["video"] == r["input"] == "pass"
                  for r in display_asleep)
    # A failed or skipped step after one successful overnight run must
    # remain visible. Require all stages in the same eligible attempt.
    incomplete_control = len(overnight) - control
    routes = {r["route"] for r in quick}
    gate("2  Cellular Monitor", len(cellular), 100, len(quick) >= 95 and min(carriers, networks) >= 2
         and moves and ready and routes >= {"direct", "fallback"})
    lines += [f"  Fresh in 30s {len(quick)}/100 · Successful carriers {carriers} · Home networks {networks}",
              f"  Successful handoffs in 30s {moves} · Locked with display off after 24h {ready}/{len(overnight)}"]
    for route in ("direct", "fallback", "unknown"):
        success = sum(r["route"] == route for r in quick)
        attempts = sum(r["route"] == route for r in cellular)
        lines.append(f"  {route.capitalize()} within 30s {success}/{attempts}")
    lines.append("")
    if store:
        # An unlocked console with an asleep display is the Store control case.
        # The locked case must independently demonstrate denial, never a timeout.
        locked = [r for r in cellular if r["locked"] == "yes"]
        denied = sum(r["unlock"] == r["video"] == r["input"] == "blocked" for r in locked)
        gate("2b  Locked Mac privacy", len(cellular), 100,
             bool(overnight) and denied == len(locked) and ready == len(overnight))
        lines.append(f"  Confirmed Monitor only while locked {denied}/{len(locked)}")
        gate("2c  Store desktop with display asleep", len(cellular), 100,
             resumed == len(display_asleep) and {r["route"] for r in display_asleep} >= {"direct", "fallback"})
    else:
        gate("2b  Unattended desktop", len(cellular), 100, control > 0 and not incomplete_control)
    lines += ["  Separate desktop evidence",
              f"  24h unlocked, display off, Monitor in 30s + video + input confirmed {resumed}/{len(display_asleep)}",
              f"  24h locked, display off, Monitor in 30s + unlock + video + input confirmed {control}/{len(overnight)}"]
    for field in ("unlock", "video", "input"):
        labels = [f"{value} {sum(r[field] == value for r in cellular)}"
                  for value in ("pass", "fail", "unknown", "skip", "blocked")]
        lines.append(f"  {field.capitalize()} · " + " · ".join(labels))
    lines.append("")
    returns = sum(int(r["unprompted_days"]) >= 3 for r in week)
    value = sum(r["avoided_interruption"] == "yes" and r["price_choice"] != "neither" for r in week)
    missed = sum(int(r["missed_events"]) for r in week)
    duplicates = sum(int(r["duplicate_events"]) for r in week)
    gate("3  Return visits", len(week), 10, returns >= 5 and value >= 3)
    lines += [f"  Returned on 3+ days {returns}/10 · Avoided interruption and chose a price {value}/10",
              f"  Missed events {missed} · Duplicates {duplicates}", ""]
    if store:
        lines.append("This report cannot establish locked desktop control. That requires the separate unattended pilot.")
    elif not control:
        lines.append("Pending evidence of unattended control after 24 hours.")
    gate("3b  Event reliability", len(week), 10, not (missed or duplicates))
    if missed or duplicates:
        lines.append("Investigate event delivery before expanding the pilot.")
    lines.append("Pilot measures do not certify production access, security, billing or release approval.")
    return "\n".join(lines), all(status == "MET" for status in phases)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["init", "report"])
    parser.add_argument("folder", type=Path)
    parser.add_argument("--require-targets", action="store_true", help="Return 1 if any pilot phase is incomplete or below target.")
    parser.add_argument("--store", action="store_true", help="Check the Store edition's locked privacy and display sleep behavior.")
    args = parser.parse_args()
    path = args.folder.expanduser().resolve()
    if path == ROOT or ROOT in path.parents:
        parser.error("Use a private folder outside the source repository.")
    try:
        if args.command == "init":
            if args.require_targets or args.store:
                parser.error("--require-targets and --store are for reports only.")
            os.umask(0o077)
            init(path)
            print("Created three blank worksheets. No information was sent.")
        else:
            summary, met = summarize(path, store=args.store)
            print(summary)
            if args.require_targets and not met:
                return 1
    except FileExistsError:
        parser.error("That folder exists. Use report to read it or create a new pilot folder.")
    except (OSError, csv.Error, UnicodeError):
        parser.error("Cannot process the pilot files. Check permissions and use the original UTF-8 templates.")
    except ValueError as error:
        parser.error(str(error))
    return 0


if __name__ == "__main__":
    sys.exit(main())
