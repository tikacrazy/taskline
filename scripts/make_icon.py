#!/usr/bin/env python3
"""Render the Taskline app icon as a 1024x1024 PNG.

Requires Pillow (pip install pillow). Usage:
    python3 scripts/make_icon.py icon.png
Then build Resources/AppIcon.icns with scripts/make_icns.sh icon.png
"""
import sys
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 4096          # supersampled canvas
k = S / 1024      # scale factor from 1024 design units


def u(*v):
    return tuple(int(round(x * k)) for x in v)


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(len(a)))


def rrect_mask(box, r):
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).rounded_rectangle(u(*box), radius=int(r * k), fill=255)
    return m


def diag_gradient(c1, c2):
    small = Image.new("RGB", (256, 256))
    px = small.load()
    for y in range(256):
        for x in range(256):
            px[x, y] = lerp(c1, c2, (x + y) / 510)
    return small.resize((S, S), Image.BICUBIC)


canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))

# --- body: Apple-style rounded square on the 1024 grid (824px body, 100px margin) ---
BODY = (100, 100, 924, 924)
body_mask = rrect_mask(BODY, 185)

# soft drop shadow under the body
sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
sh.putalpha(rrect_mask((100, 118, 924, 942), 185).point(lambda v: v * 0.35))
sh = sh.filter(ImageFilter.GaussianBlur(18 * k))
canvas = Image.alpha_composite(canvas, sh)

bg = diag_gradient((99, 102, 241), (14, 165, 233)).convert("RGBA")  # indigo-500 -> sky-500
bg.putalpha(body_mask)
canvas = Image.alpha_composite(canvas, bg)

# top sheen
sheen = Image.new("RGBA", (S, S), (255, 255, 255, 0))
g = Image.new("L", (1, 256))
for y in range(256):
    g.putpixel((0, y), int(max(0, 60 * (1 - y / 140))))
sheen.putalpha(ImageChops.multiply(g.resize((S, S)), body_mask))
canvas = Image.alpha_composite(canvas, sheen)


def layer_shape(box, r, color, blur=0, offset=(0, 0)):
    b = (box[0] + offset[0], box[1] + offset[1], box[2] + offset[0], box[3] + offset[1])
    m = rrect_mask(b, r)
    if blur:
        m = m.filter(ImageFilter.GaussianBlur(blur * k))
    lay = Image.new("RGBA", (S, S), color[:3] + (0,))
    lay.putalpha(m.point(lambda v: int(v * color[3] / 255)))
    return lay


# --- back window (translucent) ---
canvas = Image.alpha_composite(canvas, layer_shape((236, 232, 668, 548), 38, (255, 255, 255, 80)))

# --- front window with shadow ---
FW = (330, 318, 790, 650)
canvas = Image.alpha_composite(canvas, layer_shape(FW, 42, (15, 23, 42, 90), blur=22, offset=(0, 18)))
canvas = Image.alpha_composite(canvas, layer_shape(FW, 42, (255, 255, 255, 255)))
# title bar tint, clipped to the window's top
tb = layer_shape((FW[0], FW[1], FW[2], FW[1] + 70), 0, (224, 231, 255, 255))
tb.putalpha(ImageChops.multiply(tb.getchannel("A"), rrect_mask(FW, 42)))
canvas = Image.alpha_composite(canvas, tb)
d = ImageDraw.Draw(canvas)
for i, col in enumerate([(248, 113, 113), (251, 191, 36), (52, 211, 153)]):
    cx, cy, r = FW[0] + 52 + i * 40, FW[1] + 35, 12
    d.ellipse(u(cx - r, cy - r, cx + r, cy + r), fill=col + (255,))
# content lines
for i, w in enumerate([300, 230, 270]):
    y = FW[1] + 120 + i * 52
    d.rounded_rectangle(u(FW[0] + 52, y, FW[0] + 52 + w, y + 22), radius=int(11 * k), fill=(199, 210, 254, 255))

# --- taskbar ---
TB = (176, 714, 848, 830)
canvas = Image.alpha_composite(canvas, layer_shape(TB, 36, (15, 23, 42, 70), blur=16, offset=(0, 10)))
canvas = Image.alpha_composite(canvas, layer_shape(TB, 36, (255, 255, 255, 235)))
d = ImageDraw.Draw(canvas)
cy = (TB[1] + TB[3]) / 2
# start tile (gradient-colored)
st = (TB[0] + 26, cy - 30, TB[0] + 86, cy + 30)
d.rounded_rectangle(u(*st), radius=int(16 * k), fill=(99, 102, 241, 255))
# app buttons
for i in range(3):
    x0 = TB[0] + 112 + i * 92
    col = (79, 70, 229, 255) if i == 0 else (165, 180, 252, 255)
    d.rounded_rectangle(u(x0, cy - 26, x0 + 66, cy + 26), radius=int(14 * k), fill=col)
# active indicator under the first app
x0 = TB[0] + 112
d.rounded_rectangle(u(x0 + 18, TB[3] - 16, x0 + 48, TB[3] - 9), radius=int(4 * k), fill=(79, 70, 229, 255))
# clock pill on the right
d.rounded_rectangle(u(TB[2] - 140, cy - 12, TB[2] - 30, cy + 12), radius=int(12 * k), fill=(199, 210, 254, 255))

canvas.resize((1024, 1024), Image.LANCZOS).save(sys.argv[1])
