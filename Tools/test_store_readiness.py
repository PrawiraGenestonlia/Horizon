from email.message import Message
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch

import store_readiness as live


class StoreReadiness(unittest.TestCase):
    def endpoint(self, code=204, environments=("Sandbox",), cache="no-store"):
        factory = Mock()
        connection = factory.return_value
        response = connection.getresponse.return_value
        response.status = code
        response.headers = Message()
        response.headers["Cache-Control"] = cache
        for name in environments:
            response.headers["X-HZ-Store"] = name
        result = live.probe("/membership/sandbox", factory)
        connection.request.assert_called_once_with("HEAD", "/membership/sandbox",
            headers={"Cache-Control": "no-cache", "Accept-Encoding": "identity"})
        response.read.assert_not_called()
        connection.close.assert_called_once()
        return result["pass"]

    def test_exact_uncached_response_only(self):
        self.assertTrue(self.endpoint())
        self.assertFalse(self.endpoint(cache="public"))
        for status in (200, 302, 307, 404, 429, 503):
            self.assertFalse(self.endpoint(status))
        for wrong in [(), ("Production",), ("Sandbox", "Sandbox"), ("Sandbox", "Production")]:
            self.assertFalse(self.endpoint(environments=wrong))

    def test_one_missing_environment_blocks_report(self):
        result = live.check(lambda p: {"pass": p != "/membership"})
        self.assertFalse(result["publicChecksPassed"])
        self.assertEqual(len(result["checks"]), 6)
        self.assertTrue(live.check(lambda _: {"pass": True})["publicChecksPassed"])

    def test_site_mismatch_and_error_data_stay_private(self):
        factory = Mock()
        response = factory.return_value.getresponse.return_value
        response.headers = Message()
        response.headers["Content-Type"] = "text/html; charset=utf-8"
        response.status = 200
        with TemporaryDirectory() as work, patch.object(live, "SITE", Path(work)):
            (Path(work) / "privacy.html").write_bytes(b"new policy")
            response.read.return_value = b"old policy"
            self.assertFalse(live.probe("/privacy", factory)["pass"])
            response.read.assert_called_once_with(live.LIMIT + 1)
            response.read.return_value = b"new policy"
            self.assertFalse(live.probe("/privacy", factory)["pass"])
            response.headers["Cache-Control"] = "public, no-transform, max-age=600"
            self.assertFalse(live.probe("/privacy", factory)["pass"])
            response.headers["Content-Security-Policy"] = "default-src 'none'; script-src 'self'"
            self.assertFalse(live.probe("/privacy", factory)["pass"])
            response.headers.replace_header("Content-Security-Policy", "default-src 'none'; style-src 'unsafe-inline'")
            self.assertTrue(live.probe("/privacy", factory)["pass"])
        factory.return_value.getresponse.side_effect = TimeoutError("sensitive")
        result = live.probe("/membership", factory)
        self.assertFalse(result["pass"])
        self.assertNotIn("sensitive", json.dumps(result))
        with self.assertRaises(ValueError):
            live.probe("/alert", factory)
