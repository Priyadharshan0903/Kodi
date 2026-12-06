"""Dependency-free checks for the exact directory published by GitHub Pages."""

from html.parser import HTMLParser
from pathlib import Path
import json
import re
import struct
import unittest
from urllib.parse import unquote, urlsplit


ROOT = Path(__file__).resolve().parents[1] / "website"


class Page(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.ids = []
        self.references = []
        self.images = []
        self.headings = []
        self.controls = []

    def handle_starttag(self, tag, pairs):
        attrs = dict(pairs)
        if "id" in attrs:
            self.ids.append(attrs["id"])
        for field in ("href", "src"):
            if field in attrs:
                self.references.append(attrs[field])
        if "aria-controls" in attrs:
            self.controls.extend(attrs["aria-controls"].split())
        if tag == "img":
            self.images.append(attrs)
        if tag == "h1":
            self.headings.append(tag)


class WebsiteChecks(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.page = Page()
        cls.page.feed((ROOT / "index.html").read_text())

    def test_links_and_assets_work_under_repository_base_path(self):
        refs = list(self.page.references)
        refs += re.findall(r"url\(['\"]?([^)'\"]+)", (ROOT / "style.css").read_text())
        for ref in refs:
            with self.subTest(ref=ref):
                parts = urlsplit(ref)
                if parts.scheme or parts.netloc:
                    continue
                self.assertFalse(parts.path.startswith("/"), "Root-relative links break /Kodi/ hosting")
                if parts.path:
                    asset = (ROOT / unquote(parts.path)).resolve()
                    self.assertTrue(asset.is_relative_to(ROOT.resolve()))
                    self.assertTrue(asset.is_file(), f"Missing asset: {ref}")
                elif parts.fragment:
                    self.assertIn(parts.fragment, self.page.ids)

    def test_unique_ids_and_valid_control_targets(self):
        self.assertEqual(len(self.page.ids), len(set(self.page.ids)))
        self.assertEqual(len(self.page.headings), 1)
        for target in self.page.controls:
            self.assertIn(target, self.page.ids)

    def test_images_have_alternatives_and_dimensions(self):
        self.assertGreaterEqual(len(self.page.images), 4)
        for image in self.page.images:
            with self.subTest(image=image.get("src")):
                self.assertIn("alt", image)
                self.assertGreater(int(image["width"]), 0)
                self.assertGreater(int(image["height"]), 0)

    def test_publish_directory_contains_only_public_site_assets(self):
        allowed_extensions = {".html", ".css", ".js", ".png", ".svg", ".ttf", ".txt", ".jpg"}
        total = 0
        for path in ROOT.rglob("*"):
            self.assertFalse(path.is_symlink(), f"Do not publish symlinks: {path}")
            if not path.is_file():
                continue
            self.assertTrue(path.name == ".nojekyll" or path.suffix in allowed_extensions, path)
            self.assertFalse(path.name.startswith(".env"))
            total += path.stat().st_size
        self.assertLess(total, 2_000_000, "Keep the whole static site under 2 MB")

    def test_share_image_exists_at_declared_size(self):
        content = (ROOT / "assets/social.png").read_bytes()
        self.assertEqual(content[:8], b"\x89PNG\r\n\x1a\n")
        self.assertEqual(struct.unpack(">II", content[16:24]), (1200, 630))

    def test_test_dependencies_use_public_download_urls(self):
        lock = json.loads((ROOT.parent / "Tests/Website/package-lock.json").read_text())
        for name, package in lock["packages"].items():
            if not name:
                continue
            with self.subTest(package=name):
                url = urlsplit(package["resolved"])
                self.assertEqual(url.scheme, "https")
                self.assertEqual(url.hostname, "registry.npmjs.org")


if __name__ == "__main__":
    unittest.main(verbosity=2)
