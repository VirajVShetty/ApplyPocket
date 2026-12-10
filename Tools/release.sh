#!/bin/bash
# Release: build + test the app, make the DMG, publish it to docs/downloads, refresh the site's version/size/checksum.
#   bash Tools/release.sh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
bash build.sh
bash Tools/make_dmg.sh "$ROOT/dist/Apply-Pocket.dmg"
mkdir -p docs/downloads
cp "dist/Apply-Pocket.dmg" "docs/downloads/Apply-Pocket.dmg"
python3 Tools/update_site_release.py
python3 Tests/test_site.py
if command -v node >/dev/null; then node Tests/website_github_links.test.js; fi
echo "Release ready: commit docs/downloads/Apply-Pocket.dmg and docs/index.html, then push."
