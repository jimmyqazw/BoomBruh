"""Blender (background) script: the picture with the race badges, felt patches with a cap of snow like the island of the
ice track. Painted from distances (d: units of half a cell, negative inside), no model.

blender -b --factory-startup --python tools/blender/badge_build.py -- [--out FILE]

1024 x 1024, cells of 256: places 1-4, 5-8, then a blank badge; banners of 512 x 256 for a lap (blue, beside the blank
badge's row), the last lap (red) and the finish (gold) below. scripts/components/race_badge.gd holds the same layout.
"""
import math, os, sys
import bpy
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
if '--' not in sys.argv: sys.argv.append('--')
import prop_build as pb
from prop_build import smooth, segment, opt

C = 256
CREAM, SNOW = np.array((.86, .83, .76)), np.array((.80, .83, .87))
GOLD, SILVER, BRONZE, BLUE, RED = (.66, .52, .28), (.52, .56, .61), (.54, .40, .30), (.27, .35, .45), (.50, .26, .23)      # muted: they float over the race

class Felt:
    def __init__(s, w, h, seed):
        s.u, s.v = np.meshgrid((np.arange(w) + .5) / C * 2 - w / C, 1 - (np.arange(h) + .5) / C * 2); s.px = 2 / C
        s.rgb = np.zeros((h, w, 3)); s.a = np.zeros((h, w)); s.h = np.zeros((h, w)); n = max(w, h)
        s.fuzz = .5 * pb.fbm(n, .55, seed)[:h, :w] + .5 * pb.fbm(n, 1.4, seed + 1)[:h, :w]
        s.knit = .5 + .5 * np.sin(s.u / .075 * 2 * math.pi) * 0 + .5 * np.sin((s.v + .035 * np.abs((s.u / .11) % 1 * 2 - 1)) / .075 * 2 * math.pi)
    def add(s, d, col, rise=.05, knit=0., grain=.22):
        """Another layer of cloth: a soft shadow on what is under it, a rounded edge."""
        s.rgb = s.rgb * (1 - .45 * np.exp(-np.maximum(d, 0) / .035))[..., None]
        m = np.clip(.5 - d / (1.6 * s.px), 0, 1); tone = 1 + grain * (s.fuzz - .5) + knit * (s.knit - .5)
        s.rgb = s.rgb * (1 - m[..., None]) + np.clip(np.array(col) * tone[..., None], 0, 1) * m[..., None]; s.a = np.maximum(s.a, m)
        s.h = s.h * (1 - m) + m * (rise * smooth(0, .09, -d) + .012 * knit * s.knit)
    def sew(s, d, along, col, step=.13, w=.016): s.add(np.maximum(np.abs(d) - w, (np.abs((along / step) % 1 - .5) - .30) * step), col, .02)
    def done(s):
        gy, gx = np.gradient(s.h, s.px); light = 1 + .20 * np.clip(.6 * gx + .8 * gy, -1, 1)      # soft, from the top left
        return np.dstack([np.clip(s.rgb * light[..., None], 0, 1), s.a])

def arc(cx, cy, r, a, b, n=22, k=1.): return [(cx + r * math.cos(math.radians(a + (b - a) * i / n)), cy + r * k * math.sin(math.radians(a + (b - a) * i / n))) for i in range(n + 1)]
DIGITS = {1: [[(-.17, .22), (.04, .40), (.04, -.40)], [(-.17, -.40), (.25, -.40)]], 2: [arc(0, .16, .24, 165, -38) + [(-.24, -.40), (.25, -.40)]],
          3: [arc(-.01, .19, .205, 150, -80), arc(-.01, -.18, .235, 80, -150)], 4: [[(.10, -.42), (.10, .42), (-.27, -.14), (.27, -.14)]],
          5: [[(.21, .40), (-.18, .40), (-.20, .06)] + arc(-.02, -.14, .25, 125, -145)], 6: [[(.13, .41), (-.13, .12)] + arc(0, -.16, .24, 150, -210)],
          7: [[(-.24, .40), (.25, .40), (-.06, -.42)]], 8: [arc(0, .21, .185, -90, 270), arc(0, -.19, .235, 90, -270)]}
def strokes(u, v, lines, w):
    d = np.full(u.shape, 9.)
    for line in lines:
        for a, b in zip(line, line[1:]): d = np.minimum(d, segment(u, v, a, b, w))
    return d

def snow_cap(f, top, xs):
    """Snow lying on the upper edge: soft lumps, a drip here and there."""
    m = np.zeros(f.u.shape)
    for i, x in enumerate(xs): r = (.07, .10, .08)[i % 3]; m += np.exp(-14 * (np.hypot(f.u - x, (f.v - top(x) + (.05 if i % 3 == 1 else 0)) * 1.1) - r))      # melted into one
    f.add(-np.log(m + 1e-30) / 14, SNOW, .09, 0, .14)

def badge(place):
    f = Felt(C, C, 20 + place); k = 1.17 if place == 1 else 1.; f.u, f.v = f.u * k, f.v * k - (.13 if place == 1 else 0); u, v = f.u, f.v + .06; t = np.arctan2(v, u); q = np.hypot(u, v)
    col = {1: GOLD, 2: SILVER, 3: BRONZE}.get(place, BLUE)
    if place == 1:                                                   # ribbon tails
        for s in (-1, 1): x = u * s - .30 + (v + .6) * .32; f.add(np.maximum(np.maximum(np.abs(x) - .20, v + .35), -1.10 - v - .45 * np.abs(x) + .09), RED, .05, .25)
    f.add(q - .80 - .035 * np.cos(14 * t), np.array(col) * .72, .08); f.add(q - .69, col, .07); f.sew(q - .625, t * .625, np.array(col) * .5 + CREAM * .5, 2 * math.pi * .625 / 22, .013)
    if place: f.add(strokes(u * 1.02, v, DIGITS[place], .10), CREAM, .06, 0, .12)
    snow_cap(f, lambda x: -.06 + math.sqrt(max(0, .80 ** 2 - x * x)) - .01, [-.46, -.28, -.08, .12, .32, .49])
    return f.done()

def banner(col, seed):
    """A knitted ribbon with notched ends, stitched round."""
    f = Felt(2 * C, C, seed); u, v = f.u, f.v + .05 * np.cos(f.u * 1.4); w, h = 1.42, .37
    tail = np.maximum(np.maximum(np.abs(v + .13) - .30, np.abs(u) - 1.90), 1.72 - np.abs(u) - 0 * v); notch = np.abs(u) - 1.90 + .55 * (.30 - np.abs(v + .13))
    f.add(np.maximum(np.maximum(np.abs(v + .13) - .30, notch), 1.25 - np.abs(u)), np.array(col) * .66, .05, .30)
    box = np.hypot(np.maximum(np.abs(u) - w + .12, 0), np.maximum(np.abs(v) - h + .12, 0)) - .12
    f.add(box - .05, np.array(col) * .72, .07); f.add(box, col, .06, .16)
    e = np.where(np.abs(v) - h > np.abs(u) - w, u, v); f.sew(box + .055, e, np.array(col) * .5 + CREAM * .5, .12, .012)
    snow_cap(f, lambda x: h + .02 - .05 * math.cos(x * 1.4), [-1.30, -1.12, -.93, -.75, .62, .82, 1.02, 1.20, 1.33])
    return f.done()

def build(out):
    sheet = np.zeros((4 * C, 4 * C, 4))
    for i in range(9): r, c = divmod(i, 4); sheet[r * C:(r + 1) * C, c * C:(c + 1) * C] = badge(i + 1 if i < 8 else 0)
    for (x, y), col, seed in (((2, 2), BLUE, 51), ((0, 3), RED, 53), ((2, 3), GOLD, 55)): sheet[y * C:(y + 1) * C, x * C:(x + 2) * C] = banner(col, seed)
    im = bpy.data.images.new('badges', 4 * C, 4 * C, alpha=True); im.alpha_mode = 'STRAIGHT'; im.pixels.foreach_set(sheet[::-1].astype(np.float32).ravel())
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True); im.filepath_raw = os.path.abspath(out); im.file_format = 'PNG'; im.save(); print('[badge]', out)

if __name__ == '__main__': build(opt('--out', 'assets/ui/race_badges.png'))
