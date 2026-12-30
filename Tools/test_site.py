from pathlib import Path
import tempfile
import unittest
from importlib.util import module_from_spec, spec_from_file_location

# Avoid the Python standard library module of the same name.
spec = spec_from_file_location("horizon_site", Path(__file__).with_name("site.py"))
site = module_from_spec(spec)
spec.loader.exec_module(site)


class SupportChecks(unittest.TestCase):
    def test_public_pages_disallow_edge_modification_and_scripts(self):
        self.assertIn("\n  Cache-Control: public, no-transform, max-age=600\n", site.headers)
        self.assertIn("Content-Security-Policy: default-src 'none';", site.headers)
        self.assertNotIn("script-src", site.headers)

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.stage = Path(directory.name)
        self.index = self.stage / "index.html"
        (self.stage / "help.html").write_text('<section id="contact"></section>')

    def test_same_page_and_cross_page_navigation(self):
        self.index.write_text("""<a href='/help#contact'>Get help</a>
            <a href="#top" id="top">Back</a>""")
        site.check_links(self.stage)

    def test_broken_or_unapproved_links_are_blocked(self):
        for target in ("#lost", "/help#missing", "/missing", "../../other", "//other.invalid",
                       "https://github.com/PrawiraGenestonlia/Horizon/unreviewed", "file:///tmp/page"):
            self.index.write_text(f'<a href="{target}">Contact</a>')
            with self.subTest(target=target), self.assertRaises(ValueError):
                site.check_links(self.stage)

    def test_ambiguous_navigation_and_external_images_are_blocked(self):
        for markup in ('<p id="a"></p><p id="a"></p>', '<img src="https://support.apple.com/en-us/118428">'):
            self.index.write_text(markup)
            with self.assertRaises(ValueError):
                site.check_links(self.stage)

    def test_static_site_excludes_hidden_actions_and_private_files(self):
        (self.stage / "_headers").write_text("test")
        for markup in ('<meta http-equiv="refresh" content="1">', '<script></script>',
                       '<a ping="x" href="#top" id="top">Home</a>', '<a href="_headers">file</a>',
                       '<img src="help.html" alt="Mac">', '<div onclick="hidden()"></div>', '<input type="email">',
                       '<img src="x.png" srcset="other.png 2x" alt="">', '<object data="x"></object>'):
            self.index.write_text(markup)
            with self.subTest(markup=markup), self.assertRaises(ValueError):
                site.check_links(self.stage)

    def test_reject_linked_or_disguised_assets(self):
        source = self.stage / "test.png"
        link = self.stage / "link.png"
        link.symlink_to(source)
        source.write_text("private")
        for item in (source, link):
            with self.assertRaises(ValueError):
                site.stage_image(item, self.stage / "new.png")
        self.assertFalse((self.stage / "new.png").exists())

    def test_release_images_keep_pixels_without_text_or_device_metadata(self):
        from binascii import crc32

        def chunk(tag, value):
            return len(value).to_bytes(4, "big") + tag + value + crc32(tag + value).to_bytes(4, "big")

        raw = (site.marketing / "iphone.png").read_bytes()
        src = self.stage / "copy.png"
        out = self.stage / "release.png"
        src.write_bytes(raw[:33] + chunk(b"tEXt", b"Author\x00TESTPRIVATE") + raw[33:])
        site.stage_image(src, out)
        clean = out.read_bytes()
        self.assertIn(b"TESTPRIVATE", src.read_bytes())
        self.assertNotIn(b"TESTPRIVATE", clean)
        self.assertIn(clean[clean.index(b"IDAT"):-12], raw)
        site.stage_image(out, self.stage / "again.png")
        self.assertEqual((self.stage / "again.png").read_bytes(), clean)
        for bad in (raw + b"extra", raw[:-2], raw[:33] + b"\x00" * 12 + raw[33:]):
            src.write_bytes(bad)
            with self.assertRaises(ValueError):
                site.stage_image(src, self.stage / "denied.png")

    def test_every_help_shortcut_has_a_matching_section_and_public_terms(self):
        page = site.Links()
        text = (site.marketing / "help.html").read_text()
        page.feed(text)
        for topic in ("pair", "desktop", "alerts", "trouble", "lost", "billing", "updates", "contact"):
            self.assertIn(topic, page.ids)
            self.assertIn(("href", "#" + topic), page.links)
        for term in ("$4.99", "$49.99", "14-day", "free", "renew automatically", "/privacy", "stdeula/"):
            self.assertIn(term, text)


if __name__ == "__main__":
    unittest.main()
