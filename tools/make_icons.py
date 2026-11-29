#!/usr/bin/env python3
"""Generates Resources/Icon*.png and the launch images Default*.png (Apple-Music-style rounded, prerendered icon). Needs PIL.
Launch images exist for every iPhone screen size (3.5-inch ... Dynamic Island); Resources/Info.plist lists them in UILaunchImages.
iOS gives an app that does not know a screen size a zoomed / letterboxed picture of it, so each size needs its own file."""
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

# Every other iPhone screen (portrait): (name, pixel width, pixel height). Resources/Info.plist UILaunchImages must list the same.
for name, w, h in (
        ('Default-667h@2x', 750, 1334),     # 375x667   iPhone 6 / 6s / 7 / 8 / SE 2 / SE 3
        ('Default-736h@3x', 1242, 2208),    # 414x736   iPhone 6 / 6s / 7 / 8 Plus
        ('Default-812h@3x', 1125, 2436),    # 375x812   iPhone X / XS / 11 Pro / 13 mini
        ('Default-780h@3x', 1080, 2340),    # 360x780   iPhone 12 mini
        ('Default-844h@3x', 1170, 2532),    # 390x844   iPhone 12 / 12 Pro / 13 / 13 Pro / 14
        ('Default-852h@3x', 1179, 2556),    # 393x852   iPhone 14 Pro / 15 / 15 Pro
        ('Default-896h@2x', 828, 1792),     # 414x896   iPhone XR / 11
        ('Default-896h@3x', 1242, 2688),    # 414x896   iPhone XS Max / 11 Pro Max
        ('Default-926h@3x', 1284, 2778),    # 428x926   iPhone 12 Pro Max / 13 Pro Max / 14 Plus
        ('Default-932h@3x', 1290, 2796)):   # 430x932   iPhone 14 Pro Max / 15 Plus / 15 Pro Max
    splash(w, h).save(os.path.join(out, name + '.png'))
