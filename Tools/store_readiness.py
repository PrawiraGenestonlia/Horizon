#!/usr/bin/env python3
"""Read-only public checks for Horizon. No credentials, cookies or redirects."""
from datetime import datetime, timezone
from http.client import HTTPSConnection, HTTPException
import json
from pathlib import Path


HOST = "horizon.x-dream.tech"
ROUTES = {"/membership": "Production", "/membership/sandbox": "Sandbox"}
PAGES = {"/": "index.html", "/privacy": "privacy.html", "/help": "help.html", "/downloads": "downloads.html"}
LIMIT = 256 * 1024
SITE = Path(__file__).resolve().parents[1] / ".build" / "beta-site"


def probe(path, connect=HTTPSConnection):
    page = path in PAGES
    if not page and path not in ROUTES:
        raise ValueError("Unsupported path.")
    conn = connect(HOST, timeout=8)
    try:
        conn.request("GET" if page else "HEAD", path, headers={"Cache-Control": "no-cache", "Accept-Encoding": "identity"})
        result = conn.getresponse()
        # Never include headers, customer data or server error strings in a report.
        cache = {v.strip().lower() for header in result.headers.get_all("Cache-Control", [])
                 for v in header.split(",")}
        if page:
            same = (result.status == 200 and result.headers.get_content_type() == "text/html"
                    and (SITE / PAGES[path]).is_file() and result.read(LIMIT + 1) == (SITE / PAGES[path]).read_bytes()
                    and (SITE / PAGES[path]).stat().st_size <= LIMIT)
            policy = result.headers.get_all("Content-Security-Policy", [])
            protected = any("default-src 'none'" in [d.strip().lower() for d in line.split(";")]
                            and not any(d.strip().lower().startswith("script-src") for d in line.split(";"))
                            for line in policy)
            return {"http": result.status, "matchesStagedPage": same, "noTransform": "no-transform" in cache,
                    "scriptsBlocked": protected, "pass": same and "no-transform" in cache and protected}
        markers = result.headers.get_all("X-HZ-Store", [])
        matches = markers == [ROUTES[path]]
        private = "no-store" in cache
        return {"http": result.status, "expectedEnvironment": ROUTES[path], "environmentMatched": matches,
                "noStore": private, "noMarker": not markers,
                "pass": result.status == 204 and matches and private}
    except (OSError, HTTPException):
        return {"http": None, "pass": False}
    finally:
        conn.close()


def check(inspect=probe):
    results = {path: inspect(path) for path in [*ROUTES, *PAGES]}
    return {"checkedAt": datetime.now(timezone.utc).isoformat(timespec="seconds"), "host": HOST,
            "checks": results, "publicChecksPassed": all(row["pass"] for row in results.values()),
            "boundary": "These checks cannot prove Apple verification, delivery, capacity or purchase eligibility."}


if __name__ == "__main__":
    report = check()
    print(json.dumps(report, indent=2))
    raise SystemExit(0 if report["publicChecksPassed"] else 1)
