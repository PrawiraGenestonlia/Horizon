#!/usr/bin/env python3
"""Offline planning for one shared free account, never a service enrollment."""
import argparse
from dataclasses import dataclass


@dataclass(frozen=True)
class Load:
    workers: int
    objects: int
    writes: int
    active_seconds: int
    read_rows: int

    @property
    def gb_seconds(self):
        # Cloudflare accounts for 128 MB per active Durable Object.
        return (self.active_seconds * 128 + 999) // 1000

    @property
    def within_reserve(self):
        # Leave the same 20 percent reserve in each daily dimension.
        return (max(self.workers, self.objects, self.writes) <= 80_000
                and self.gb_seconds <= 10_400 and self.read_rows <= 4_000_000)


def viewer_cost(reply_ms, legacy):
    """Requests and maximum held milliseconds for a single uncrowded offer.

    Ignore network transit. Count only viewer requests, including the first.
    A missing reply may leave the final hold open beyond the client deadline.
    Charge host requests, sign-in, retries and rejected offers separately.
    """
    if not 0 <= reply_ms <= 15_000:
        raise ValueError("Use 0 to 15000 ms for reply time. Use 15000 to model a timeout.")
    start, calls, held = 0, 0, 0
    while start < 14_000:
        calls += 1
        wait = 0 if legacy else min(1500, max(0, reply_ms - start), 15_000 - start)
        held += wait
        if start + wait >= reply_ms:
            break
        start += wait + 750
    return calls, held


def estimate(macs, pairs, polling_minutes, messages, extra, attempts_per_mac=72, *,
             fallback_sessions=0, fallback_minutes=0, other_seconds=0, other_reads=0,
             stream_switches=0, held_pairs=0, short_pairs=0, buffered_pairs=0, alerts=0,
             local_pairs=0, viewer_attempts=0, reply_ms=15000, legacy_replies=False):
    """Screen a fleet, not the number of Macs allowed on one Apple Account."""
    if min(macs, pairs, messages, extra) < 0 or not 0 <= polling_minutes <= 1440 or attempts_per_mac < 72:
        raise ValueError("Check the daily workload and include at least 72 renewals per active Mac.")
    if min(held_pairs, short_pairs, buffered_pairs, alerts, local_pairs, viewer_attempts) < 0 or held_pairs + short_pairs + buffered_pairs + local_pairs > pairs:
        raise ValueError("Count alert attempts and each active pairing once, using non-negative values.")
    # Only exclude pairs with uninterrupted LAN evidence for the *whole*
    # interval. Treat intermittent phones as remote and still charge all
    # registration attempts, alerts, connection setup and transport switches.
    pairs -= local_pairs
    calls, held_ms = viewer_cost(reply_ms, legacy_replies)
    if min(fallback_sessions, fallback_minutes, other_seconds, other_reads, stream_switches) < 0 or fallback_minutes > fallback_sessions * 30:
        raise ValueError("Include each session and its duration, up to 30 minutes per session.")
    # A full day includes 288 room changes, two boundary listeners and
    # two initial direct checks per pair. Retain idle use during poll storms
    # as headroom. Each six-second lookup can inspect two rooms.
    # HTTPS holds one waiting connection per room, just like the socket.
    # Allow two failed upgrades and two extra lookups on a switch near a
    # room boundary. Count actual reconnects separately from idle waiting.
    # A room including both overlap windows lasts up to 340 seconds.
    # Completed responses renew at 55s, at most seven requests per room.
    # Include two transport switches per held pair before the first wait.
    # Short holds renew after 25s, or 14 requests per 340s room.
    # A 55s buffered listener and a 55s quiet listener cost the same once
    # parked. Budget an extra failed buffered attempt on older endpoints.
    stream_switches += 2 * buffered_pairs + 3 * held_pairs + 4 * short_pairs
    # Count an extra hourly socket attempt on every finite-response path.
    # Conservatively charge all 24 failed probes. A successful upgrade
    # replaces later HTTP requests and does not need polling on top.
    probes = 24 * (held_pairs + short_pairs + buffered_pairs)
    listeners = 290 * (pairs + 6 * (held_pairs + buffered_pairs) + 13 * short_pairs) + 2 * stream_switches + probes
    rooms = listeners + (2 + 20 * polling_minutes) * pairs + 2 * stream_switches
    renewals = macs * attempts_per_mac
    # A HEAD and a POST per renewal. Each positive request also consults
    # the account object. Include a cleanup alarm per grant as an upper
    # planning allowance, plus one permission lookup per new listener.
    workers = rooms + 2 * renewals + extra + calls * viewer_attempts
    # Each Apple lookup also reads the account revision before issuing
    # the status request, even when a concurrent refund blocks admission.
    objects = rooms + listeners + 5 * renewals + (messages + 19) // 20 + extra + calls * viewer_attempts
    # Account and capacity each have a row, index, alarm and cleanup.
    # Count both calls and alarms above. Actual usage must
    # be reconciled with the provider's meter before increasing traffic.
    writes = 12 * renewals + extra
    # One viewer and one host socket. The host approval and initial deadline
    # each use an account call. Budget another call per 45 seconds and one
    # final near-deadline check, rounding each session up separately.
    rechecks = (fallback_minutes * 60 + 44) // 45 + 2 * fallback_sessions
    workers += 2 * fallback_sessions
    objects += 4 * fallback_sessions + rechecks
    # Include up to 22s waiting for the peer on top of each connected
    # interval. Account for other active objects from the provider meter.
    active = fallback_minutes * 60 + 22 * fallback_sessions + other_seconds
    active += (viewer_attempts * held_ms + 999) // 1000
    # Planning allowance for schema and permission reads. Include actual
    # alarm scans and unrelated usage in other_reads.
    reads = 2 * (listeners + 2 * fallback_sessions + rechecks) + (12 + macs) * renewals + other_reads
    # Each phone counts separately. Budget an account read, an alert object
    # fetch and an alarm per attempt, including ambiguous delivery. Include
    # nonce storage, cleanup and a conservative provider wait per request.
    return Load(workers + alerts, objects + 3 * alerts, writes + 4 * alerts,
                active + 10 * alerts, reads + 4 * alerts)


def polling_headroom(**daily):
    """Largest number of minutes of full polling the supplied day can absorb."""
    lower, upper = -1, 1441
    while upper - lower > 1:
        mid = (lower + upper) // 2
        if estimate(**daily, polling_minutes=mid).within_reserve:
            lower = mid
        else:
            upper = mid
    return lower


def short_pair_budget(*, pairs, held_pairs=0, buffered_pairs=0, short_pairs=0, **daily):
    """Worst-case short connections allowed among pairs with no other finite hold."""
    low, high = -1, pairs - held_pairs - buffered_pairs - daily.get("local_pairs", 0) + 1
    while low + 1 < high:
        count = (low + high) // 2
        load = estimate(pairs=pairs, held_pairs=held_pairs, buffered_pairs=buffered_pairs,
                        short_pairs=count, **daily)
        if load.within_reserve:
            low = count
        else:
            high = count
    return low


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("macs", "pairs", "polling-minutes", "messages", "extra"):
        parser.add_argument("--" + name, type=int, required=True)
    parser.add_argument("--attempts-per-mac", type=int, default=72)
    parser.add_argument("--local-pairs", type=int, default=0, help="Pairs continuously verified on LAN all day")
    parser.add_argument("--viewer-attempts", type=int, default=0, help="Additional viewer-only attempts. Include host traffic in extra.")
    parser.add_argument("--reply-ms", type=int, default=15000, help="Time to host answer, 15000 for no answer")
    parser.add_argument("--legacy-replies", action="store_true", help="Model an older phone or Worker without bounded waits")
    for name in ("fallback-sessions", "fallback-minutes", "other-seconds", "other-reads", "stream-switches",
                 "held-pairs", "short-pairs", "buffered-pairs", "alerts"):
        parser.add_argument("--" + name, type=int, default=0)
    try:
        daily = vars(parser.parse_args())
        load = estimate(**daily)
        short_limit = short_pair_budget(**daily)
        daily.pop("polling_minutes")
        headroom = polling_headroom(**daily)
    except ValueError as issue:
        parser.error(str(issue))
    for label, count in (("Worker requests", load.workers), ("Object requests", load.objects),
                         ("Estimated storage writes", load.writes)):
        print(f"{label}  {count:,} / 100,000 per day")
    print(f"Estimated active duration  {load.gb_seconds:,} / 13,000 GB-s per day")
    print(f"Estimated rows read  {load.read_rows:,} / 5,000,000 per day")
    print("Model only. Include non-session usage. Verify CPU, bytes, peak traffic and all totals against live meters.")
    if short_limit >= 0:
        print(f"At most {short_limit} pairs on 25-second waits at this load. Keep other transport counts fixed.")
    else:
        print("Even zero short waits exceed the reserve at this load.")
    if headroom >= 0:
        print(f"All-pair polling allowance for this workload  {headroom} minutes per day.")
    else:
        print("Reduce this workload before testing. It exceeds the reserve even with no polling.")
    if not load.within_reserve:
        print("Hold expansion. The model exceeds the operating reserve.")
        return 1
    print("Within the modeled reserve. No live capacity test performed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
