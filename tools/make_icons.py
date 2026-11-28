#!/usr/bin/env python3
"""Generates Resources/Icon*.png and Default*.png (3.5-inch, Retina, 4-inch) (Apple-Music-style rounded, prerendered icon). Needs PIL."""
from PIL import Image, ImageDraw
import math, os
S = 2048
k = S / 1024
m = Image.new('L', (S, S), 0)
d = ImageDraw.Draw(m)
def head(cx, cy):
    pts = []
    for i in range(72):
        a = 2 * math.pi * i / 72
        x = math.cos(a) * 118 * k; y = math.sin(a) * 86 * k; t = math.radians(-22)
        pts.append((cx * k + x * math.cos(t) - y * math.sin(t), cy * k + x * math.sin(t) + y * math.cos(t)))
    d.polygon(pts, fill=255)
head(372, 742); head(700, 682)
d.rectangle([452 * k, 262 * k, 498 * k, 730 * k], fill=255)
d.rectangle([780 * k, 216 * k, 826 * k, 670 * k], fill=255)     # starts inside the beam: no notch
d.polygon([(452 * k, 262 * k), (826 * k, 202 * k), (826 * k, 326 * k), (452 * k, 386 * k)], fill=255)
g = m.crop(m.getbbox())
sc = S * 0.56 / max(g.size)
g = g.resize((int(g.width * sc), int(g.height * sc)), Image.LANCZOS)
glyph = Image.new('L', (S, S), 0)
glyph.paste(g, ((S - g.width) // 2, (S - g.height) // 2))      # bounding box exactly centred
top, bot = (252, 92, 116), (250, 35, 59)
grad = Image.new('RGB', (S, S))
for y in range(S):
    c = tuple(int(top[i] * (1 - y / (S - 1)) + bot[i] * (y / (S - 1))) for i in range(3))
    grad.paste(c, (0, y, S, y + 1))
img = Image.composite(Image.new('RGB', (S, S), (255, 255, 255)), grad, glyph).convert('RGBA')

def rounded(size, frac=0.18):          # iOS 4 corner radius is ~10px on a 57px icon
    im = img.resize((size, size), Image.LANCZOS)
    mask = Image.new('L', (size * 4, size * 4), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, size * 4 - 1, size * 4 - 1], radius=int(size * 4 * frac), fill=255)
    im.putalpha(mask.resize((size, size), Image.LANCZOS))
    return im

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Resources')
for n, s in (('Icon.png', 57), ('Icon@2x.png', 114), ('Icon-Small.png', 29), ('Icon-Small@2x.png', 58)):
    rounded(s).save(os.path.join(out, n))
def splash(w, h):
    im = Image.new('RGB', (w, h), (0, 0, 0)); ic = rounded(int(w * 0.28))
    im.paste(ic, ((w - ic.width) // 2, (h - ic.height) // 2 - int(h * 0.03)), ic)
    return im
splash(320, 480).save(os.path.join(out, 'Default.png'))
splash(640, 960).save(os.path.join(out, 'Default@2x.png'))
splash(640, 1136).save(os.path.join(out, 'Default-568h@2x.png'))   # 4-inch screens (iPod touch 5)
