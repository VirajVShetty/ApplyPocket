#!/bin/bash
# Build a standard macOS "drag to Applications" disk image from dist/Apply Pocket.app.
#   bash Tools/make_dmg.sh [output.dmg]
# Uses dmgbuild (pip install dmgbuild) for the Finder layout and background.
# Without dmgbuild it falls back to a plain hdiutil image that still contains
# the app and an Applications shortcut.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/Apply Pocket.app"
OUT="${1:-$ROOT/dist/Apply-Pocket.dmg}"
VOLUME="Apply Pocket"
[[ -d "$APP" ]] || { echo "Build the app first: bash build.sh" >&2; exit 1; }
/usr/bin/codesign --verify --deep --strict "$APP"
mkdir -p "$(dirname "$OUT")"; rm -f "$OUT"

# Combine 1x/2x backgrounds into one HiDPI TIFF so Finder stays sharp on Retina.
TIFF="$(mktemp -d)/dmg-background.tiff"
/usr/bin/tiffutil -cathidpicheck "$ROOT/Assets/dmg-background.png" "$ROOT/Assets/dmg-background@2x.png" -out "$TIFF" >/dev/null

DMGBUILD="${DMGBUILD:-$(command -v dmgbuild || true)}"
if [[ -n "$DMGBUILD" ]]; then
  "$DMGBUILD" -s "$ROOT/Tools/dmg_settings.py" -D app="$APP" -D background="$TIFF" "$VOLUME" "$OUT"
else
  echo "dmgbuild not found; building a plain drag-to-Applications image." >&2
  STAGE="$(mktemp -d)"
  /usr/bin/ditto "$APP" "$STAGE/Apply Pocket.app"
  ln -s /Applications "$STAGE/Applications"
  /usr/bin/hdiutil create -volname "$VOLUME" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$OUT" >/dev/null
  rm -rf "$STAGE"
fi
/usr/bin/hdiutil verify "$OUT" >/dev/null
echo "Built $OUT"
/usr/bin/shasum -a 256 "$OUT"
