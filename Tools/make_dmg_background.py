"""Render the drag-to-Applications DMG background (1x and 2x) into Assets/.

Requires Pillow. The generated PNGs are committed, so building a DMG does not
need Pillow; rerun this only when changing the artwork.
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
WIDTH, HEIGHT = 660, 420
APP_X, APPS_X, ICON_Y = 180, 480, 196  # keep in sync with Tools/dmg_settings.py

SURFACE = (247, 252, 248)
INK = (6, 57, 28)
MUTED = (92, 112, 100)
GREEN = (8, 123, 50)


def font(size, scale):
    for path in ("/System/Library/Fonts/SFNS.ttf", "/System/Library/Fonts/Helvetica.ttc"):
        try:
            return ImageFont.truetype(path, size * scale)
        except OSError:
            continue
    return ImageFont.load_default()


def render(scale):
    w, h = WIDTH * scale, HEIGHT * scale
    image = Image.new("RGB", (w, h), SURFACE)
    draw = ImageDraw.Draw(image)
    # Soft hairline frame and a subtle top band, like a native sheet.
    draw.rectangle([0, 0, w, 72 * scale], fill=(234, 251, 239))
    draw.line([0, 72 * scale, w, 72 * scale], fill=(214, 232, 220), width=scale)
    title = font(20, scale)
    body = font(13, scale)
    draw.text((w // 2, 30 * scale), "Install Apply Pocket", font=title, fill=INK, anchor="mm")
    draw.text((w // 2, 54 * scale), "Drag the app onto the Applications folder", font=body, fill=MUTED, anchor="mm")
    # Arrow between the two icon slots.
    y = ICON_Y * scale
    start, end = (APP_X + 78) * scale, (APPS_X - 78) * scale
    dash, gap = 7 * scale, 6 * scale
    x = start
    while x < end - 14 * scale:
        draw.line([x, y, min(x + dash, end - 14 * scale), y], fill=GREEN, width=3 * scale)
        x += dash + gap
    draw.polygon([(end, y), (end - 16 * scale, y - 9 * scale), (end - 16 * scale, y + 9 * scale)], fill=GREEN)
    foot = font(11, scale)
    draw.text((w // 2, (HEIGHT - 34) * scale), "First launch: if macOS blocks it, open System Settings → Privacy & Security → Open Anyway.",
              font=foot, fill=MUTED, anchor="mm")
    draw.text((w // 2, (HEIGHT - 16) * scale), "Open source · MIT License", font=foot, fill=MUTED, anchor="mm")
    return image


def main():
    assets = ROOT / "Assets"
    render(1).save(assets / "dmg-background.png", dpi=(72, 72))
    render(2).save(assets / "dmg-background@2x.png", dpi=(144, 144))
    print("wrote", assets / "dmg-background.png", "and @2x")


if __name__ == "__main__":
    main()
