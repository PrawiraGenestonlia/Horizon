"""Assemble just the public beta assets. Never serve the repo or build directory."""
from html.parser import HTMLParser
from binascii import crc32
from pathlib import Path
import re
import tempfile
import os

from public_payload import check_public_file

root = Path(__file__).resolve().parents[1]
marketing = root / "Marketing"
out = root / ".build" / "beta-site"
policy = root / "Services" / "Discovery" / "privacy.mjs"
headers = """/*
  Cache-Control: public, no-transform, max-age=600
  Referrer-Policy: no-referrer
  Permissions-Policy: camera=(), microphone=(), geolocation=(), payment=()
  X-Content-Type-Options: nosniff
  X-Frame-Options: DENY
  Content-Security-Policy: default-src 'none'; img-src 'self'; style-src 'unsafe-inline'; base-uri 'none'; frame-ancestors 'none'; form-action 'none'
"""


class Links(HTMLParser):
    def __init__(self):
        super().__init__()
        self.ids = set()
        self.links = []

    def handle_starttag(self, tag, attrs):
        # The product tour uses CSS radio groups. They accept no contact data.
        if tag == "input" and (dict(attrs).get("type") != "radio"
                              or dict(attrs).get("name") not in {"mode", "sample"}):
            raise ValueError("Unexpected input in a static page.")
        if tag in {"script", "iframe", "base", "object", "embed", "form", "video", "audio", "textarea"}:
            raise ValueError("Active or embedded content in a static page.")
        if tag == "meta" and (dict(attrs).get("http-equiv") or "").casefold() not in {"", "content-security-policy"}:
            raise ValueError("Unexpected page redirect or header.")
        if tag == "img" and not {"src", "alt"} <= set(dict(attrs)):
            raise ValueError("Every screenshot needs a source and an accessible description.")
        for field, value in attrs:
            if field.startswith("on") or field in {"ping", "srcset", "action", "formaction", "download", "srcdoc"}:
                raise ValueError("Unexpected action or network destination.")
            if field == "id":
                if not value or value in self.ids:
                    raise ValueError("Missing or duplicated page anchor.")
                self.ids.add(value)
            if field in ("src", "href"):
                self.links.append((field, value or ""))


def check_links(stage):
    public_links = {
        "https://support.apple.com/en-us/118428", "https://support.apple.com/en-us/118223",
        "https://support.apple.com/guide/app-store/change-app-store-settings-mchlp2257/mac",
        "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/",
        "https://github.com/PrawiraGenestonlia/Horizon/issues",
        "https://github.com/PrawiraGenestonlia/Horizon/security/advisories/new",
        "https://www.cloudflare.com/privacypolicy/",
    }
    pages = {}
    for file in stage.glob("*.html"):
        page = Links()
        page.feed(file.read_text())
        page.close()
        pages[file.name] = page
    for name, page in pages.items():
        for field, url in page.links:
            if field == "href" and url in public_links:
                continue
            if field == "src" and not re.fullmatch(r"[a-z0-9-]+\.png", url):
                raise ValueError(f"Unexpected image source in {name}")
            target, separator, anchor = url.partition("#")
            if target == "/":
                target = "index.html"
            elif target.startswith("/"):
                target = target[1:] + ".html"
            elif not target:
                target = name
            if (not url or Path(target).name != target or not (stage / target).is_file()
                    or (stage / target).is_symlink() or Path(target).suffix not in {".html", ".png"}
                    or (separator and (target not in pages or anchor not in pages[target].ids))):
                raise ValueError(f"Broken or unexpected link in {name}")


def stage_image(path, target):
    if path.is_symlink() or not path.is_file():
        raise ValueError("Use only local, reviewed images.")
    # Publish only image data, transparency and colour information. Screenshots
    # may carry device or local identifiers in EXIF and free-text chunks.
    data = path.read_bytes()
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise ValueError("Invalid website image.")
    payload = bytearray(data[:8])
    offset, pixels = 8, False
    keep = {b"IHDR", b"PLTE", b"IDAT", b"IEND", b"tRNS", b"sRGB", b"cICP",
            b"iCCP", b"cHRM", b"gAMA", b"pHYs"}
    while offset + 12 <= len(data):
        length = int.from_bytes(data[offset:offset + 4], "big")
        end = offset + 12 + length
        tag = data[offset + 4:offset + 8]
        if (end > len(data) or crc32(data[offset + 4:end - 4]) != int.from_bytes(data[end - 4:end], "big")
                or (offset == 8) != (tag == b"IHDR") or (tag == b"IHDR" and length != 13)
                or (tag not in keep and tag[:1].isupper())):
            raise ValueError("Invalid website image.")
        if tag in keep:
            payload.extend(data[offset:end])
        if tag == b"IDAT" and length:
            pixels = True
        if tag == b"IEND":
            if pixels and end == len(data) and length == 0:
                target.write_bytes(payload)
                return
            break
        offset = end
    raise ValueError("Incomplete website image or unexpected trailing data.")


def build():
    out.parent.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=out.parent) as tmp:
        stage = Path(tmp) / "site"
        stage.mkdir()
        for name in ("dashboard", "dashboard-narrow", "paired", "reading", "iphone"):
            stage_image(marketing / f"{name}.png", stage / f"{name}.png")
        stage_image(root / "Artwork/Horizon.iconset/icon_128x128@2x.png", stage / "icon.png")
        for name in ("index", "downloads", "help", "privacy"):
            if name == "privacy":
                page = policy.read_text().split("`")[1].replace("<main>",'<main><a href="/">Horizon</a> · <a href="/help">Help</a>')
            else:
                page = (marketing / f"{name}.html").read_text()
            page = re.sub(r"\.\./Artwork/Horizon.iconset/icon_128x128(@2x)?\.png", "icon.png", page)
            if re.search(r'<script|<iframe|<form|\.dmg|\.ipa|\.pkg|/Users/|workers\.dev|file:|\.\./', page, re.I):
                raise ValueError(f"Unexpected content in {name}")
            (stage / f"{name}.html").write_text(page)
        (stage / "_headers").write_text(headers)
        check_links(stage)
        for file in stage.iterdir():
            check_public_file(file)
        if out.exists():
            os.replace(out, Path(tmp) / "old")
        os.replace(stage, out)
    print(f"Staged {len(list(out.iterdir()))} allowlisted beta files in .build/beta-site")

if __name__ == "__main__":
    build()
