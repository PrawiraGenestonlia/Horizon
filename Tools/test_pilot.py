"""Only synthetic observations in private temporary files."""
import csv
from pathlib import Path
import tempfile
import unittest

import pilot


class PilotTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name) / "trial"
        pilot.init(self.folder)

    def rewrite(self, name, operation):
        path = self.folder / f"{name}.csv"
        with path.open(newline="") as source:
            rows = list(csv.reader(source))
        operation(rows)
        with path.open("w", newline="") as target:
            csv.writer(target).writerows(rows)

    def cohort(self):
        def first(rows):
            for row in rows[1:]:
                row[1:] = ["yes", "180", "5", "no", "no"]
            rows[1][2] = "miss"

        def cellular(rows):
            for i, row in enumerate(rows[1:]):
                row[1:] = ["C1", "H1", "no", "0", "no", "no", "direct", "30", "skip", "skip", "skip"]
                if i >= 95:
                    row[7:9] = ["unknown", "miss"]
            rows[1][1:] = ["C2", "H2", "yes", "24", "yes", "yes", "fallback", "29", "pass", "pass", "pass"]

        def week(rows):
            for i, row in enumerate(rows[1:]):
                row[1:] = ["3" if i < 5 else "2", "yes", "annual" if i < 3 else "neither", "0", "0"]

        for name, op in zip(pilot.SCHEMAS, [first, cellular, week]):
            self.rewrite(name, op)

    def test_templates_never_overwrite_or_imply_success(self):
        with self.assertRaises(FileExistsError):
            pilot.init(self.folder)
        report, met = pilot.summarize(self.folder)
        self.assertFalse(met)
        self.assertEqual(report.count("INCOMPLETE"), 5)
        self.assertIn("Pending evidence", report)

    def test_exact_thresholds_and_failed_attempts(self):
        self.cohort()
        report, met = pilot.summarize(self.folder)
        self.assertTrue(met)
        self.assertIn("Unknown within 30s 0/5", report)
        self.rewrite("cellular", lambda rows: rows[2].__setitem__(8, "30.001"))
        self.assertFalse(pilot.summarize(self.folder)[1])

    def test_missing_results_cannot_improve_the_score(self):
        self.cohort()
        self.rewrite("cellular", lambda rows: rows[-1].__setitem__(slice(1, None), [""] * 11))
        report, met = pilot.summarize(self.folder)
        self.assertFalse(met)
        self.assertIn("99/100 recorded · INCOMPLETE", report)

    def test_one_network_and_no_overnight_result(self):
        self.cohort()
        self.rewrite("cellular", lambda rows: rows[1].__setitem__(slice(1, 7), ["C1","H1","no","23","yes","yes"]))
        self.assertFalse(pilot.summarize(self.folder)[1])

    def test_monitor_does_not_claim_an_unlock(self):
        self.cohort()
        self.rewrite("cellular", lambda rows: rows[1].__setitem__(slice(9,12), ["unknown","skip","skip"]))
        report, met = pilot.summarize(self.folder)
        self.assertFalse(met)
        self.assertIn("Cellular Monitor · 100/100 recorded · MET", report)
        self.assertIn("Unattended desktop · 100/100 recorded · REVIEW", report)
        self.assertIn("Pending evidence", report)
        self.assertIn("Unlock · pass 0 · fail 0 · unknown 1", report)

    def test_sleeping_display_does_not_prove_console_unlock(self):
        self.cohort()
        def separate(rows):
            rows[1][9:] = ["skip", "skip", "skip"]
            rows[2][1:] = ["C1", "H1", "no", "24", "no", "yes", "direct", "12", "skip", "pass", "pass"]
            rows[3][1:] = ["C2", "H2", "no", "25", "no", "yes", "fallback", "22", "skip", "pass", "fail"]
            rows[4][1:] = ["C1", "H1", "no", "23", "no", "yes", "direct", "12", "skip", "pass", "pass"]
        self.rewrite("cellular", separate)
        report, met = pilot.summarize(self.folder)
        self.assertFalse(met)
        self.assertIn("24h unlocked, display off, Monitor in 30s + video + input confirmed 1/2", report)
        self.assertIn("24h locked, display off, Monitor in 30s + unlock + video + input confirmed 0/1", report)

    def test_store_needs_locked_privacy_and_both_overnight_control_routes(self):
        self.cohort()
        # The original successful unlock is a privacy failure in the Store edition.
        self.assertFalse(pilot.summarize(self.folder, store=True)[1])
        def configure(rows):
            rows[1][9:] = ["blocked"] * 3
            for i, route in enumerate(["direct", "fallback"], 2):
                rows[i][1:] = ["C1", "H1", "no", "25", "no", "yes", route, "15", "skip", "pass", "pass"]
        self.rewrite("cellular", configure)
        self.assertTrue(pilot.summarize(self.folder, store=True)[1])
        self.assertFalse(pilot.summarize(self.folder)[1])
        for row, field, value in [(1, 9, "skip"), (1, 10, "unknown"), (1, 11, "fail"),
                                  (3, 7, "direct"), (3, 11, "fail"), (3, 4, "23"), (3, 8, "31")]:
            self.rewrite("cellular", lambda rows: rows[row].__setitem__(field, value))
            with self.subTest(row=row, field=field):
                self.assertFalse(pilot.summarize(self.folder, store=True)[1])
            self.rewrite("cellular", configure)

    def test_disconnect_is_not_evidence_of_lock_protection(self):
        self.cohort()
        self.rewrite("cellular", lambda rows: rows[1].__setitem__(slice(8,12), ["miss"] + ["blocked"]*3))
        with self.assertRaisesRegex(ValueError, "fresh locked"):
            pilot.summarize(self.folder, store=True)

    def test_return_visits_and_price_must_overlap_with_value(self):
        self.cohort()
        self.rewrite("return", lambda rows: rows[3].__setitem__(2, "no"))
        self.assertFalse(pilot.summarize(self.folder)[1])

    def test_separate_overnight_attempts_cannot_combine_into_one_success(self):
        self.cohort()
        def split(rows):
            rows[2][1:] = rows[1][1:]
            rows[2][9:] = ["skip", "skip", "skip"]
            rows[1][8] = "miss"
            rows[-1][7:9] = ["direct", "10"]
        self.rewrite("cellular", split)
        report, met = pilot.summarize(self.folder)
        self.assertFalse(met)
        self.assertIn("Cellular Monitor · 100/100 recorded · MET", report)
        self.assertIn("Pending evidence", report)

    def test_overnight_skip_does_not_disappear_after_one_success(self):
        self.cohort()
        def skip(rows):
            rows[2][1:] = rows[1][1:]
            rows[2][9:] = ["skip", "skip", "skip"]
        self.rewrite("cellular", skip)
        report, met = pilot.summarize(self.folder)
        self.assertFalse(met)
        self.assertIn("confirmed 1/2", report)

    def test_second_carrier_has_to_succeed(self):
        self.cohort()
        def miss(rows):
            rows[1][1] = "C1"
            rows[-1][1] = "C2"
        self.rewrite("cellular", miss)
        self.assertFalse(pilot.summarize(self.folder)[1])

    def test_failed_overnight_control_and_alert_failures_block_full_trial(self):
        self.cohort()
        def second_attempt(rows):
            rows[2][1:] = rows[1][1:]
            rows[2][11] = "fail"
        self.rewrite("cellular", second_attempt)
        self.assertFalse(pilot.summarize(self.folder)[1])
        self.rewrite("cellular", lambda rows: rows[2].__setitem__(11, "pass"))
        for field in (4, 5):
            self.rewrite("return", lambda rows: rows[1].__setitem__(field, "1"))
            self.assertFalse(pilot.summarize(self.folder)[1])
            self.rewrite("return", lambda rows: rows[1].__setitem__(field, "0"))
            self.assertTrue(pilot.summarize(self.folder)[1])

    def test_identifiers_and_columns_are_fixed(self):
        self.rewrite("cellular", lambda rows: rows[1].__setitem__(0, "A002"))
        self.rewrite("return", lambda rows: rows.pop())
        self.rewrite("first-use", lambda rows: rows[0].append("contact"))
        for name in pilot.SCHEMAS:
            with self.assertRaises(ValueError):
                pilot.read(self.folder, name)

    def test_private_or_invalid_values_never_echo(self):
        self.cohort()
        for invalid in ["private text", "=1+1", "NaN", "1e5", "-1", ""]:
            self.rewrite("first-use", lambda rows: rows[2].__setitem__(2, invalid))
            with self.assertRaisesRegex(ValueError, "monitor_seconds") as error:
                pilot.summarize(self.folder)
            if invalid:
                self.assertNotIn(invalid, str(error.exception))

    def test_inconsistent_desktop_evidence_and_trust_errors(self):
        self.cohort()
        self.rewrite("first-use", lambda rows: rows[1].__setitem__(4, "yes"))
        self.assertFalse(pilot.summarize(self.folder)[1])
        self.rewrite("cellular", lambda rows: rows[1].__setitem__(10, "unknown"))
        with self.assertRaisesRegex(ValueError, "desktop"):
            pilot.summarize(self.folder)


if __name__ == "__main__":
    unittest.main()
