"""Blender (background) script: build the thrown and picked-up things as plush toys, in the style of the tabby cat
and the chubby penguin: terry cloth, dashed stitches, a cream patch with a wavy hem, big plastic eyes.

blender -b --factory-startup --python tools/blender/prop_build.py -- <prop>[,<prop>...]|all [--quality low|medium|high] [--out DIR]

Built like the character parts: one closed mesh per rigid body, its origin at the body, its surface on the collision
shape of the graybox scene (the numbers in PROPS), so what the player sees is what the physics touches.
Only fuses, eyes and buttons stand out a little. bomb_basic and the flags are made elsewhere and are not touched.

The body is a cube grid pressed into its shape, and its picture is painted by position on that cube, so there is no
unwrapping. The picture is 4 x 2 tiles: six cube sides, plain colours, eyes. One mesh, one material: one draw call.
Geometry is in Godot coordinates (y up, front -z) and turned into Blender's at the end.
"""
import math, os, sys
import bpy
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit_utils as kit

ARGS = sys.argv[sys.argv.index('--') + 1:]
def opt(name, default=None): return ARGS[ARGS.index(name) + 1] if name in ARGS else default
QUALITY = opt('--quality', 'low')
# grid: cells along a cube side; round: sides of round details; tile: pixels; normal: with a normal map
FINE = {'low': dict(grid=6, round=8, tile=256, normal=False), 'medium': dict(grid=10, round=12, tile=256, normal=True),
        'high': dict(grid=14, round=18, tile=512, normal=True)}[QUALITY]
T = FINE['tile']; PAD = T // 64

CREAM, INK = (.93, .86, .74), (.13, .12, .14)
# u x v points out of each side
SIDES = [((1, 0, 0), (0, 0, -1), (0, 1, 0)), ((-1, 0, 0), (0, 0, 1), (0, 1, 0)), ((0, 0, 1), (1, 0, 0), (0, 1, 0)),
         ((0, 0, -1), (-1, 0, 0), (0, 1, 0)), ((0, 1, 0), (1, 0, 0), (0, 0, -1)), ((0, -1, 0), (1, 0, 0), (0, 0, 1))]
SIDES = [tuple(np.array(a, float) for a in s) for s in SIDES]


# ---- shapes: a point on the cube -> a point on the body ------------------------------------------------
def unit(a): return a / np.maximum(np.linalg.norm(a, axis=-1, keepdims=True), 1e-9)
def sphere(r): return lambda c: unit(np.tan(np.clip(c, -1.2, 1.2) * math.pi / 4)) * r

def spindle(half, r):
    """A football along x with softly pointed ends."""
    def at(c): d = sphere(1)(c); return np.concatenate([d[..., :1] * half, unit(d[..., 1:]) * r * np.maximum(1 - d[..., :1] ** 2, 0) ** .8], -1)
    return at

def cushion(half, r):
    half = np.array(half, float)
    def at(c):
        c = np.clip(c, -1, 1); c = np.sign(c) * np.abs(c) ** .8        # more of the grid near the rounded edges
        q = c * half; inner = np.clip(q, r - half, half - r); return inner + unit(q - inner) * r
    return at

def drum(radius, half, r):
    def at(c):
        c = np.clip(c, -1, 1); xz = c[..., [0, 2]]
        flat = unit(xz) * np.abs(xz).max(-1, keepdims=True) ** .8 * radius; y = c[..., 1:2] * half
        d = np.linalg.norm(flat, axis=-1, keepdims=True)
        i_xz = flat * np.minimum(1, (radius - r) / np.maximum(d, 1e-9)); i_y = np.clip(y, r - half, half - r)
        q = np.concatenate([flat[..., :1] - i_xz[..., :1], y - i_y, flat[..., 1:] - i_xz[..., 1:]], -1)
        return np.concatenate([i_xz[..., :1], i_y, i_xz[..., 1:]], -1) + unit(q) * r
    return at


# ---- painting ------------------------------------------------------------------------------------------
def fbm(n, beta, seed, lo=1, hi=1e9):
    """Smooth noise 0..1 on an n x n tile."""
    rng = np.random.default_rng(seed); f = np.fft.fftfreq(n) * n; f = np.hypot(*np.meshgrid(f, f)); f[0, 0] = 1e9
    a = np.fft.ifft2(np.fft.fft2(rng.normal(size=(n, n))) / f ** beta * ((f >= lo) & (f <= hi))).real
    return np.clip(.5 + a / (4 * a.std()), 0, 1)

def smooth(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def clouds(p):
    """Soft light and dark 0..1 by position, so it runs on from one side of the body to the next."""
    rng = np.random.default_rng(5); d = unit(rng.normal(size=(18, 3))) * rng.uniform(9, 42, 18)[:, None]
    return np.clip(.5 + np.sin(p @ d.T + rng.uniform(0, 6.28, 18)).sum(-1) / 11, 0, 1)

def whole(step, loop): return loop / max(1, round(loop / step)) if loop else step      # so a closed line meets itself

class Cloth:
    """One side of the body while it is painted. p: positions (m). d arguments are distances in metres, negative inside."""
    def __init__(s, p, cube, side, col, seed):
        s.p, s.cube, s.side = p, cube, side
        n = p.shape[0]; s.loops = 1 - np.clip(np.abs(fbm(n, 0, seed + side, 34, 52) - .5) * 4, 0, 1)
        s.soft = clouds(p); s.px = .6 / n
        s.rgb = np.ones(p.shape) * np.array(col); s.h = np.zeros(p.shape[:2]); s.pile = np.ones(p.shape[:2])
    def fill(s, d, col, pile=1., rise=0.):
        m = np.clip(.5 - d / (1.5 * s.px), 0, 1)
        s.rgb = s.rgb * (1 - m[..., None]) + np.array(col, float) * m[..., None]
        s.pile = s.pile * (1 - m) + pile * m; s.h = s.h + rise * smooth(.004, -.008, d)
    def seam(s, d, w=.012, dark=.35):
        """A gathered seam where d is 0."""
        k = np.exp(-(d / w) ** 2); s.rgb = s.rgb * (1 - dark * k)[..., None]; s.h = s.h - k
    def stitch(s, d, along, col=CREAM, step=.042, w=.0055, loop=0):
        """Dashes along the line d = 0; along is the distance walked on it."""
        step = whole(step, loop); on = np.maximum(np.abs(d) - w, (np.abs((along / step) % 1 - .5) - .31) * step)
        s.rgb = s.rgb * (1 - .30 * np.exp(-(np.maximum(on, 0) / .006) ** 2))[..., None]; s.fill(on, col, pile=0, rise=.5)
    def patch(s, d, along, col=CREAM, thread=(.62, .50, .38), loop=0):
        """Appliqued cloth with a wavy hem, like the belly of the cat."""
        d = d + .0045 * np.cos(along / whole(.030, loop) * 2 * math.pi); s.seam(np.maximum(d, 0) + .0015, .010, .45)
        s.fill(d, col, pile=.55, rise=.8); s.stitch(d + .017, along, thread, .032, .0032, loop)
    def done(s):
        lum = 1 + s.pile * (.24 * (s.loops - .55)) + .16 * (s.soft - .5)
        return np.clip(s.rgb * lum[..., None], 0, 1), s.h + s.pile * s.loops * .28 + s.soft * .5

def around(p, axis, up):
    """Distance (m, on a 0.3 ball) and angle of p from the direction axis."""
    axis = unit(np.array(axis, float)); up = np.array(up, float); right = unit(np.cross(axis, up)); up = np.cross(right, axis)
    q = unit(p); r = np.arccos(np.clip(q @ axis, -1, 1)) * .3
    return r, np.arctan2(q @ up, q @ right)

def disc(u, v, r): return np.hypot(u, v) - r
def pad(u, v, x, y, w, h, r):
    """A rounded rectangle around (x, y): half sizes w, h with the corner radius r inside them."""
    a, b = np.abs(u - x) - w + r, np.abs(v - y) - h + r; return np.hypot(np.maximum(a, 0), np.maximum(b, 0)) + np.minimum(np.maximum(a, b), 0) - r
def segment(u, v, a, b, w):
    a, b = np.array(a, float), np.array(b, float); e = b - a
    t = np.clip(((u - a[0]) * e[0] + (v - a[1]) * e[1]) / (e @ e), 0, 1); return np.hypot(u - a[0] - t * e[0], v - a[1] - t * e[1]) - w
def polygon(u, v, pts):
    d = np.full(u.shape, 1e9); inside = np.zeros(u.shape, bool)
    for (ax, ay), (bx, by) in zip(pts, pts[1:] + pts[:1]):
        d = np.minimum(d, segment(u, v, (ax, ay), (bx, by), 0))
        if ay != by: inside ^= ((ay > v) != (by > v)) & (u < (bx - ax) * (v - ay) / (by - ay) + ax)
    return np.where(inside, -d, d)
def heart(u, v, r):
    x, y = np.abs(u) / r, v / r + .55
    a = np.hypot(x - .25, y - .75) - .3536; b = np.minimum(np.hypot(x, y - 1), np.hypot(x - np.maximum(x + y, 0) / 2, y - np.maximum(x + y, 0) / 2)) * np.sign(x - y)
    return np.where(x + y > 1, a, b) * r
def snowflake(u, v, r, w):
    d = np.full(u.shape, 1e9)
    for i in range(6):
        a = i * math.pi / 3 + math.pi / 6; c, s = math.cos(a), math.sin(a); d = np.minimum(d, segment(u, v, (0, 0), (r * c, r * s), w))
        for k in (-1, 1):
            b = a + k * math.pi / 3.4; e = .6 * r; d = np.minimum(d, segment(u, v, (e * c, e * s), (e * c + .36 * r * math.cos(b), e * s + .36 * r * math.sin(b)), w))
    return d


# ---- icons on the powerup boxes: (cloth, u, v), metres from the middle of a side -------------------------
def little_bomb(s, u, v, x, y, r, col=INK, fuse=True):
    if fuse: s.fill(segment(u, v, (x + r * .5, y + r * .8), (x + r * 1.0, y + r * 1.5), r * .15), (.72, .47, .24), 0); s.fill(disc(u - x - r * 1.05, v - y - r * 1.6, r * .26), (.98, .62, .16), 0)
    s.fill(disc(u - x, v - y, r), col, .4, .5); s.fill(disc(u - x + r * .36, v - y - r * .36, r * .2), np.array(col) * .5 + .5, 0)
def icon_triple(s, u, v):
    for x, y in ((-.062, -.048), (.062, -.048), (0, .052)): little_bomb(s, u, v, x, y, .052)
def icon_ice(s, u, v): s.fill(snowflake(u, v, .125, .012), (.24, .52, .88), .2, .6)
def icon_gloves(s, u, v):
    red = (.84, .20, .18); g = np.minimum(pad(u, v, .012, .042, .088, .074, .062), pad(u, v, .018, -.040, .060, .050, .020))
    s.fill(g, red, .6, .6); t = segment(u, v, (-.078, .000), (-.030, .028), .030); s.seam(np.where(g < 0, t, 9), .006, .5); s.fill(t, (.93, .32, .27), .6, .3)
    s.fill(pad(u, v, .018, -.102, .070, .024, .012), (.97, .95, .90), .3, .5); s.stitch(np.where(np.abs(u - .018) < .055, v + .102, 9), u, red, .026, .003)
def icon_impact(s, u, v):
    pts = [((.135 if i % 2 == 0 else .090) * math.sin(i * math.pi / 8), (.135 if i % 2 == 0 else .090) * math.cos(i * math.pi / 8)) for i in range(16)]
    s.fill(polygon(u, v, pts), (.90, .26, .14), .4, .5); s.fill(pad(u, v, 0, .068, .026, .014, .006), INK, 0, .4); ball = disc(u, v, .068); s.fill(ball, (.97, .66, .16), .4, .5)
    band = np.maximum(ball, np.abs(v + .022) - .015); s.fill(band, INK, .4); s.fill(np.maximum(band, np.abs(((u + v) / .030) % 1 - .5) * .030 - .007), (.98, .84, .30), .4)
    s.fill(disc(u + .026, v - .030, .013), (1., .92, .74), 0)
def icon_sticky(s, u, v):
    green = (.33, .70, .27); d = disc(u, v - .025, .080)
    for x, y, w in ((-.050, -.075, .020), (.0, -.105, .024), (.052, -.060, .019)): d = np.minimum(d, segment(u, v, (x, .02), (x, y), w))
    s.fill(d, green, .4, .6); s.fill(disc(u + .032, v - .060, .018), (.80, .95, .70), 0)
def icon_mines(s, u, v):
    s.fill(pad(u, v, 0, -.030, .115, .036, .026), (.44, .46, .38), .5, .6); s.fill(np.maximum(disc(u, v - .010, .050), -.004 - v), (.88, .20, .16), 0, .6)
    s.stitch(np.where(np.abs(u) < .10, v + .038, 9), u, CREAM, .030, .003)
def icon_shield(s, u, v):
    pts = [(0, .125), (.045, .108), (.100, .100), (.098, .0), (.070, -.065), (0, -.125), (-.070, -.065), (-.098, .0), (-.100, .100), (-.045, .108)]
    d = polygon(u, v, pts); s.fill(d, (.45, .28, .80), .5, .6); s.fill(np.maximum(d + .020, -u), (.68, .54, .95), .4)
def icon_health(s, u, v): s.fill(heart(u, v, .185), (.88, .22, .26), .5, .7); s.fill(disc(u + .060, v - .045, .016), (.99, .78, .78), 0)
def icon_curse(s, u, v):
    s.fill(np.minimum(disc(u, v - .025, .088), np.maximum(np.abs(u) - .036, np.abs(v + .070) - .026) - .012), (.96, .95, .90), .3, .6)
    for k in (-1, 1): s.fill(disc(u - k * .036, v - .020, .025), INK, 0)
    s.fill(polygon(u, v, [(0, -.012), (.013, -.036), (-.013, -.036)]), INK, 0)
    for x in (-.022, 0, .022): s.fill(np.maximum(np.abs(u - x) - .003, np.abs(v + .085) - .022), INK, 0)
def icon_speed(s, u, v): s.fill(polygon(u, v, [(.030, .130), (-.075, -.020), (-.008, -.020), (-.030, -.130), (.075, .030), (.008, .030), (.050, .130)]), (.98, .74, .14), .4, .7)

# Same colours as the graybox tints in scripts/items/powerup_box.gd.
BOXES = {'triple_bombs': ((.93, .77, .22), icon_triple), 'ice_bombs': ((.50, .74, .93), icon_ice), 'gloves': ((.82, .27, .22), icon_gloves),
         'impact_bombs': ((.93, .53, .17), icon_impact), 'sticky_bombs': ((.38, .69, .32), icon_sticky), 'land_mines': ((.50, .52, .43), icon_mines),
         'shield': ((.56, .40, .86), icon_shield), 'health': ((.95, .92, .86), icon_health), 'curse': ((.25, .23, .28), icon_curse), 'speed': ((.29, .78, .78), icon_speed)}


# ---- the bodies' pictures --------------------------------------------------------------------------------
def face(s, mouth, col=(.10, .09, .11)):
    """A stitched mouth under the eyes: mouth(u) is its height, u across, on the front of a ball."""
    front = s.p[..., 2] < 0; u, v = -s.p[..., 0], s.p[..., 1]; w = .058
    s.fill(np.where(front & (np.abs(u) < w), np.abs(v - mouth(np.clip(u / w, -1, 1))) - .0060, 9), col, 0, -.4)

def paint_ice(s):
    r, a = around(s.p, (0, 0, -1), (0, 1, 0)); s.patch(r / np.hypot(np.cos(a) / 1., np.sin(a) / .92) * 1. - .195, a * .195, (.90, .95, .98), (.45, .66, .86), loop=2 * math.pi * .195)
    face(s, lambda t: -.070 + .012 * np.cos(t * 9) - .010)
    for x in ((1, .10, .05), (-1, .10, .05), (0, .10, 1)):
        r, a = around(s.p, x, (0, 1, 0)); s.fill(snowflake(r * np.cos(a), r * np.sin(a), .105, .010), (.97, .99, 1.), .2, .6)
    a = np.arctan2(s.p[..., 0], s.p[..., 2]); edge = .205 + .016 * np.cos(a * 9); d = edge - s.p[..., 1]
    s.seam(np.maximum(d, 0) + .001, .010, .35); s.fill(d, (.98, .99, 1.), 1., .8); s.stitch(d + .016, a * .22, (.45, .66, .86), .034, .0035, loop=2 * math.pi * .22)

def paint_sticky(s):
    a = np.arctan2(s.p[..., 0], -s.p[..., 2]); drop = np.abs((a / (2 * math.pi) * 9 + .5) % 1 - .5) * 2; k = np.round(a / (2 * math.pi) * 9) % 9
    long = np.array([.03, .075, .01, .085, .05, .0, .09, .02, .07])[k.astype(int)]
    d = .165 - long * 1. * smooth(.62, .30, drop) + .035 * smooth(.45, .95, drop) - s.p[..., 1]
    face(s, lambda t: -.115 + .018 * t * t)
    r, b = around(s.p, (0, -1, 0), (0, 0, -1)); s.patch(r - .150, b * .150, (.72, .86, .52), (.25, .47, .20), loop=2 * math.pi * .150)
    s.seam(np.maximum(d, 0) + .001, .012, .45); s.fill(d, (.60, .86, .28), .15, 1.); s.fill(np.abs(d + .020) - .004, (.84, .97, .60), 0)

def paint_impact(s):
    y = s.p[..., 1]; a = np.arctan2(s.p[..., 0], s.p[..., 2]); band = np.abs(y + .135) - .042
    r, b = around(s.p, (0, 0, -1), (0, 1, 0)); s.seam(band, .008, .4); s.fill(band, INK, .7, .4)
    s.fill(np.maximum(band + .004, np.abs(((a * .3 + y) / .105) % 1 - .5) * .105 - .026), (.96, .76, .20), .7)
    for k in (-1, 1): s.stitch(y + .135 - k * .056, a * .27, INK, loop=2 * math.pi * .27)
    face(s, lambda t: -.052 + .014 * (1 - t * t))
    for side in (0, math.pi / 2, math.pi, -math.pi / 2):
        if side != math.pi: s.seam(np.where(y > -.09, np.sin(a - side) * np.hypot(s.p[..., 0], s.p[..., 2]) + 9 * (np.cos(a - side) < 0), 9), .009, .3)

def paint_mine(s):
    x, y, z = (s.p[..., i] for i in range(3)); edge = np.abs(y); a = np.arctan2(x, z)
    s.seam(edge, .012, .5); s.fill(np.abs(y) - .012, (.78, .20, .17), .3, .8)
    if s.side >= 4:
        r = np.hypot(x, z); s.seam(np.where(r > .22, np.abs(np.abs(x) - np.abs(z)), 9), .010, .35); s.patch(r - .215, a * .215, loop=2 * math.pi * .215)
        for i in range(4):                                                 # danger triangles around the light
            b = i * math.pi / 2 + math.pi / 4; u, v = x * math.cos(b) - z * math.sin(b), x * math.sin(b) + z * math.cos(b) - .148
            s.fill(polygon(u, v, [(-.034, -.026), (.034, -.026), (0, .030)]), (.86, .24, .18), .4, .4)
        sq = np.maximum(np.abs(x), np.abs(z)) - .312; s.stitch(np.where(np.minimum(np.abs(x), np.abs(z)) < .30, sq, 9), np.where(np.abs(x) > np.abs(z), z, x))

def paint_ball(s):
    """An American football lying along x: four sewn panels, two cream rings, laces on top."""
    x, y, z = (s.p[..., i] for i in range(3)); r = np.hypot(y, z); a = np.arctan2(z, y)
    q = (a + math.pi / 4) % (math.pi / 2) - math.pi / 4; seam = q * r                          # metres to the nearest panel seam
    s.seam(np.where(np.abs(x) < .36, seam, 9), .007, .5); s.stitch(np.where(np.abs(x) < .20, np.abs(seam) - .016, 9), x, (.84, .66, .44), .034, .0032)
    ring = np.abs(np.abs(x) - .235) - .024; s.fill(ring, CREAM, .5, .6); s.stitch(ring + .009, a * .15, (.62, .50, .38), .030, .0028, loop=2 * math.pi * .15)
    v = np.where(y > 0, a * r, 9); s.fill(pad(x, v, 0, 0, .125, .034, .030), (.36, .18, .10), .4, .3)
    lace = segment(x, v, (-.105, 0), (.105, 0), .0075)
    for i in range(6): lace = np.minimum(lace, segment(x, v, (-.0875 + .035 * i, -.026), (-.0875 + .035 * i, .026), .0068))
    s.fill(lace, (.97, .94, .86), 0, 1.)

def paint_puck(s):
    x, y, z = (s.p[..., i] for i in range(3)); r = np.hypot(x, z); a = np.arctan2(x, z)
    if s.side >= 4:
        s.patch(r - .205, a * .205, loop=2 * math.pi * .205); s.stitch(r - .230, a * .230, (.62, .74, .88), loop=2 * math.pi * .230)
        if s.side == 4: s.fill(np.where(np.abs(x) < .055, np.abs(z - .085 - 6 * x * x) - .0065, 9), INK, 0, -.4)
    s.seam(np.where(r > .27, y, 9), .010, .4); s.fill(np.where(r > .28, np.abs(y) - .020, 9), (.36, .56, .84), .6, .5); s.stitch(np.where(r > .28, y, 9), a * .3, (.95, .97, 1.), .040, .004, loop=2 * math.pi * .3)

def paint_box(name):
    col, icon = BOXES[name]; tape = tuple(np.array(col) * (.62 if sum(col) > .9 else 1.7)) if name != 'health' else (.84, .30, .30)
    def paint(s):
        _, u, v = SIDES[s.side]; u, v = s.cube @ u, s.cube @ v; size = lambda t: np.sign(t) * np.abs(t) ** .8 * .3
        u, v = size(np.clip(u, -1, 1)), size(np.clip(v, -1, 1)); edge = .3 - np.maximum(np.abs(u), np.abs(v)); along = np.where(np.abs(u) > np.abs(v), v, u)
        s.seam(edge - .050, .009, .4); s.fill(edge - .046, tape, .5, .5); s.stitch(edge - .032, along, CREAM if sum(tape) < 1.8 else INK, .040, .0042)
        a = np.arctan2(v, u); s.patch(np.hypot(u, v) - .182, a * .182, loop=2 * math.pi * .182); icon(s, u, v)
    return paint


# ---- geometry ---------------------------------------------------------------------------------------------
class Mesh:
    def __init__(s): s.v, s.f, s.uv, s.index = [], [], [], {}
    def vertex(s, p, key=None):
        k = (key, tuple(round(float(x), 5) for x in p))
        if k not in s.index: s.index[k] = len(s.v); s.v.append(tuple(float(x) for x in p))
        return s.index[k]
    def face(s, ids, uvs):
        keep = [i for i in range(len(ids)) if ids[i] != ids[i - 1]]
        if len(keep) >= 3: s.f.append([ids[i] for i in keep]); s.uv += [uvs[i] for i in keep]

def tile_uv(tile, a, b):
    """a, b 0..1 within a tile, kept inside its gutter."""
    w = (T - 2 * PAD) / T; return ((tile % 4 + (1 - w) / 2 + a * w) / 4, (tile // 4 + (1 - w) / 2 + b * w) / 2)

def body(m, at, lumps):
    n = FINE['grid']; rng = np.random.default_rng(7); wave = rng.normal(size=(6, 3)) * 13; phase = rng.uniform(0, 6.28, 6)
    for i, (n_, u_, v_) in enumerate(SIDES):
        ids = {}
        for a in range(n + 1):
            for b in range(n + 1):
                p = at((n_ + u_ * (2 * a / n - 1) + v_ * (2 * b / n - 1))[None])[0]
                # stuffing: dents only, so nothing leaves the collision shape
                p = p * (1 - lumps * (.5 + .5 * np.sin(wave @ p + phase).mean())); ids[a, b] = m.vertex(p, 'body')
        for a in range(n):
            for b in range(n):
                quad = ((a, b), (a + 1, b), (a + 1, b + 1), (a, b + 1)); m.face([ids[q] for q in quad], [tile_uv(i, q[0] / n, q[1] / n) for q in quad])

SWATCHES = []
def swatch(col):
    if col not in SWATCHES: SWATCHES.append(col)
    i = SWATCHES.index(col); assert i < 16; return lambda a, b: tile_uv(6, (i % 4 + .2 + .6 * a) / 4, (i // 4 + .2 + .6 * b) / 4)

def lathe(m, frame, prof, uv, n, key):
    """prof: (radius, height) from bottom to top along the frame's y; the ends are closed by radius 0."""
    rows = [[m.vertex(frame(r * math.cos(t * 2 * math.pi / n), h, r * math.sin(t * 2 * math.pi / n)), key) for t in range(n)] for r, h in prof]
    for j in range(len(prof) - 1):
        for t in range(n):
            k = (t + 1) % n; c = [(t, j), (k, j), (k, j + 1), (t, j + 1)]
            m.face([rows[y][x] for x, y in c][::-1], [uv((.5 + .5 * math.cos(x * 2 * math.pi / n) * min(1, prof[y][0] / max(p[0] for p in prof))), .5 + .5 * math.sin(x * 2 * math.pi / n) * min(1, prof[y][0] / max(p[0] for p in prof))) for x, y in c][::-1])

def frame_at(o, y, up=(0, 1, 0)):
    y = unit(np.array(y, float)); x = np.cross(np.array(up, float), y); x = unit(x if np.linalg.norm(x) > .01 else np.array((1., 0, 0))); z = np.cross(x, y); o = np.array(o, float)
    return lambda a, h, b: o + x * a + y * h + z * b

def eyes(m, at, out, up, gap, r, kind, flat=.62):
    """Two plastic domes with the pupil in the picture (tile 7: 2 x 2 eyes; kind picks the row)."""
    n = FINE['round'] + 2; rings = {'low': 3, 'medium': 4, 'high': 6}[QUALITY]
    side = unit(np.cross(np.array(up, float), np.array(out, float)))
    for k in (-1, 1):
        o = np.array(at, float) + side * gap * k; f = frame_at(o, out, up)
        prof = [(0, -r * flat * .7), (r * .9, -r * flat * .35)] + [(r * math.cos(j / rings * math.pi / 2) if j < rings else 0, r * flat * math.sin(j / rings * math.pi / 2)) for j in range(rings + 1)]
        # the frame's x runs along side and its z down: a -> right in the picture for someone facing it
        lathe(m, f, prof, lambda a, b, k=k: tile_uv(7, ((k > 0) + .03 + .94 * (1 - a)) / 2, (kind + .03 + .94 * (1 - b)) / 2), n, ('eye', k))

def fuse(m, base, col=(.72, .47, .24), collar=INK):
    n = FINE['round']; f = frame_at((0, base, 0), (0, 1, 0)); c = swatch(collar)
    lathe(m, f, [(0, -.03), (.075, -.03), (.082, .012), (.074, .036), (0, .036)] if QUALITY == 'low' else [(0, -.03), (.075, -.03), (.084, .004), (.083, .022), (.074, .036), (.03, .038), (0, .034)], c, n, 'collar')
    steps = {'low': 4, 'medium': 8, 'high': 14}[QUALITY]; k = max(5, n // 2); path = lambda t: np.array((.095 * t ** 2, base + .02 + .165 * t - .035 * t ** 3, .0)); rope, tip = swatch(col), swatch((.98, .62, .16))
    rows = []
    for j in range(steps + 1):
        t = j / steps; o = path(t); d = unit(path(t + .01) - path(t - .01)); r = .021 * (1 + .14 * math.cos(j * math.pi)) * (1.25 if j == steps else 1); g = frame_at(o, d, (0, 0, 1))
        rows.append([m.vertex(g(r * math.cos(i * 2 * math.pi / k), 0, r * math.sin(i * 2 * math.pi / k)), 'rope') for i in range(k)])
    lo, hi = m.vertex(path(0), 'rope'), m.vertex(path(1.03), 'rope')
    for j in range(steps):
        uv = tip if j >= steps * .75 else rope
        for i in range(k): e = (i + 1) % k; m.face([rows[j][i], rows[j + 1][i], rows[j + 1][e], rows[j][e]], [uv(0, 0), uv(0, 1), uv(1, 1), uv(1, 0)])
    for i in range(k): e = (i + 1) % k; m.face([rows[0][i], rows[0][e], lo], [rope(0, 0), rope(1, 0), rope(.5, 1)]); m.face([rows[-1][e], rows[-1][i], hi], [tip(0, 0), tip(1, 0), tip(.5, 1)])

def button(m, o, out, r, h, col, n=None):
    lathe(m, frame_at(o, out, (0, 1, 0) if abs(out[1]) < .9 else (0, 0, 1)), [(0, -.02), (r, -.02), (r, h * .55), (r * .72, h), (0, h * .9)], swatch(col), n or min(10, max(6, FINE['round'] * 2 // 3)), ('button', tuple(o)))

def on_ball(az, el, r=.3):
    """A point on the ball, degrees; az 0 is the front (-z), positive to the character's right."""
    a, e = math.radians(az), math.radians(el); return np.array((math.sin(a) * math.cos(e), math.sin(e), -math.cos(a) * math.cos(e))) * r

def add_ice(m): eyes(m, (0, .055, -.268), (0, .12, -1), (0, 1, 0), .069, .068, 0); fuse(m, .285, (.80, .86, .92), (.36, .60, .86))
def add_sticky(m):
    eyes(m, (0, .035, -.275), (0, .05, -1), (0, 1, 0), .072, .071, 0); fuse(m, .285, collar=(.24, .45, .19))
    for az, el, r in ((68, -14, .036), (118, 6, .044), (165, -28, .034), (-150, 10, .042), (-105, -20, .036), (-62, -2, .040)): p = on_ball(az, el); button(m, p * .99, unit(p), r, .012, (.24, .50, .20))
def add_impact(m):
    eyes(m, (0, .065, -.268), (0, .14, -1), (0, 1, 0), .069, .068, 1); red = (.84, .20, .16)
    lathe(m, frame_at((0, .285, 0), (0, 1, 0)), [(0, -.03), (.090, -.03), (.096, .010), (.084, .026), (0, .026)], swatch(INK), FINE['round'], 'socket')
    for az in (62, 118, 180, -118, -62): p = on_ball(az, 24); button(m, p * .99, unit(p), .040, .014, red)
def add_mine(m):
    lathe(m, frame_at((0, .09, 0), (0, 1, 0)), [(0, -.03), (.078, -.03), (.080, .012), (.066, .024), (.050, .016), (0, .0)], swatch((.78, .20, .17)), FINE['round'] + 2, 'socket')
    for x in (-1, 1):
        for z in (-1, 1): button(m, (x * .262, .088, z * .262), (0, 1, 0), .030, .012, (.93, .86, .74))
def add_puck(m): eyes(m, (0, .1155, -.045), (0, 1, 0), (0, 0, -1), .066, .064, 0, .38)


# name: folder, shape (from the graybox scene), offset of the exported origin, cloth, picture, details, dents
PROPS = {
    'bomb_ice': ('weapons', sphere(.3), 0, (.47, .73, .95), paint_ice, add_ice, .02),
    'bomb_sticky': ('weapons', sphere(.3), 0, (.35, .66, .28), paint_sticky, add_sticky, .02),
    'bomb_impact': ('weapons', sphere(.3), 0, (.93, .57, .17), paint_impact, add_impact, .02),
    'bomb_mine': ('weapons', cushion((.35, .09, .35), .088), 0, (.47, .50, .39), paint_mine, add_mine, .02),
    'sport_ball': ('items', spindle(.38, .23), 0, (.53, .28, .15), paint_ball, None, .006),
    'sport_puck': ('items', drum(.3, .1243, .026), 0, (.22, .23, .29), paint_puck, add_puck, .007)}
for _n, (_c, _i) in BOXES.items(): PROPS['powerup_box_' + _n] = ('items', cushion((.3, .3, .3), .065), .3, _c, paint_box(_n), None, .02)

SIZE = {'sport_puck': 7 / 3}          # drawn at the size above, then made larger as a whole: 1.4 x 0.58 m, the original's giant puck


def paint_all(at, col, paint):
    rgb = np.ones((2 * T, 4 * T, 3)) * .5; high = np.zeros((2 * T, 4 * T)); g = (np.arange(T) + .5 - PAD) / (T - 2 * PAD) * 2 - 1; a, b = np.meshgrid(g, g)
    put = lambda t, c, h: (rgb.__setitem__((slice(t // 4 * T, t // 4 * T + T), slice(t % 4 * T, t % 4 * T + T)), c), high.__setitem__((slice(t // 4 * T, t // 4 * T + T), slice(t % 4 * T, t % 4 * T + T)), h))
    for i, (n_, u_, v_) in enumerate(SIDES):
        cube = n_ + a[..., None] * u_ + b[..., None] * v_; s = Cloth(at(cube), cube, i, col, 20); paint(s); put(i, *s.done())
    # plain colours with a little pile
    loops = 1 - np.clip(np.abs(fbm(T, 0, 77, 40, 60) - .5) * 4, 0, 1); c = np.ones((T, T, 3)) * .5
    for i, k in enumerate(SWATCHES): c[i // 4 * T // 4:(i // 4 + 1) * T // 4, i % 4 * T // 4:(i % 4 + 1) * T // 4] = k
    put(6, np.clip(c * (.90 + .18 * loops)[..., None], 0, 1), loops * .2)
    # eyes: row 0 worried, row 1 cross; the pupils sit low and to the middle, like the cat's
    e = np.ones((T, T, 3)); half = T // 2; u, v = np.meshgrid((np.arange(half) + .5) / half * 2 - 1, (np.arange(half) + .5) / half * 2 - 1); w = 3 / T
    for row in (0, 1):
        for k in (0, 1):
            inn = 1 if k == 0 else -1; q = np.ones((half, half, 3)) * np.array((.96, .95, .91)); q *= (1 - .22 * smooth(.72, 1., np.hypot(u, v)))[..., None]
            def dab(q, d, col): z = smooth(w, -w, d)[..., None]; return q * (1 - z) + np.array(col) * z
            q = dab(q, disc(u - inn * .20, v + .20, .46), (.10, .09, .11)); q = dab(q, disc(u - inn * .20 + .16, v + .02, .12), (.97, .97, .97))
            lid = (v - .52 + (-.45 if row else .30) * u * inn); shade = np.array(col) * .72; q = dab(q, -lid - .05, np.array(shade) * .45); q = dab(q, -lid, shade)
            e[row * half:row * half + half, k * half:k * half + half] = q
    put(7, e, 0)
    return rgb, high

def picture(name, rgb, data=False):
    h, w = rgb.shape[:2]; img = bpy.data.images.new(name, w, h); img.colorspace_settings.name = 'Non-Color' if data else 'sRGB'
    img.pixels.foreach_set(np.dstack([np.clip(rgb, 0, 1), np.ones((h, w))]).astype(np.float32).ravel()); img.pack(); return img

def build(name, out):
    folder, at, lift, col, paint, extra, lumps = PROPS[name]; bpy.ops.wm.read_factory_settings(use_empty=True); SWATCHES.clear(); m = Mesh(); body(m, at, lumps)
    if extra: extra(m)
    rgb, high = paint_all(at, col, paint)
    me = bpy.data.meshes.new(name); k = SIZE.get(name, 1); me.from_pydata([(x * k, -z * k, y * k + lift) for x, y, z in m.v], [], m.f); layer = me.uv_layers.new(name='UVMap'); layer.data.foreach_set('uv', np.array(m.uv, np.float32).ravel())
    me.polygons.foreach_set('use_smooth', [True] * len(me.polygons)); assert not me.validate(verbose=True)
    ob = bpy.data.objects.new(''.join(w.title() for w in name.split('_')), me); bpy.context.scene.collection.objects.link(ob)
    mat = bpy.data.materials.new(name); mat.use_nodes = True; nt = mat.node_tree; shader = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); shader.inputs['Roughness'].default_value = .78
    tex = nt.nodes.new('ShaderNodeTexImage'); tex.image = picture('basecolor', rgb); nt.links.new(tex.outputs['Color'], shader.inputs['Base Color'])
    if FINE['normal']:
        k = 2.4 * T / 256; dx, dy = np.gradient(high, axis=1) * k, np.gradient(high, axis=0) * k
        for e in range(0, 4 * T, T): dx[:, [e, e + T - 1]] = 0
        for e in range(0, 2 * T, T): dy[[e, e + T - 1]] = 0
        n = np.dstack([-dx, -dy, np.ones_like(dx)]); n = n / np.linalg.norm(n, axis=2, keepdims=True) * .5 + .5
        t = nt.nodes.new('ShaderNodeTexImage'); t.image = picture('normal', n, True); nm = nt.nodes.new('ShaderNodeNormalMap'); nt.links.new(t.outputs['Color'], nm.inputs['Color']); nt.links.new(nm.outputs['Normal'], shader.inputs['Normal'])
    me.materials.append(mat)
    # origin='scene': the geometry already stands around its rigid body; re-centring would push it off the collision shape.
    kit.export_glb(os.path.join(out, folder, name, name + ('' if QUALITY == 'low' else '_' + QUALITY) + '.glb'), origin='scene')

if __name__ == '__main__':
    root = opt('--out', os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'models'))
    for prop in (list(PROPS) if ARGS[0] == 'all' else ARGS[0].split(',')): build(prop, os.path.abspath(root))
