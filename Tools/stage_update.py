"""Offline validation of historical update fixtures. No Mac distribution entry point."""
import base64
from pathlib import Path
from urllib.parse import urljoin, urlsplit
import xml.etree.ElementTree as ET

import updater

NS = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", NS)


def create_feed(folder, info, archive, sign):
    """Only a full app ZIP is eligible. Bind the signed feed to its app."""
    build = info["CFBundleVersion"]
    feed_url = info["SUFeedURL"]
    feed = folder / Path(urlsplit(feed_url).path).name
    signature = sign("-p", archive).strip()
    if len(base64.b64decode(signature, validate=True)) != 64:
        raise ValueError("Unexpected archive signature")
    sign("--verify", archive, signature)
    rss = ET.Element("rss", version="2.0")
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "Horizon updates"
    ET.SubElement(channel, ET.QName(NS, "bundleIdentifier")).text = info["CFBundleIdentifier"]
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = "Horizon " + info["CFBundleShortVersionString"]
    for tag, field in (("version", "CFBundleVersion"), ("shortVersionString", "CFBundleShortVersionString"),
                       ("minimumSystemVersion", "LSMinimumSystemVersion")):
        ET.SubElement(item, ET.QName(NS, tag)).text = info[field]
    if archive.name != f"Horizon-{build}.zip":
        raise ValueError("Use an immutable, build-specific update name")
    ET.SubElement(item, "enclosure", {
        "url": urljoin(feed_url, archive.name), "length": str(archive.stat().st_size),
        "type": "application/octet-stream", ET.QName(NS, "edSignature"): signature,
    })
    ET.indent(rss)
    ET.ElementTree(rss).write(feed, encoding="utf-8", xml_declaration=True)
    sign("-p", feed)
    sign("--verify", feed)
    return feed


def distribution_channel(info, values):
    channel = info.get("HorizonUpdateChannel")
    if channel not in ("server", "standard"):
        raise SystemExit("Missing or unrecognized update channel.")
    expected = updater.configuration(values, server=channel == "server")
    if any(info.get(k) != v for k, v in expected.items()):
        raise SystemExit("This build does not match the selected release feed and signing settings.")
    return channel


if __name__ == "__main__":
    raise SystemExit("Direct Mac updates are retired. Archive HorizonStore in Xcode and use App Store Connect.")
