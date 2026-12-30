"""Reject common private deployment material in public files, without reporting its contents."""
from pathlib import Path


MARKERS = (
    b"-----BEGIN PRIVATE KEY-----", b"-----BEGIN EC PRIVATE KEY-----",
    b"-----BEGIN RSA PRIVATE KEY-----", b"-----BEGIN DSA PRIVATE KEY-----",
    b"-----BEGIN ENCRYPTED PRIVATE KEY-----", b"-----BEGIN OPENSSH PRIVATE KEY-----",
    b"APNS_PRIVATE_KEY", b"STORE_IAP_KEY", b"CLOUDFLARE_API_TOKEN=", b"/Users/",
)


def check_public_file(path: Path):
    """Check even renamed resources. Preserve enough bytes to catch a marker split across reads."""
    if not path.is_file() or path.is_symlink():
        raise ValueError("Use only regular files in the release package.")
    overlap = max(map(len, MARKERS)) - 1
    tail = b""
    with path.open("rb") as source:
        while block := source.read(256 * 1024):
            data = tail + block
            if any(marker in data for marker in MARKERS):
                raise ValueError("Review possible private data in the release package.")
            tail = data[-overlap:]
