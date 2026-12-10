"""Regenerate branded web PNGs from the shared palette and original app icon.

Requires Pillow only for artwork regeneration; normal app builds have no third-party dependencies.
"""
from pathlib import Path
import json
import shutil
from PIL import Image, ImageDraw, ImageFont, ImageCms

ROOT = Path(__file__).resolve().parents[1]
PALETTE = json.loads((ROOT / 'Assets/BrandPalette.json').read_text())
SRGB_PROFILE = ImageCms.ImageCmsProfile(ImageCms.createProfile('sRGB')).tobytes()
ASSETS = ROOT / 'Assets'
WEB = ROOT / 'docs/assets'
WEB.mkdir(parents=True, exist_ok=True)

def font(filename, size):
    return ImageFont.truetype(str(Path('/System/Library/Fonts/Supplemental') / filename), size)

image = Image.new('RGB', (1200,630), PALETTE['paper'])
draw = ImageDraw.Draw(image)
draw.text((74,64), 'APPLY POCKET', font=font('Arial.ttf',20), fill=PALETTE['accessible'])
headline = font('Times New Roman.ttf',80)
draw.text((70,140), 'A little help.', font=headline, fill=PALETTE['ink'])
draw.text((70,220), 'Not an autopilot.', font=headline, fill=PALETTE['ink'])
draw.text((74,389), 'Your words, within reach. Your judgment, always.', font=font('Arial.ttf',25), fill=PALETTE['muted'])
draw.line((75,533,1126,533),fill=PALETTE['border'],width=2)
draw.text((74,540), 'A native Mac app · Copy. Review. Paste.', font=font('Arial.ttf',20), fill=PALETTE['muted'])
icon=Image.open(ASSETS/'AppIcon.png').convert('RGBA').resize((220,220),Image.Resampling.LANCZOS)
image.paste(icon,(900,170),icon)
image.save(ASSETS/'SocialPreview.png',icc_profile=SRGB_PROFILE)
shutil.copy2(ASSETS/'SocialPreview.png',WEB/'social-preview.png')
shutil.copy2(ASSETS/'AppIcon.png',WEB/'icon.png')
shutil.copy2(ASSETS/'AppIcon-preview.png',WEB/'icon-preview.png')
Image.open(ASSETS/'AppIcon.png').resize((64,64),Image.Resampling.LANCZOS).save(WEB/'favicon.png',icc_profile=SRGB_PROFILE)
print('Updated social preview, web icon, small icon and favicon from Pocket Green artwork.')
