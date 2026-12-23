"""Blender (background) script: felt pictures for the match (T-526), painted like the race badges (badge_build.py).

blender -b --factory-startup --python tools/blender/ui_build.py -- [--dir assets/ui]

spawn_mark.png  256 x 256  where an enemy is about to appear: a stitched gold felt ring with four notches pointing in
hud_panel.png   128 x 64   the score line: a dark walnut felt patch, stitched round (nine-patch, 22 px margins)
hud_ribbon.png  256 x 80   big news (winner, title of the match): a rust ribbon with notched ends (nine-patch, 60 / 22 px)
scripts/ui/hud_style.gd holds the same margins.
"""
import math, os, sys
import bpy
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
if '--' not in sys.argv: sys.argv.append('--')
from badge_build import Felt, CREAM
from prop_build import opt

RUST, WALNUT, OCHRE = np.array((.64, .33, .21)), np.array((.27, .20, .17)), np.array((.80, .62, .27))


def rounded(u, v, w, h, r):
    return np.hypot(np.maximum(np.abs(u) - w + r, 0), np.maximum(np.abs(v) - h + r, 0)) - r


def spawn_mark():
    f = Felt(256, 256, 61); u, v = f.u, f.v; q = np.hypot(u, v); t = np.arctan2(v, u)
    f.add(np.abs(q - .76) - .15, OCHRE * .7, .06)      # gold like the light under the enemies
    f.add(np.abs(q - .76) - .11, OCHRE, .07, .18)
    f.sew(np.abs(q - .76) - .0, t * .76, CREAM * .95, 2 * math.pi * .76 / 28, .012)
    for k in range(4):                                     # notches pointing at the middle
        a = math.radians(45 + 90 * k); ca, sa = math.cos(a), math.sin(a)
        along, across = u * ca + v * sa, -u * sa + v * ca
        f.add(np.maximum(np.abs(across) - (along - .40) * .55, np.maximum(.40 - along, along - .58)), CREAM * .92, .05)
    picture = f.done()
    inside = (q < .61) & (picture[..., 3] < .5)                                     # a faint wash inside, so the spot reads as a place
    picture[inside, :3] = OCHRE; picture[inside, 3] = np.maximum(picture[inside, 3], .16)
    return picture


def panel():
    f = Felt(256, 128, 63); u, v = f.u, f.v - .5
    f.add(rounded(u, v, .97, .46, .30), WALNUT * .8, .05)
    f.add(rounded(u, v, .93, .42, .27), WALNUT, .06, .12)
    box = rounded(u, v, .82, .31, .18); e = np.where(np.abs(v) - .31 > np.abs(u) - .82, u, v)
    f.sew(box, e, CREAM * .9, .10, .011)
    return f.done()


def ribbon():
    f = Felt(512, 160, 65); u, v = f.u, f.v - (1 - 160 / 256)
    h = .40
    tail = np.maximum(np.abs(v) - h * .8, np.abs(u) - 1.96 + .45 * (h * .8 - np.abs(v)))
    f.add(np.maximum(tail, 1.45 - np.abs(u)), RUST * .62, .05, .3)
    f.add(rounded(u, v, 1.62, h, .12), RUST * .8, .06)
    f.add(rounded(u, v, 1.58, h - .04, .10), RUST, .07, .2)
    box = rounded(u, v, 1.48, h - .13, .06); e = np.where(np.abs(v) - (h - .13) > np.abs(u) - 1.48, u, v)
    f.sew(box, e, CREAM * .92, .10, .011)
    return f.done()


def save(picture, out, half=False):
    if half:  # painted large, kept at half size: the nine-patch edges must fit the small type of the HUD
        picture = picture.reshape(picture.shape[0] // 2, 2, picture.shape[1] // 2, 2, 4).mean(axis=(1, 3))
    h, w = picture.shape[:2]
    im = bpy.data.images.new(os.path.basename(out), w, h, alpha=True); im.alpha_mode = 'STRAIGHT'
    im.pixels.foreach_set(picture[::-1].astype(np.float32).ravel())
    im.filepath_raw = os.path.abspath(out); im.file_format = 'PNG'; im.save(); print('[ui]', out)


if __name__ == '__main__':
    folder = opt('--dir', 'assets/ui')
    os.makedirs(folder, exist_ok=True)
    for name, make in (('spawn_mark', spawn_mark), ('hud_panel', panel), ('hud_ribbon', ribbon)):
        save(make(), os.path.join(folder, name + '.png'), name != 'spawn_mark')
