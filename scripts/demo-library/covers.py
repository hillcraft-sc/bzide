"""Draws a square cover for every album in catalog.py, one scene per genre.

    python covers.py <output folder>

Needs numpy and Pillow. Output: <folder>/<album>.jpg, 1200 x 1200. Scenes are
drawn at twice the size and scaled down, so edges are smooth. Everything is
generated here, so no cover belongs to anyone else.
"""
import colorsys
import math
import random
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

from catalog import ALBUMS

SIZE = 1200
K = 2  # drawing scale; scenes are drawn at SIZE * K
BIG = SIZE * K
FONT = "/System/Library/Fonts/HelveticaNeue.ttc"


def font(size):
    return ImageFont.truetype(FONT, size, index=1)  # index 1 is the bold face


def vgrad(stops, h, w=None):
    """A vertical gradient; stops are (position 0...1, (r, g, b))."""
    w = w or h
    ys = np.linspace(0, 1, h)
    pos = [s[0] for s in stops]
    cols = np.stack([np.interp(ys, pos, [s[1][i] for s in stops]) for i in range(3)], axis=1)
    return Image.fromarray(np.repeat(cols[:, None, :], w, axis=1).astype(np.uint8))


class Canvas:
    """Drawing in 1200-point coordinates on the big image."""

    def __init__(self, img):
        self.img = img
        self.d = ImageDraw.Draw(img, "RGBA")

    def poly(self, pts, fill):
        self.d.polygon([(x * K, y * K) for x, y in pts], fill=fill)

    def circle(self, cx, cy, r, fill=None, outline=None, width=1):
        self.d.ellipse([(cx - r) * K, (cy - r) * K, (cx + r) * K, (cy + r) * K],
                       fill=fill, outline=outline, width=width * K)

    def rect(self, x0, y0, x1, y1, fill=None, radius=0, outline=None, width=1):
        self.d.rounded_rectangle([x0 * K, y0 * K, x1 * K, y1 * K], radius=radius * K,
                                 fill=fill, outline=outline, width=width * K)

    def line(self, pts, fill, width=1):
        self.d.line([(x * K, y * K) for x, y in pts], fill=fill, width=width * K, joint="curve")


def black():
    return Image.new("RGB", (BIG, BIG), (0, 0, 0))


def glow(img, layer, radius, gain=1.0):
    """Adds a layer to the image with a soft halo around it."""
    halo = layer.filter(ImageFilter.GaussianBlur(radius * K))
    if gain != 1.0:
        halo = halo.point(lambda v: min(255, int(v * gain)))
    img.paste(ImageChops.screen(img, halo))
    img.paste(ImageChops.screen(img, layer))


def stars(c, rng, count, ymax, color=(255, 255, 255)):
    for _ in range(count):
        x, y = rng.uniform(0, SIZE), rng.uniform(0, ymax)
        c.circle(x, y, rng.uniform(0.8, 2.4), fill=color + (rng.randint(110, 255),))


def ridge(x_step, fn):
    return [(x, fn(x)) for x in range(0, SIZE + x_step, x_step)]


# --- the scenes -------------------------------------------------------------

def synthwave():
    rng = random.Random(11)
    c = Canvas(vgrad([(0, (10, 4, 36)), (0.3, (74, 14, 112)), (0.53, (255, 70, 140)), (0.54, (255, 170, 90))], BIG))
    stars(c, rng, 160, 540)
    # The sun: a gradient shaped by a mask with stripes cut out of its lower half.
    mask = Image.new("L", (BIG, BIG), 0)
    md = ImageDraw.Draw(mask)
    md.ellipse([(600 - 290) * K, (480 - 290) * K, (600 + 290) * K, (480 + 290) * K], fill=255)
    for i in range(8):
        y = 500 + i * 36
        md.rectangle([0, y * K, BIG, (y + 4 + i * 3) * K], fill=0)
    sun = vgrad([(0.16, (255, 238, 110)), (0.42, (255, 130, 100)), (0.66, (255, 40, 160))], BIG)
    sun_layer = Image.new("RGB", (BIG, BIG), (0, 0, 0))
    sun_layer.paste(sun, mask=mask)
    glow(c.img, sun_layer, 60, 0.9)
    c.img.paste(sun, mask=mask)
    # Mountains and the ground.
    c.poly([(0, 640)] + ridge(15, lambda x: 640 - (55 + 50 * math.sin(x / 95) + 32 * math.sin(x / 37 + 1))) + [(1200, 640)],
           (30, 6, 64, 255))
    c.img.paste(vgrad([(0, (80, 10, 110)), (1, (8, 2, 28))], 560 * K, BIG), (0, 640 * K))
    lines = Canvas(black())
    lines.line(ridge(15, lambda x: 640 - (55 + 50 * math.sin(x / 95) + 32 * math.sin(x / 37 + 1))), (255, 70, 200), 3)
    for i in range(-22, 23):
        lines.line([(600 + i * 10, 640), (600 + i * 230, 1200)], (255, 60, 200), 3)
    for j in range(0, 15):
        y = 640 + ((j / 14) ** 2.2) * 560
        lines.line([(0, y), (1200, y)], (60, 220, 255) if j == 0 else (255, 60, 200), 3)
    glow(c.img, lines.img, 7, 1.3)
    return c.img


def lofi():
    rng = random.Random(5)
    c = Canvas(vgrad([(0, (22, 16, 58)), (0.55, (96, 56, 120)), (0.85, (250, 150, 120))], BIG))
    stars(c, rng, 90, 500)
    moon = Canvas(black())
    moon.circle(880, 270, 125, fill=(255, 246, 226))
    glow(c.img, moon.img, 45, 0.8)
    for dx, dy, r in [(-40, -30, 26), (30, 25, 34), (-10, 55, 14)]:
        c.circle(880 + dx, 270 + dy, r, fill=(225, 210, 200, 120))
    # Two rows of buildings; most windows dark, some lit.
    for base, lo, hi, wlo, whi, color, lit, wincolor in [
        (900, 230, 480, 50, 110, (74, 52, 116), 0.18, (190, 140, 170, 200)),
        (960, 140, 380, 70, 150, (28, 22, 58), 0.34, (255, 208, 112, 235)),
    ]:
        x = -20
        while x < SIZE:
            w, h = rng.randint(wlo, whi), rng.randint(lo, hi)
            c.rect(x, base - h, x + w, base + 60, fill=color + (255,))
            for wx in range(x + 12, x + w - 18, 22):
                for wy in range(base - h + 16, base - 10, 30):
                    if rng.random() < lit:
                        c.rect(wx, wy, wx + 11, wy + 16, fill=wincolor)
            x += w + rng.randint(0, 12)
    # A ledge with a cat looking at the city.
    c.rect(0, 940, 1200, 1200, fill=(18, 14, 38, 255))
    cat = (14, 10, 30, 255)
    c.d.ellipse([800 * K, 850 * K, 905 * K, 946 * K], fill=cat)
    c.circle(912, 826, 33, fill=cat)
    c.poly([(888, 806), (893, 770), (909, 799)], cat)
    c.poly([(912, 799), (930, 770), (937, 808)], cat)
    c.line([(808, 934), (768, 934), (752, 902), (764, 876)], cat, 11)
    c.circle(924, 824, 4, fill=(255, 220, 120, 255))
    rain = Canvas(black())
    for _ in range(170):
        x, y = rng.uniform(0, 1250), rng.uniform(0, 940)
        rain.line([(x, y), (x - 9, y + 38)], (120, 120, 150), 2)
    c.img.paste(ImageChops.screen(c.img, rain.img))
    return c.img


def folk():
    rng = random.Random(8)
    c = Canvas(vgrad([(0, (255, 218, 150)), (0.5, (250, 142, 92)), (1, (120, 60, 74))], BIG))
    sun = Canvas(black())
    sun.circle(600, 560, 150, fill=(255, 246, 206))
    glow(c.img, sun.img, 70, 1.0)
    for i in range(32):  # rays
        a0, a1 = i * math.tau / 32, i * math.tau / 32 + math.tau / 90
        c.poly([(600, 560), (600 + 1900 * math.cos(a0), 560 + 1900 * math.sin(a0)),
                (600 + 1900 * math.cos(a1), 560 + 1900 * math.sin(a1))], (255, 240, 200, 38))
    layers = [(640, 70, 120, (214, 112, 96)), (710, 60, 90, (172, 84, 84)),
              (790, 55, 70, (118, 60, 72)), (880, 45, 55, (62, 46, 58)), (980, 30, 45, (26, 28, 34))]
    near = None
    for base, amp, f, color in layers:
        ph = rng.uniform(0, 6)
        fn = lambda x, base=base, amp=amp, f=f, ph=ph: base - amp * (0.55 + 0.45 * math.sin(x / f + ph)) - 0.4 * amp * math.sin(x / (f * 0.37) + ph)
        c.poly([(0, 1200)] + ridge(10, fn) + [(1200, 1200)], color + (255,))
        near = fn
    for _ in range(26):  # pines along the nearest ridge
        x = rng.uniform(0, 1200)
        h = rng.uniform(70, 150)
        y = near(x) + 14
        for t in range(3):
            w = h * (0.22 + 0.1 * t)
            top = y - h + t * h * 0.28
            c.poly([(x, top), (x - w, top + h * 0.42), (x + w, top + h * 0.42)], (14, 18, 22, 255))
        c.rect(x - 3, y - h * 0.08, x + 3, y + 20, fill=(14, 18, 22, 255))
    for bx, by in [(330, 330), (410, 280), (480, 350), (270, 400), (760, 300)]:  # birds
        c.line([(bx - 22, by - 8), (bx - 8, by - 1), (bx, by + 4), (bx + 8, by - 1), (bx + 22, by - 8)], (60, 36, 44, 255), 4)
    return c.img


def jazz():
    c = Canvas(vgrad([(0, (10, 20, 58)), (1, (20, 40, 96))], BIG))
    # Piano keys across the middle, partly hidden by the circles on top.
    c.rect(0, 560, 1200, 790, fill=(240, 232, 214, 255))
    for x in range(0, 1200, 60):
        c.line([(x, 560), (x, 790)], (30, 30, 40, 255), 2)
    for x in range(0, 1200, 60):
        if (x // 60) % 7 not in (2, 6):
            c.rect(x + 40, 560, x + 80, 700, fill=(18, 18, 26, 255))
    for cx, cy, r, color in [(380, 470, 270, (240, 186, 60, 225)), (640, 540, 250, (214, 60, 52, 215)),
                              (860, 430, 220, (36, 156, 164, 215))]:
        c.circle(cx, cy, r, fill=color)
    for gy in range(14):  # halftone dots fading out
        for gx in range(18):
            r = 11 * (1 - gy / 14)
            if r > 1:
                c.circle(60 + gx * 34, 820 + gy * 24, r, fill=(240, 186, 60, 255))
    c.line([(0, 800), (1200, 800)], (240, 186, 60, 255), 6)
    return c.img


def ambient():
    rng = np.random.default_rng(7)
    sky = np.asarray(vgrad([(0, (4, 10, 32)), (0.6, (12, 44, 66)), (1, (20, 70, 80))], SIZE)).astype(float)
    y, x = np.mgrid[0:SIZE, 0:SIZE].astype(float)
    aurora = np.zeros((SIZE, SIZE, 3))
    for k, col in enumerate([(60, 255, 170), (70, 160, 255), (190, 90, 255)]):
        center = 300 + k * 85 + 70 * np.sin(x / 170 + k * 1.7) + 35 * np.sin(x / 61 + k)
        width = 55 + 25 * np.sin(x / 233 + k)
        band = np.exp(-(((y - center) / width) ** 2))
        rays = 0.5 + 0.5 * np.sin(x / 7 + 3 * np.sin(x / 40 + k)) ** 2
        aurora += band[..., None] * rays[..., None] * np.array(col) * 0.95
    img = Image.fromarray(np.clip(sky + aurora, 0, 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(2.5))
    d = ImageDraw.Draw(img, "RGBA")
    for _ in range(220):
        sx, sy = rng.uniform(0, SIZE), rng.uniform(0, 700)
        d.ellipse([sx, sy, sx + 2, sy + 2], fill=(255, 255, 255, int(rng.integers(90, 255))))
    for base, color, amp in [(900, (10, 22, 34, 255), 120), (990, (4, 10, 18, 255), 90)]:
        pts = [(0, SIZE)] + [(px, base - amp * (0.5 + 0.5 * math.sin(px / 150 + base)) - 40 * math.sin(px / 47)) for px in range(0, SIZE + 10, 10)] + [(SIZE, SIZE)]
        d.polygon(pts, fill=color)
    return img


def electronic():
    c = Canvas(Image.new("RGB", (BIG, BIG), (6, 6, 16)))
    layer = Canvas(black())
    for i in range(34):
        s = 540 * (0.87 ** i)
        a = i * 0.11
        pts = [(600 + s * math.cos(a + q * math.pi / 2 + math.pi / 4), 560 + s * math.sin(a + q * math.pi / 2 + math.pi / 4)) for q in range(5)]
        r, g, b = colorsys.hsv_to_rgb((0.52 + i * 0.012) % 1, 0.85, 1.0)
        layer.line(pts, (int(r * 255), int(g * 255), int(b * 255)), 4 if i < 28 else 3)
    # Split the colors a little, like a misaligned screen.
    red, green, blue = layer.img.split()
    shifted = Image.merge("RGB", (ImageChops.offset(red, -14, 0), green, ImageChops.offset(blue, 14, 0)))
    glow(c.img, shifted, 12, 1.2)
    core = Canvas(black())
    core.circle(600, 560, 26, fill=(255, 255, 255))
    glow(c.img, core.img, 40, 1.4)
    return c.img


def rock():
    c = Canvas(Image.new("RGB", (BIG, BIG), (176, 38, 26)))
    cx, cy = 600, 560
    for i in range(0, 36):
        a0 = i * math.tau / 36
        a1 = a0 + math.tau / 72
        c.poly([(cx, cy), (cx + 1900 * math.cos(a0), cy + 1900 * math.sin(a0)),
                (cx + 1900 * math.cos(a1), cy + 1900 * math.sin(a1))], (236, 198, 120, 255))
    c.circle(cx, cy, 352, fill=(20, 14, 14, 255), outline=(236, 198, 120, 255), width=14)
    c.circle(cx, cy, 318, outline=(176, 38, 26, 255), width=8)
    bolt = [(660, 270), (500, 600), (604, 600), (530, 850), (730, 500), (622, 500), (700, 270)]
    c.poly([(x + 14, y + 14) for x, y in bolt], (176, 38, 26, 255))
    c.poly(bolt, (246, 214, 130, 255))
    return c.img


def hiphop():
    c = Canvas(Image.new("RGB", (BIG, BIG), (252, 206, 40)))
    for gy in range(0, 1200, 38):  # halftone dots, bigger toward the corner
        for gx in range(0, 1200, 38):
            r = 15 * max(0.0, 1 - math.hypot(gx - 1200, gy - 1200) / 900)
            if r > 1:
                c.circle(gx, gy, r, fill=(236, 150, 24, 255))
    burst = []
    for i in range(56):
        r = 600 if i % 2 == 0 else 440
        a = i * math.tau / 56
        burst.append((600 + r * math.cos(a), 560 + r * math.sin(a)))
    c.poly(burst, (240, 56, 140, 255))
    c.circle(600, 560, 400, fill=(70, 200, 230, 255))
    dy = 40
    c.rect(330, 310 + dy, 870, 400 + dy, outline=(20, 20, 26, 255), radius=45, width=22)  # handle
    c.line([(900, 400 + dy), (1030, 230 + dy)], (20, 20, 26, 255), 10)
    c.circle(1030, 230 + dy, 18, fill=(240, 56, 140, 255))
    c.rect(190, 380 + dy, 1010, 780 + dy, fill=(22, 22, 30, 255), radius=54)
    c.rect(214, 404 + dy, 986, 440 + dy, fill=(48, 48, 60, 255), radius=14)
    for sx in (350, 850):
        c.circle(sx, 610 + dy, 112, fill=(58, 58, 70, 255))
        c.circle(sx, 610 + dy, 84, outline=(240, 56, 140, 255), width=8)
        c.circle(sx, 610 + dy, 52, outline=(252, 206, 40, 255), width=6)
        c.circle(sx, 610 + dy, 20, fill=(252, 206, 40, 255))
    c.rect(480, 520 + dy, 720, 680 + dy, fill=(206, 206, 216, 255), radius=16)
    for tx in (545, 655):
        c.circle(tx, 600 + dy, 28, fill=(40, 40, 50, 255))
        c.circle(tx, 600 + dy, 10, fill=(206, 206, 216, 255))
    for kx, color in [(520, (240, 56, 140)), (600, (70, 200, 230)), (680, (252, 206, 40))]:
        c.circle(kx, 462 + dy, 15, fill=color + (255,))
    return c.img


STYLES = {"Synthwave": synthwave, "Lo-Fi": lofi, "Folk": folk, "Jazz": jazz,
          "Ambient": ambient, "Electronic": electronic, "Rock": rock, "Hip-Hop": hiphop}


def cover(genre, artist, album):
    img = STYLES[genre]().convert("RGB")
    if img.size != (SIZE, SIZE):
        img = img.resize((SIZE, SIZE), Image.LANCZOS)
    arr = np.asarray(img).astype(float)
    ys = np.linspace(0, 1, SIZE)[:, None, None]
    # Dark bands under the text, so it reads on any scene.
    shade = np.clip((ys - 0.66) / 0.34, 0, 1) ** 1.5 * 0.82 + np.clip((0.17 - ys) / 0.17, 0, 1) ** 1.4 * 0.5
    arr = arr * (1 - shade)
    arr += np.random.default_rng(1).normal(0, 5, arr.shape)  # film grain
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    d = ImageDraw.Draw(img, "RGBA")
    size = 96
    while d.textlength(album, font=font(size)) > 1060:
        size -= 4
    for text, xy, f in [(artist.upper(), (70, 58), font(46)), (album, (70, 1200 - 70 - size), font(size))]:
        d.text((xy[0] + 3, xy[1] + 3), text, font=f, fill=(0, 0, 0, 130))
        d.text(xy, text, font=f, fill=(255, 255, 255, 255))
    return img


if __name__ == "__main__":
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    for genre, artist, album, _year, _tracks in ALBUMS:
        path = out / f"{album}.jpg"
        cover(genre, artist, album).save(path, quality=93)
        print(path)
