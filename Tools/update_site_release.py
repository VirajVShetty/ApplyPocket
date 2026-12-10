"""Refresh version, size and SHA-256 shown on docs/ from build.sh and docs/downloads/Apply-Pocket.dmg."""
from pathlib import Path
import hashlib
import re

ROOT = Path(__file__).resolve().parents[1]
DOCS = ROOT / "docs"
DMG = DOCS / "downloads" / "Apply-Pocket.dmg"


def release_version():
    build = (ROOT / "build.sh").read_text()
    version = re.search(r"CFBundleShortVersionString string ([0-9.]+)'", build).group(1)
    number = re.search(r"CFBundleVersion string ([0-9]+)'", build).group(1)
    return version, number


def main():
    version, number = release_version()
    data = DMG.read_bytes()
    sha = hashlib.sha256(data).hexdigest()
    size = f"{len(data) / 1_000_000:.1f} MB"
    index = DOCS / "index.html"
    text = index.read_text()
    text, n1 = re.subn(r"Version [0-9.]+ \([0-9]+\) · Apple Silicon · macOS 13 or later · [0-9.]+ MB",
                       f"Version {version} ({number}) · Apple Silicon · macOS 13 or later · {size}", text)
    text, n2 = re.subn(r"SHA-256 <code>[0-9a-f]{64}</code>", f"SHA-256 <code>{sha}</code>", text)
    text, n3 = re.subn(r"Apple Silicon · [0-9.]+ MB disk image", f"Apple Silicon · {size} disk image", text)
    if (n1, n2, n3) != (1, 1, 1):
        raise SystemExit(f"Could not update release details in docs/index.html: {(n1, n2, n3)}")
    index.write_text(text)
    privacy = DOCS / "privacy.html"
    ptext = re.sub(r"[0-9]+\.[0-9]+\.[0-9]+ \([0-9]+\) (app|release)", rf"{version} ({number}) \1", privacy.read_text())
    privacy.write_text(ptext)
    print(f"docs updated: {version} ({number}), {size}, sha256 {sha}")


if __name__ == "__main__":
    main()
