#!/usr/bin/env python3
"""The trailer's end card: the CODE430 logo running through the three styles, as a video.

One set of letters (Inter: CODE light, 430 heavy) that never moves; only the treatment over it
changes: gritty (muted and worn), then dystopia (cold, glitch-split, scanlines), landing on clean
(warm colour), where it holds. The rough cut lays the tagline over it.

usage: trailer_logo.py FONT OUT.mp4 SECONDS
"""
import argparse, random, subprocess
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

ap = argparse.ArgumentParser()
ap.add_argument("font")
ap.add_argument("out")
ap.add_argument("seconds", type=float)
a = ap.parse_args()

W, H, FPS = 1920, 1080, 60
BG = (16, 20, 24)                 # the card's colour (0x101418)
CY = 350                          # the logo's centre line, above the tagline
SIZE, GAP = 230, 16               # px; GAP between CODE and 430
WEIGHTS = {"CODE": 300, "430": 850}
# (start s, end s, style): each style holds, with a 0.35 s change between them; clean holds on.
KEYS = [(0.0, 0.9, "gritty"), (1.25, 2.15, "dystopia"), (2.5, a.seconds, "clean")]
rnd = random.Random(430)


def word_mask():
    font = ImageFont.truetype(a.font, SIZE)
    def length(text):
        font.set_variation_by_axes([32, WEIGHTS[text]])
        return font.getlength(text)
    lc, l4 = length("CODE"), length("430")
    x = (W - (lc + GAP + l4)) / 2
    m = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(m)
    for text, at in (("CODE", x), ("430", x + lc + GAP)):
        font.set_variation_by_axes([32, WEIGHTS[text]])
        d.text((at, CY), text, font=font, anchor="lm", fill=255)
    return m


M = word_mask()
GRAIN = Image.effect_noise((W, H), 90).filter(ImageFilter.GaussianBlur(0.8)).point(lambda v: 255 if v > 92 else 0)
SCRATCH = Image.new("L", (W, H), 255)
_d = ImageDraw.Draw(SCRATCH)
for _ in range(70):
    x, y = rnd.randrange(W), rnd.randrange(CY - 140, CY + 140)
    _d.line((x, y, x + rnd.randint(-110, 110), y + rnd.randint(-18, 18)), fill=0, width=rnd.choice((1, 2)))
LINES = Image.new("L", (W, H), 255)
_d = ImageDraw.Draw(LINES)
for y in range(0, H, 4):
    _d.line((0, y, W, y), fill=165)
LINES = Image.merge("RGB", (LINES,) * 3)
GRAD = Image.new("RGB", (W, H))
_d = ImageDraw.Draw(GRAD)
for x in range(W):
    t = x / W
    _d.line((x, 0, x, H), fill=(int(255 - 15 * t), int(120 + 30 * t), int(40 + 150 * t)))


def shift(m, dx, dy):
    return m.transform((W, H), Image.Transform.AFFINE, (1, 0, -dx, 0, 1, -dy))


def gritty():
    im = Image.new("RGB", (W, H), BG)
    im.paste((6, 7, 8), mask=shift(M, 8, 8))
    im.paste((214, 208, 196), mask=ImageChops.multiply(ImageChops.multiply(M, GRAIN), SCRATCH))
    return im


def dystopia(k):
    im = Image.new("RGB", (W, H), BG)
    for dx, col in ((-7, (255, 40, 70)), (7, (30, 220, 255))):
        layer = Image.new("RGB", (W, H), 0)
        layer.paste(col, mask=shift(M, dx, 0))
        im = ImageChops.lighter(im, layer)
    im.paste((206, 214, 222), mask=M)
    r = random.Random(k // 4)  # the slices jump every 4 frames
    for _ in range(2):
        y0, h = r.randrange(CY - 120, CY + 110), r.randint(5, 11)
        im.paste(im.crop((0, y0, W, y0 + h)), (r.choice((-11, 9, 13)), y0))
    return ImageChops.multiply(im, LINES)


def clean():
    im = Image.new("RGB", (W, H), BG)
    glow = Image.new("RGB", (W, H), 0)
    glow.paste((255, 140, 90), mask=M.filter(ImageFilter.GaussianBlur(18)))
    im = ImageChops.add(im, ImageChops.multiply(glow, Image.new("RGB", (W, H), (90, 90, 90))))
    im.paste(GRAD, mask=M)
    return im


def look(style, k):
    return gritty() if style == "gritty" else dystopia(k) if style == "dystopia" else clean()


def ease(x):
    return x * x * (3 - 2 * x)


STILL = {"gritty": gritty(), "clean": clean()}  # these two never change frame to frame
ff = subprocess.Popen(["ffmpeg", "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{W}x{H}",
                       "-r", str(FPS), "-i", "-", "-c:v", "libx264", "-preset", "medium", "-crf", "16",
                       "-pix_fmt", "yuv420p", a.out], stdin=subprocess.PIPE)
for k in range(int(round(a.seconds * FPS))):
    t = k / FPS
    im = None
    for p, q in zip(KEYS, KEYS[1:]):
        if p[1] <= t < q[0]:
            x = ease((t - p[1]) / (q[0] - p[1]))
            im = Image.blend(STILL.get(p[2]) or look(p[2], k), STILL.get(q[2]) or look(q[2], k), x)
            if 0.15 < x < 0.85:  # a burst of glitch through each change
                y0 = int(CY - 110 + 220 * x)
                im.paste(im.crop((0, y0, W, y0 + 16)), (int(40 * (0.5 - x)), y0))
            break
    if im is None:
        style = next(s for s0, s1, s in KEYS if s0 <= t <= s1 + 1e-6)
        im = STILL.get(style) or look(style, k)
    ff.stdin.write(im.tobytes())
ff.stdin.close()
if ff.wait() != 0:
    raise SystemExit("ffmpeg failed")
print("wrote", a.out)
