import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import enrollment


class Enrollments(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.output = self.root / "approved.json"
        self.start = 10
        self.end = self.start + 14 * 86400

    def request(self, suffix, **changes):
        record = {"v": 1, "from": self.start, "until": self.end, "enabled": True,
                  "wait": True, "bridge": True, "alert": False}
        record.update(changes)
        path = self.root / (suffix + ".json")
        path.write_text(json.dumps([{"key": "host-v1:" + suffix * 64,
                                     "value": json.dumps(record), "expiration": record["until"]}]))
        return path

    def test_scopes_expiry_and_duplicates(self):
        standard, alerts = self.request("a"), self.request("b", alert=True)
        for batch in ([standard, alerts], [standard, standard], [self.request("c", wait=1)],
                      [self.request("d", until=self.end+1)], [self.request("e", unexpected=True)]):
            with self.assertRaises(ValueError):
                enrollment.requests(batch, self.start, False)
        rows = enrollment.requests([standard, alerts], self.start, True)
        self.assertEqual([json.loads(row["value"])["alert"] for row in rows], [False, True])
        with self.assertRaises(ValueError):
            enrollment.requests([standard], self.end, True)

    def test_owner_only_output_cannot_overwrite_or_follow_a_link(self):
        rows = enrollment.requests([self.request("a")], self.start, False)
        enrollment.write_batch(self.output, rows)
        self.assertEqual(self.output.stat().st_mode & 0o077, 0)
        with self.assertRaises(FileExistsError):
            enrollment.write_batch(self.output, [])
        link = self.root / "invalid.json"
        link.symlink_to(self.output)
        with self.assertRaises(ValueError):
            enrollment.requests([link], self.start, False)
        with patch.object(enrollment, "ROOT", self.root), self.assertRaises(ValueError):
            enrollment.write_batch(self.root / "output.json", rows)

    def test_outage_and_traffic_have_real_cost(self):
        self.assertEqual(enrollment.budget(1, 0, 21, 3), 297)
        self.assertEqual(enrollment.budget(1, 0, 21, 3, 1), 2045)
        with self.assertRaises(ValueError):
            enrollment.budget(1, 0, 0, 0, 2)
        self.assertGreater(enrollment.budget(4, 1440, 0, 0), enrollment.DAILY)
        self.assertGreater(enrollment.budget(10, 0, 2400000, 0), enrollment.DAILY)
        with self.assertRaises(ValueError):
            enrollment.budget(10, -1, 0, 0)


if __name__ == "__main__":
    unittest.main()
