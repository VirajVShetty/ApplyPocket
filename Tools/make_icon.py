"""Regenerate Apply Pocket's original artwork; requires Pillow only for regeneration."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageColor, ImageCms
import json

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'Assets'
ICONSET = ROOT / '.build' / 'AppIcon.iconset'
ASSETS.mkdir(exist_ok=True)
ICONSET.mkdir(parents=True, exist_ok=True)
S = 2
PALETTE = json.loads((ASSETS / 'BrandPalette.json').read_text())
SRGB_PROFILE = ImageCms.ImageCmsProfile(ImageCms.createProfile('sRGB')).tobytes()
def rgb(name): return ImageColor.getrgb(PALETTE[name])
def rgba(name): return rgb(name) + (255,)

def scaled(box): return tuple(round(x*S) for x in box)
def bezier(p0,p1,p2,p3):
    return [((1-t)**3*p0[0]+3*(1-t)**2*t*p1[0]+3*(1-t)*t*t*p2[0]+t**3*p3[0], (1-t)**3*p0[1]+3*(1-t)**2*t*p1[1]+3*(1-t)*t*t*p2[1]+t**3*p3[1]) for t in [i/50 for i in range(51)]]

canvas = Image.new('RGBA', (1024*S,1024*S))
shadow = Image.new('RGBA',canvas.size)
d = ImageDraw.Draw(shadow)
d.rounded_rectangle(scaled((100,115,924,939)),radius=185*S, fill=(0,38,27,55))
canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(18*S)))
mask=Image.new('L',canvas.size)
ImageDraw.Draw(mask).rounded_rectangle(scaled((100,88,924,912)),radius=185*S,fill=255)
base=Image.new('RGBA',canvas.size)
bd=ImageDraw.Draw(base)
for y in range(base.height):
    t=min(1,max(0,(y/S-88)/824))
    color=tuple(round(a+(b-a)*t) for a,b in zip(rgb('iconTop'),rgb('iconBottom')))+(255,)
    bd.line((0,y,base.width,y),fill=color)
base.putalpha(mask);canvas.alpha_composite(base)
d=ImageDraw.Draw(canvas)
# A small stack of reusable answer cards, with deliberately large shapes.
d.rounded_rectangle(scaled((302,220,642,630)),radius=36*S,fill=rgba('iconPaperBack'))
d.rounded_rectangle(scaled((366,266,706,676)),radius=36*S,fill=rgba('iconPaper'))
for box in [(415,341,650,367),(415,404,650,430),(415,467,568,493)]:
    d.rounded_rectangle(scaled(box),radius=13*S,fill=rgba('iconPaperInk'))
# The open pocket catches the cards; the curved rim is the identifying silhouette.
points=[(230,491)]
points+=bezier((230,491),(345,491),(386,558),(512,558))
points+=bezier((512,558),(638,558),(679,491),(794,491))
points+=[(794,660)]
points+=bezier((794,660),(794,756),(724,804),(630,804))
points+=[(394,804)]
points+=bezier((394,804),(300,804),(230,756),(230,660))
points+=[(230,491)]
# Recessed pocket shadow gives enough separation at Finder sizes.
pocket_shadow=Image.new('RGBA',canvas.size)
ImageDraw.Draw(pocket_shadow).polygon([(int(x*S),int((y+10)*S)) for x,y in points],fill=(6,45,34,90))
canvas.alpha_composite(pocket_shadow.filter(ImageFilter.GaussianBlur(12*S)))
d=ImageDraw.Draw(canvas)
d.polygon([(int(x*S),int(y*S)) for x,y in points],fill=rgba('iconPocket'))
rim=bezier((230,491),(345,491),(386,558),(512,558))+bezier((512,558),(638,558),(679,491),(794,491))
d.line([(int(x*S),int(y*S)) for x,y in rim],fill=rgba('iconRim'),width=7*S)
# Two overlapping squares echo the floating button's copy symbol.
d.rounded_rectangle(scaled((454,636,526,708)),radius=13*S,outline=rgba('iconGlyph'),width=9*S)
d.rounded_rectangle(scaled((485,667,557,739)),radius=13*S,fill=rgba('iconPocket'),outline=rgba('iconGlyph'),width=9*S)
master=canvas.resize((1024,1024),Image.Resampling.LANCZOS)
master.save(ASSETS/'AppIcon.png',icc_profile=SRGB_PROFILE)
master.resize((256,256),Image.Resampling.LANCZOS).save(ASSETS/'AppIcon-preview.png',icc_profile=SRGB_PROFILE)
for size in [16,32,128,256,512]:
    for scale in [1,2]:
        suffix='@2x' if scale==2 else ''
        master.resize((size*scale,size*scale),Image.Resampling.LANCZOS).save(ICONSET/f'icon_{size}x{size}{suffix}.png',icc_profile=SRGB_PROFILE)
print(ASSETS/'AppIcon.png')
print(ICONSET)
