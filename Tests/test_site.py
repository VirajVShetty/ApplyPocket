"""Static checks for the GitHub Pages site in docs/ (run: python3 Tests/test_site.py)."""
from html.parser import HTMLParser
from pathlib import Path
import hashlib
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
DMG = DOCS / "downloads" / "Apply-Pocket.dmg"


class Document(HTMLParser):
    def __init__(self, text):
        super().__init__()
        self.links, self.ids, self.scripts = [], set(), []
        self.feed(text)

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if "id" in a:
            self.ids.add(a["id"])
        for key in ("src", "href"):
            if key in a and a[key] is not None:
                self.links.append(a[key])
        if tag == "script":
            self.scripts.append(a.get("src", ""))


def build_version():
    build = (ROOT / "build.sh").read_text()
    return (re.search(r"CFBundleShortVersionString string ([0-9.]+)'", build).group(1),
            re.search(r"CFBundleVersion string ([0-9]+)'", build).group(1))


class SiteTests(unittest.TestCase):
    pages = ["index.html", "privacy.html"]

    def test_pages_ready_for_github_pages(self):
        self.assertTrue((DOCS / ".nojekyll").exists(), "docs/.nojekyll keeps GitHub Pages from running Jekyll")
        for page in self.pages:
            self.assertTrue((DOCS / page).exists())

    def test_local_links_and_anchors_resolve(self):
        for page in self.pages:
            doc = Document((DOCS / page).read_text())
            for link in doc.links:
                if link.startswith(("http://", "https://", "mailto:")):
                    continue
                target, _, anchor = link.partition("#")
                if target:
                    self.assertTrue((DOCS / target).exists(), f"{page}: missing {target}")
                if anchor and (not target or target == page):
                    self.assertIn(anchor, doc.ids, f"{page}: missing #{anchor}")

    def test_download_is_a_real_disk_image_matching_the_page(self):
        data = DMG.read_bytes()
        self.assertEqual(data[-512:-508], b"koly", "Apply-Pocket.dmg is a UDIF disk image")
        text = (DOCS / "index.html").read_text()
        self.assertIn('href="downloads/Apply-Pocket.dmg" download', text)
        self.assertIn(hashlib.sha256(data).hexdigest(), text, "published checksum matches the download")
        version, number = build_version()
        self.assertIn(f"Version {version} ({number})", text)
        self.assertLess(len(data), 95 * 1024 * 1024, "stays under GitHub's 100 MB file limit")

    def test_open_source_and_install_guidance(self):
        text = (DOCS / "index.html").read_text()
        for phrase in ("MIT License", "data-github-link", "Drag it to Applications", "Open Anyway",
                       "not notarized", "Apple Silicon", "com.apple.quarantine"):
            self.assertIn(phrase, text)
        self.assertNotIn(".zip", text)

    def test_no_remote_scripts_or_trackers(self):
        for page in self.pages:
            text = (DOCS / page).read_text()
            doc = Document(text)
            self.assertTrue(all(src and not src.startswith(("http:", "https:", "//")) for src in doc.scripts))
            for tracker in ("googletagmanager", "google-analytics", "plausible", "segment.com", "hotjar"):
                self.assertNotIn(tracker, text)

    def test_privacy_claims_stay_accurate(self):
        text = (DOCS / "index.html").read_text() + (DOCS / "privacy.html").read_text()
        self.assertIn("highlight", text)
        self.assertNotIn("explicitly select or copy; it does not choose", text)


if __name__ == "__main__":
    unittest.main(verbosity=2)
