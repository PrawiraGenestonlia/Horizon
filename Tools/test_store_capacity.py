import unittest

from store_capacity import estimate, polling_headroom, short_pair_budget, viewer_cost


class LocalDiscoveryTests(unittest.TestCase):
    def test_local_excludes_only_its_listener(self):
        a = estimate(2, 3, 12, 80, 200, local_pairs=1, held_pairs=1, alerts=5)
        self.assertEqual(a, estimate(2, 2, 12, 80, 200, held_pairs=1, alerts=5))
        for value in (-1, 2):
            with self.assertRaises(ValueError):
                estimate(1, 2, 0, 0, 0, short_pairs=1, local_pairs=value)
        self.assertEqual(short_pair_budget(macs=1, pairs=2, polling_minutes=0,
                                          messages=0, extra=0, local_pairs=2), 0)

    def test_held_response_charges_request_and_duration(self):
        self.assertEqual(viewer_cost(1100, False), (1, 1100))
        self.assertEqual(viewer_cost(1100, True), (3, 0))
        self.assertEqual(viewer_cost(15000, False), (7, 10500))
        self.assertEqual(viewer_cost(15000, True), (19, 0))
        base = estimate(1, 1, 0, 0, 0)
        new = estimate(1, 1, 0, 0, 0, viewer_attempts=2, reply_ms=15000)
        self.assertEqual(new.workers - base.workers, 14)
        self.assertEqual(new.objects - base.objects, 14)
        self.assertEqual(new.active_seconds - base.active_seconds, 21)
        for t in (-1, 15001):
            with self.assertRaises(ValueError):
                viewer_cost(t, False)


class StoreCapacity(unittest.TestCase):
    def test_short_responses_count_each_timeout_and_transport_switch(self):
        healthy = estimate(1, 1, 0, 0, 0)
        slow = estimate(1, 1, 0, 0, 0, short_pairs=1)
        self.assertEqual(slow.workers - healthy.workers, 13 * 290 + 16 + 24)
        self.assertEqual(slow.objects - healthy.objects, 26 * 290 + 24 + 48)
        for short, held in ((1, 1), (2, 0), (-1, 1)):
            with self.assertRaises(ValueError):
                estimate(1, 1, 0, 0, 0, short_pairs=short, held_pairs=held)

    def test_poll_budget_reports_the_last_safe_minute(self):
        daily = dict(macs=8, pairs=10, messages=240000, extra=12000,
                     fallback_sessions=12, fallback_minutes=120)
        minutes = polling_headroom(**daily)
        self.assertGreater(minutes, 0)
        self.assertLess(minutes, 1440)
        self.assertTrue(estimate(**daily, polling_minutes=minutes).within_reserve)
        self.assertFalse(estimate(**daily, polling_minutes=minutes+1).within_reserve)
        self.assertEqual(polling_headroom(**daily, short_pairs=10), -1)
        self.assertEqual(polling_headroom(**{**daily, "macs":1,"pairs":1}, short_pairs=1), 1440)

    def test_each_mac_renews_once_even_with_several_pairings(self):
        base = estimate(1, 2, 0, 0, 0)
        added = estimate(2, 2, 0, 0, 0)
        self.assertEqual(added.workers - base.workers, 144)
        self.assertEqual(added.writes - base.writes, 864)
        self.assertEqual(base.objects, 2 * (290 + 292) + 360)

    def test_buffered_connections_cost_more_than_a_stream_but_less_than_polling(self):
        pilot = dict(macs=8, pairs=10, messages=240000, extra=12000,
                     fallback_sessions=12, fallback_minutes=120)
        stream = estimate(**pilot, polling_minutes=0)
        held = estimate(**pilot, polling_minutes=0, held_pairs=10)
        polling = estimate(**pilot, polling_minutes=1440)
        self.assertTrue(held.within_reserve)
        self.assertLess(stream.objects, held.objects)
        self.assertLess(held.objects, polling.objects)
        self.assertEqual(held.workers - stream.workers, 10 * (290 * 6 + 12 + 24))
        for invalid in (-1, 11):
            with self.assertRaises(ValueError):
                estimate(**pilot, polling_minutes=0, held_pairs=invalid)

    def test_buffered_service_and_notification_costs(self):
        def load(**kwargs):
            return estimate(8, 10, 0, 240000, 12000, fallback_sessions=12, fallback_minutes=120, **kwargs)
        buffered = load(buffered_pairs=10)
        busy = load(buffered_pairs=10, alerts=100)
        self.assertTrue(busy.within_reserve)
        self.assertFalse(load(short_pairs=10).within_reserve)
        self.assertEqual(busy.objects - buffered.objects, 300)
        self.assertEqual(busy.writes - buffered.writes, 400)
        self.assertEqual(busy.active_seconds - buffered.active_seconds, 1000)
        for invalid in [dict(alerts=-1), dict(buffered_pairs=-1), dict(buffered_pairs=8, held_pairs=3)]:
            with self.assertRaises(ValueError):
                load(**invalid)

    def test_weak_network_admission_preserves_twenty_percent_reserve(self):
        daily = dict(macs=8, pairs=10, messages=240000, extra=12000,
                     fallback_sessions=12, fallback_minutes=120, alerts=100, polling_minutes=0)
        limit = short_pair_budget(**daily)
        self.assertGreater(limit, 0)
        self.assertTrue(estimate(**daily, short_pairs=limit).within_reserve)
        self.assertFalse(estimate(**daily, short_pairs=limit+1).within_reserve)
        self.assertEqual(short_pair_budget(**daily, held_pairs=10), 0)
        self.assertEqual(short_pair_budget(**{**daily, "polling_minutes": 1440}), -1)

    def test_allowance_is_per_account(self):
        self.assertTrue(estimate(8, 10, 5, 240000, 12000).within_reserve)
        self.assertFalse(estimate(8, 10, 1440, 240000, 12000).within_reserve)
        self.assertFalse(estimate(1, 1, 0, 1600001, 0).within_reserve)
        self.assertFalse(estimate(100, 0, 0, 0, 0, attempts_per_mac=150).within_reserve)
        self.assertFalse(estimate(0, 0, 0, 0, 80001).within_reserve)

    def test_streaming_counts_reconnections_and_preserves_a_full_polling_failure_case(self):
        scenario = dict(macs=8, pairs=10, messages=240000, extra=12000,
                        fallback_sessions=12, fallback_minutes=120)
        waiting = estimate(**scenario, polling_minutes=0, stream_switches=10)
        self.assertTrue(waiting.within_reserve)
        self.assertEqual(waiting.workers, 16136)
        self.assertFalse(estimate(**scenario, polling_minutes=1440).within_reserve)
        self.assertFalse(estimate(**scenario, polling_minutes=0, stream_switches=20000).within_reserve)
        with self.assertRaises(ValueError):
            estimate(**scenario, polling_minutes=0, stream_switches=-1)

    def test_bad_inputs_cannot_reduce_the_estimate(self):
        for args in [(1, -1, 0, 0, 0), (1, 1, 1441, 0, 0), (1, 1, 0, -1, 0), (1, 1, 0, 0, 0, 71)]:
            with self.assertRaises(ValueError):
                estimate(*args)

    def test_long_idle_fallback_sessions_count_even_without_many_messages(self):
        empty = estimate(1, 1, 0, 0, 0)
        single = estimate(1, 1, 0, 0, 0, fallback_sessions=1, fallback_minutes=30)
        self.assertEqual(single.workers - empty.workers, 2)
        self.assertEqual(single.objects - empty.objects, 46)
        self.assertEqual(single.gb_seconds, 234)
        self.assertGreater(single.read_rows, empty.read_rows)
        self.assertFalse(estimate(1, 1, 0, 0, 0, fallback_sessions=48, fallback_minutes=1440).within_reserve)
        self.assertFalse(estimate(1, 1, 0, 0, 0, other_reads=4_000_000).within_reserve)
        self.assertTrue(estimate(0, 0, 0, 0, 0, other_seconds=81_250).within_reserve)
        self.assertFalse(estimate(0, 0, 0, 0, 0, other_seconds=81_251).within_reserve)
        for invalid in ({"other_seconds":-1}, {"other_reads":-1}, {"fallback_minutes":1},
                        {"fallback_sessions":1,"fallback_minutes":31}):
            with self.assertRaises(ValueError):
                estimate(1, 1, 0, 0, 0, **invalid)
