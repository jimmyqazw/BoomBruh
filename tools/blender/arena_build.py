"""Blender (background) script: build an arena's look on top of its graybox, so the model lines up with
the collision shapes that stay in scenes/arenas/<arena>.tscn (only the meshes are swapped in T-506).

blender -b --factory-startup --python tools/blender/arena_build.py -- <arena>|all [--quality low|medium|high] [--out FILE.glb]
arenas: football hockey bridgit rampage shroom crag lake

The look is our own, built round the realistic teddy bear: clean, true materials (combed plush, corduroy, leather,
herringbone wool, knitwear, wooden boards) with the characters' dashed stitches. PO 2026-12-21: not cute, not bright, but
not dirty either, so no stains, no mended holes and no muddle of small patches; one object is one material in one rich
colour, and light and dark come from the pile and the folds. The walked-on surfaces keep a middle tone, so that dark
characters and the black bomb stand out. Only the walkable shapes come from the graybox.
Geometry is built in Godot coordinates (x right, y up, z toward the camera) and turned into Blender's at the end.
Rules: every walkable surface is exactly the graybox top; anything without collision stands outside the
reachable area, across a visible gap or below the ground. Two meshes are exported: Arena_* (what the
characters touch) and Backdrop_* (scenery). Each uses a few shared tileable textures; colour variation and
baked ambient occlusion are in the vertex colours, so a whole arena is only a handful of draw calls.
"""
import math, os, random, sys
import bpy, bmesh
import numpy as np
from mathutils import Matrix, Vector, noise
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit_utils as kit

ARGS = sys.argv[sys.argv.index('--') + 1:]
def opt(name, default=None): return ARGS[ARGS.index(name) + 1] if name in ARGS else default

# graybox ground height; the exported model is moved down by it (BLENDER_PIPELINE.md 1: ground at y 0)
GROUND = {'rampage': 4.41, 'crag': 6.93, 'shroom': 1.72}
# Finer versions for faster phones: rounder shapes at the same places, the same flat walkable tops, sharper pictures.
# round: points around and along every curve; bevel: extra steps on cushion edges; pixels: texture size.
QUALITY = opt('--quality', 'low')
FINE = {'low': dict(round=1, bevel=0, pixels=1), 'medium': dict(round=1.5, bevel=1, pixels=1), 'high': dict(round=2.2, bevel=2, pixels=2)}[QUALITY]
def more(n): return math.ceil(n * FINE['round'] - 1e-9)
RED, BLUE = (.60, .17, .14), (.15, .29, .52)
TEAM1, TEAM2 = BLUE, RED          # west, east: the match gives team 1 (blue) the west side, like the original

# ---- textures (numpy, all generated here) -------------------------------------------------------------
IMAGES = {}
def image(name, rgb, data=False):
    h, w = rgb.shape[:2]
    img = bpy.data.images.new(name, w, h); img.colorspace_settings.name = 'Non-Color' if data else 'sRGB'
    img.pixels.foreach_set(np.dstack([np.clip(rgb, 0, 1), np.ones((h, w))]).astype(np.float32).ravel())
    img.pack(); return img

def normal_map(h, strength):
    strength *= FINE['pixels']                                       # the same slope over more pixels
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength; dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    n = np.dstack([-dx, -dy, np.ones_like(h)]); return n / np.linalg.norm(n, axis=2, keepdims=True) * .5 + .5

def fbm(w, h, beta, seed, stretch=(1, 1)):
    """Tileable noise 0..1 with a 1/f^beta spectrum; stretch > 1 makes features longer along that axis."""
    rng = np.random.default_rng(seed)
    fx = np.fft.fftfreq(w) * w * stretch[0]; fy = np.fft.fftfreq(h) * h * stretch[1]
    f = np.hypot(*np.meshgrid(fx, fy)); f[0, 0] = 1e9
    a = np.fft.ifft2(np.fft.fft2(rng.normal(size=(h, w))) / f ** beta).real
    lo, hi = np.percentile(a, (1, 99)); return np.clip((a - lo) / (hi - lo), 0, 1)

def smooth(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def band(n, f0, f1, seed):
    """Tileable noise with features between n/f1 and n/f0 pixels: the curly pile of terry cloth."""
    rng = np.random.default_rng(seed); fx = np.fft.fftfreq(n) * n; f = np.hypot(*np.meshgrid(fx, fx))
    a = np.fft.ifft2(np.fft.fft2(rng.normal(size=(n, n))) * np.exp(-((f - (f0 + f1) / 2) / ((f1 - f0) / 2)) ** 2)).real
    return np.clip(.5 + a / (4 * a.std()), 0, 1)

def fur(n, seed, curl=.65, hair=(120, 230), length=34, tufts=(14, 30)):
    """Tileable short plush 0..1: hairs combed one way, swirling round small tufts. Fine noise is smeared along the
    direction the hair lies in, which draws real strands instead of blotches. Also returns the tufts."""
    grain = band(n, *hair, seed); tuft = band(n, *tufts, seed + 1); lay = 1.1 + curl * 3.2 * (tuft - .5) + 1.6 * (fbm(n, n, 1.7, seed + 2) - .5)
    dx, dy = np.cos(lay), np.sin(lay); x, y = (a.astype(np.float64) for a in np.meshgrid(np.arange(n), np.arange(n))); out = np.zeros((n, n)); total = 0
    steps = round(length * n / 1024)
    for i in range(steps):
        a, b = np.round(y).astype(int) % n, np.round(x).astype(int) % n; w = 1 - .8 * i / steps; out += grain[a, b] * w; total += w; x += dx[a, b]; y += dy[a, b]
    lo, hi = np.percentile(out, (1, 99)); return np.clip((out - lo) / (hi - lo), 0, 1), tuft

def natural(c):
    """Dyed cloth and leather rather than new plastic: a little less saturated, a little deeper."""
    g = .3 * c[0] + .59 * c[1] + .11 * c[2]; return [(x * .80 + g * .20) * .90 for x in c]

def warm(lum):
    """Light passing through fibres: the shaded roots are warmer and richer than the tips."""
    lum = np.clip(lum, .02, 1); return np.dstack([lum ** .90, lum, lum ** 1.10])

def tex_terry():
    """Teddy-bear plush."""
    n = 1024 * FINE['pixels']; f, tuft = fur(n, 41)
    return warm(.60 + .30 * f + .16 * (tuft - .5)), normal_map(f * .5 + tuft * .9, 2.2)

def tex_patch():
    """Upholstery, a 2 x 2 atlas (plush, corduroy, leather, herringbone wool): each a clean panel with a stitched seam round it."""
    n = 512 * FINE['pixels']; u, v = np.meshgrid((np.arange(n) + .5) / n, (np.arange(n) + .5) / n)
    edge = np.minimum(np.minimum(u, 1 - u), np.minimum(v, 1 - v)); along = np.where(np.minimum(u, 1 - u) < np.minimum(v, 1 - v), v, u)
    dash = (np.abs(edge - .07) < .0060) * ((along * 19) % 1 < .62); groove = np.exp(-((edge - .07) / .016) ** 2)
    f, tuft = fur(n, 43, hair=(80, 150), length=40); fine = band(n, 90, 170, 46)
    rib = np.abs(np.sin(math.pi * u * 15)) ** .7; pores = np.clip(np.abs(band(n, 34, 60, 47) - .5) * 6, 0, 1); crease = fbm(n, n, 1.5, 48)
    zig = (v * 34 + np.abs((u * 7) % 1 - .5) * 9) % 1; twill = np.sin(math.pi * zig) ** .8
    kinds = ((.62 + .28 * f + .12 * (tuft - .5), f * .10 + tuft * .16), (.56 + .28 * rib + .12 * (fine - .5), rib * .22 + fine * .03),
             (.72 + .09 * pores + .025 * (crease - .5), pores * .035 + crease * .05), (.62 + .20 * twill + .12 * (fine - .5), twill * .09 + fine * .03))
    quads, bumps = [], []
    for lum, h in kinds:
        lum = lum * (1 - .22 * groove) * (1 - .22 * np.clip(1 - edge / .012, 0, 1)); quads.append(np.where(dash, .98, lum)); bumps.append(smooth(0, .10, edge) * .5 - groove * .22 + dash * .12 + h)
    tile = lambda q: np.vstack([np.hstack(q[:2]), np.hstack(q[2:])])
    return warm(tile(quads)), normal_map(tile(bumps), 8)

def tex_wood():
    """Oiled floorboards along u: eight boards with staggered ends, long grain and fine pores."""
    n = 1024 * FINE['pixels']; u, v = np.meshgrid((np.arange(n) + .5) / n, (np.arange(n) + .5) / n); B_ = 8; rng = np.random.default_rng(61)
    k = np.floor(v * B_).astype(int); y = (v * B_) % 1; wave = fbm(n, n, 1.7, 62, (9, 1)); pore = fbm(n, n, .7, 63, (40, 1)); shade, cutx = rng.uniform(-1, 1, B_), rng.uniform(0, 1, B_)
    for i in range(B_): m = slice(i * n // B_, (i + 1) * n // B_); q = rng.integers(n); wave[m], pore[m] = np.roll(wave[m], q, 1), np.roll(pore[m], q, 1)
    ring = .5 + .5 * np.sin(2 * math.pi * (wave * 7 + y * 1.2)); end = np.abs((u - cutx[k] + .5) % 1 - .5) * B_ / 1.0
    gap = np.maximum(np.clip(1 - np.minimum(y, 1 - y) / .022, 0, 1), np.clip(1 - end / .022, 0, 1))
    lum = (.74 + .07 * shade[k] + .13 * (ring - .5) + .13 * (pore - .5)) * (1 - .62 * gap)
    lum = np.clip(lum, .02, 1); return np.dstack([lum ** .85, lum, lum ** 1.18]), normal_map(-gap * .8 + pore * .08 + ring * .05, 2.5)

def tex_knit():
    """Stocking stitch: columns of V's."""
    n = 1024 * FINE['pixels']; u, v = np.meshgrid((np.arange(n) + .5) / n, (np.arange(n) + .5) / n); cols, rows = 12, 16
    x = (u * cols) % 1; half = np.abs(x - .5) * 2; s = (v * rows - half * .75) % 1
    side = np.sin(np.pi * np.clip(half, 0, 1)) ** .5; strand = np.sin(np.pi * s) ** .7 * side
    twist = .5 + .5 * np.sin(2 * np.pi * (s * 3 + half * 2.0))
    lum = .54 + .34 * strand + .08 * twist * strand + .12 * (band(n, 150, 280, 45) - .5)
    return warm(lum), normal_map(strand + .12 * twist, 5)

def tex_yarn():
    n = 512 * FINE['pixels']; u, v = np.meshgrid((np.arange(n) + .5) / n, (np.arange(n) + .5) / n)
    t = v * 9 + .10 * np.sin(2 * np.pi * u); strand = np.abs(np.sin(np.pi * t)) ** .6
    twist = .5 + .5 * np.sin(2 * np.pi * (u * 16 + (t % 1) * 1.2))
    lum = .50 + .34 * strand + .12 * twist * strand + .10 * (band(n, 90, 170, 49) - .5)
    return warm(lum), normal_map(strand + .2 * twist, 4)

class Paint:
    """Embroider a rectangle of playing surface in metres (Godot x, z), far side (-z) at the top of the image."""
    def __init__(s, lx, lz, base, w=2048, h=1024):
        w, h = w * FINE['pixels'], h * FINE['pixels']
        s.x, s.z = np.meshgrid((np.arange(w) + .5) / w * lx - lx / 2, lz / 2 - (np.arange(h) + .5) / h * lz)
        s.rgb = np.ones((h, w, 3)) * np.array(base); s.px = lx / w; s.h = np.zeros((h, w))
    def put(s, d, col, alpha=1.0, satin=True, at=(slice(None), slice(None))):
        """Fill where the distance d (m) is negative, as satin stitch (fine slanted threads, dark outline)."""
        m = np.clip(.5 - d / (1.5 * s.px), 0, 1) * alpha; k = 1.0
        if satin:
            line = np.clip(1 - np.abs(d) / .035, 0, 1) * .30 * alpha; s.rgb[at] = s.rgb[at] * (1 - line[..., None])
            k = (.90 + .10 * np.sin(2 * np.pi * (s.x[at] * .8 + s.z[at]) / .075))[..., None]
        s.rgb[at] = s.rgb[at] * (1 - m[..., None]) + np.array(col) * k * m[..., None]
    def rect(s, x0, x1, z0, z1, col, **k): s.put(np.maximum(np.maximum(x0 - s.x, s.x - x1), np.maximum(z0 - s.z, s.z - z1)), col, **k)
    def ring(s, cx, cz, r, w, col, **k): s.put(np.abs(np.hypot(s.x - cx, s.z - cz) - r) - w / 2, col, **k)
    def disc(s, cx, cz, r, col, **k): s.put(np.hypot(s.x - cx, s.z - cz) - r, col, **k)
    def oval(s, cx, cz, rx, rz, col, **k): s.put((np.hypot((s.x - cx) / rx, (s.z - cz) / rz) - 1) * min(rx, rz), col, **k)
    def line(s, a, b, w, col, **k):
        far = w / 2 + .05 + 2 * s.px; xs, zs = s.x[0], s.z[:, 0]     # x grows along a row, z falls down the rows
        i0, i1 = np.searchsorted(xs, (min(a[0], b[0]) - far, max(a[0], b[0]) + far)); j0, j1 = np.searchsorted(-zs, (-max(a[1], b[1]) - far, -min(a[1], b[1]) + far)); at = (slice(j0, j1), slice(i0, i1))
        if i0 == i1 or j0 == j1: return
        dx, dz = b[0] - a[0], b[1] - a[1]; x, z = s.x[at], s.z[at]; t = np.clip(((x - a[0]) * dx + (z - a[1]) * dz) / (dx * dx + dz * dz), 0, 1)
        s.put(np.hypot(x - a[0] - t * dx, z - a[1] - t * dz) - w / 2, col, at=at, **k)
    def bomb(s, cx, cz, r, col, **k):
        s.put(np.hypot(s.x - cx, s.z - cz) - r, col, **k); s.line((cx + .55 * r, cz - .75 * r), (cx + .78 * r, cz - 1.06 * r), .46 * r, col, **k)
        s.line((cx + .7 * r, cz - 1.0 * r), (cx + 1.35 * r, cz - 1.40 * r), .17 * r, col, **k)
    def cross(s, cx, cz, r, w, col): s.line((cx - r, cz - r), (cx + r, cz + r), w, col, satin=False); s.line((cx - r, cz + r), (cx + r, cz - r), w, col, satin=False)
    def stitches(s, pts, col, step=.34, w=.045):
        """Running stitch along a polyline."""
        for a, b in zip(pts, pts[1:]):
            l = math.hypot(b[0] - a[0], b[1] - a[1]); n = max(1, round(l / step))
            for i in range(n):
                p, q = (i + .2) / n, (i + .8) / n
                s.line((a[0] + (b[0] - a[0]) * p, a[1] + (b[1] - a[1]) * p), (a[0] + (b[0] - a[0]) * q, a[1] + (b[1] - a[1]) * q), w, col, satin=False)
    def pile(s, seed, amount=.34, relief=1.0):
        """The finished picture as short plush: strands in the colour, and the tufts lit from the far left."""
        h, w = s.x.shape; n = 1024 * FINE['pixels']; f, tuft = fur(n, seed, .5, (210, 360), 16, (22, 60)); b = f * .30 + tuft * .28; lit = np.clip((np.roll(b, 2, 1) - np.roll(b, -2, 1) + np.roll(b, 2, 0) - np.roll(b, -2, 0)) * -relief, -.12, .12)
        lum = np.tile(1 + amount * (f - .55) + lit, (h // n + 1, w // n + 1))[:h, :w, None]; return s.rgb * lum

CREAM, INK = (.82, .77, .66), (.15, .13, .13)
def tex_field():
    """Pitch of combed plush: mown stripes are the same green brushed the other way, lines and emblem in cream pile."""
    p = Paint(26, 11.4, (.30, .39, .22))
    for i in range(0, 11, 2): p.rect(-11 + 2 * i, -9 + 2 * i, -9, 9, (.345, .44, .255), satin=False)
    for s, c, c2 in ((-1, natural(TEAM1), (.12, .19, .33)), (1, natural(TEAM2), (.36, .12, .10))):
        p.rect(min(s * 11, s * 14), max(s * 11, s * 14), -9, 9, c, satin=False)
        for i in range(-3, 4): p.line((s * 11.2, i * 1.7 + .55), (s * 12.0, i * 1.7 - .25), .42, c2, satin=False); p.line((s * 12.0, i * 1.7 - .25), (s * 12.7, i * 1.7 + .45), .42, c2, satin=False)
        p.stitches([(s * 12.8, -5.5), (s * 12.8, 5.5)], CREAM)
    for x in (-11, -6.5, 0, 6.5, 11): p.rect(x - .06, x + .06, -5.5, 5.5, CREAM, satin=False)
    p.stitches([(-12.8, -5.5), (12.8, -5.5)], CREAM); p.stitches([(-12.8, 5.5), (12.8, 5.5)], CREAM)
    a = np.arctan2(p.x, p.z); r = np.hypot(p.x, p.z); p.put(r - 1.9, CREAM); p.put(np.maximum(np.abs(r - 1.70) - .025, (np.abs((a * 40 / 2 / math.pi) % 1 - .5) - .32) * .3), (.50, .33, .20), satin=False)
    p.bomb(-.18, .26, .74, INK); return p.pile(51), None

def tex_ice():
    """Clean polished ice: one cool tone with a few hairline skate marks, rink lines under the surface."""
    p = Paint(34, 16, (.53, .60, .64)); red, blue, white = (.54, .18, .17), (.17, .29, .48), (.83, .85, .85)
    for s in (-1, 1):
        d = np.maximum(np.hypot(p.x - s * 12.5, p.z) - 2.7, (p.x - s * 12.5) * s)
        p.put(d, (.40, .50, .61) if s < 0 else (.56, .46, .47), satin=False); p.put(np.abs(d) - .06, white, satin=False)
        p.rect(s * 12.75 - .215, s * 12.75 + .215, -1.5, 1.5, natural(TEAM1 if s < 0 else TEAM2), satin=False)
        p.rect(s * 5.6 - .15, s * 5.6 + .15, -8, 8, blue, satin=False)
        for z in (-4.6, 4.6):
            p.ring(s * 9.0, z, 1.8, .11, red, satin=False); p.cross(s * 9.0, z, .24, .10, red); p.disc(s * 3.5, z, .2, red, satin=False)
    p.rect(-.15, .15, -8, 8, red, satin=False); p.stitches([(0, -8), (0, 8)], white, step=.5, w=.08)
    p.disc(0, 0, 2.5, white, satin=False); p.disc(0, 0, 2.28, (.18, .29, .43), satin=False)
    for i in range(6):
        a = i * math.pi / 3; c, s_ = math.cos(a), math.sin(a); p.line((0, 0), (1.95 * c, 1.95 * s_), .13, white, satin=False)
        for k in (-1, 1): b = a + k * math.pi / 3; p.line((1.2 * c, 1.2 * s_), (1.2 * c + .5 * math.cos(b), 1.2 * s_ + .5 * math.sin(b)), .11, white, satin=False)
    rng = random.Random(4)
    for _ in range(90):
        x, z, a, l = rng.uniform(-16, 16), rng.uniform(-7.5, 7.5), rng.uniform(0, 3.14), rng.uniform(.8, 3.0); p.line((x, z), (x + l * math.cos(a), z + l * math.sin(a)), .018, (.92, .95, .96), alpha=.28, satin=False)
    h, w = p.x.shape; return p.rgb * (1 + .07 * (fbm(w, h, 1.9, 54) - .5))[..., None], None

# The race track: two straights joined by half circles (same numbers as scenes/arenas/arena_lake.tscn). Radii of its
# outer and inner edge, half the length of a straight; kerb width and height, island height, segments round it.
TRACK_OUT, TRACK_IN, TRACK_L, KERB, KERB_H, ISLE_H, TRACK_N = 7.0, 3.2, 4.2, .4, .6, .55, 48
TRACK_MID = (TRACK_OUT + TRACK_IN) / 2; TRACK_CAP = math.pi * TRACK_MID; TRACK_LAP = 2 * TRACK_CAP + 4 * TRACK_L
LAKE_PINES = ((-6.5, -.9, 1.0), (-5.9, 1.45, .8), (-3.2, -2.35, .75), (6.55, -.55, 1.05), (6.35, 1.35, .8))      # x, z, size
# on the island besides; the scene has a collision shape for each: igloo (x, z, radius, height), drifts (x, z, half sizes)
IGLOO, DRIFTS = (-4.7, -.7, 1.22, 1.12), ((-2.7, 2.36, .70, .16, .28), (1.9, -2.42, .80, .18, .28), (5.75, -.15, .45, .15, .30))
LOGS, SLED, BALLS, LAMPS = (4.9, -1.55), (4.9, 1.05), (3.35, -2.35), ((-3.75, 2.25), (3.6, 2.35))
def island_decor(snow):
    y0 = ISLE_H; timber, bark = (.55, .38, .25), (.40, .27, .18)
    # igloo: rows of plush blocks on a dark dome, the door toward the front
    x, z, r, h = IGLOO; c = Vector((x, y0, z)); door = math.radians(62); shade = (.50, .54, .58)
    lathe(G, c, [(r * .90, 0), (r * .86, h * .38), (r * .66, h * .70), (r * .36, h * .89), (1e-4, h * .95)], shade, 12, 'terry')
    for k, (n, lo, hi) in enumerate(((11, 0, .27), (11, .27, .53), (8, .53, .77), (4, .77, .97))):
        a0, a1 = [math.asin(v) for v in (lo, hi)]; m = (a0 + a1) / 2
        for i in range(n):
            t = 2 * math.pi * (i + .5 * (k % 2)) / n + door
            if k < 2 and abs((t - door + math.pi) % (2 * math.pi) - math.pi) < .42: continue
            out = Vector((math.cos(t) * math.cos(m), math.sin(m), math.sin(t) * math.cos(m))); w = 2 * math.pi * r * math.cos(m) / n - .035; rot = Matrix.Rotation(-t + math.pi / 2, 3, 'Y') @ Matrix.Rotation(-m, 3, 'X')
            slab(G, c + Vector((out.x * r * .93, out.y * h * .93, out.z * r * .93)), (w, r * (a1 - a0) * .96, .20), snow, 'terry', .06, 1, rot, var=.03)
    ball(G, c + Vector((0, h * .97, 0)), (.30, .085, .30), snow, 'terry', 10, 5)      # the cap
    f = Vector((math.cos(door), 0, math.sin(door))); s = Vector((-f.z, 0, f.x)); turn = Matrix.Rotation(-door + math.pi / 2, 3, 'Y')
    for i in range(5):                                               # the arch over the door
        t = math.pi * (i + .5) / 5; p = c + f * (r + .12) + s * (.42 * math.cos(t)) + Vector((0, .60 * math.sin(t) + .02, 0))
        slab(G, p, (.24, .30, .50), snow, 'terry', .06, 1, turn @ Matrix.Rotation((t - math.pi / 2) * (1 if (turn @ Vector((1, 0, 0))).dot(s) > 0 else -1) * 1.0 + math.pi / 2, 3, 'Z'), var=.03)
    q = [c + f * (r + .10) + s * (.36 * math.cos(math.pi * i / 8)) + Vector((0, .55 * math.sin(math.pi * i / 8), 0)) for i in range(9)]
    G.add(q, [list(range(9)) if (q[1] - q[0]).cross(q[4] - q[0]).dot(f) > 0 else list(range(8, -1, -1))], 'terry', (.10, .11, .13), UV['terry'], False, ao=.8)
    # firewood
    def log(a, b, r, end=(.74, .60, .44)):
        a, b = Vector(a), Vector(b); bar(G, a, b, r, vary(bark, .12), 8, 'terry'); d = (b - a).normalized(); w = Vector((0, 1, 0)); u = d.cross(w)
        for p, e in ((a, -1), (b, 1)): n = more(8); G.add([p + (u * math.cos(e * 2 * math.pi * i / n) + w * math.sin(-e * 2 * math.pi * i / n)) * r * .985 for i in range(n)], [list(range(n))], 'terry', end, UV['terry'], False, ao=.6)
    x, z = LOGS
    for k in range(3):
        for i in range(3 - k): log((x - .72 + R.uniform(-.05, .05), y0 + .20 + k * .33, z + (i - (2 - k) / 2) * .40), (x + .72 + R.uniform(-.05, .05), y0 + .20 + k * .33, z + (i - (2 - k) / 2) * .40), .20)
    # sled with presents
    x, z = SLED
    for e in (-1, 1):
        for a, b in (((-.85, .06), (.75, .06)), ((.75, .06), (.98, .20)), ((.98, .20), (.98, .40))): bar(G, (x + a[0], y0 + a[1], z + e * .32), (x + b[0], y0 + b[1], z + e * .32), .045, RUST, 6, 'knit')
        for px in (-.6, .45): bar(G, (x + px, y0 + .06, z + e * .32), (x + px, y0 + .24, z + e * .32), .035, RUST, 5, 'knit')
    for i in range(4): slab(G, (x - .03, y0 + .26, z + (i - 1.5) * .21), (1.66, .06, .185), timber, 'terry', .02, var=.08)
    for px, pz, w, h_, d, c1, c2 in ((-.48, .02, .60, .46, .56, SLATE, BONE), (.24, -.12, .52, .36, .44, RUST, BONE), (-.40, .04, .36, .28, .36, OCHRE, RUST)):
        y = y0 + .29 + (.46 if c1 == OCHRE else 0); o = Vector((x + px, y + h_ / 2, z + pz)); slab(G, o, (w, h_, d), c1, 'knit', .035, 1, var=0)
        slab(G, o, (w + .02, h_ + .02, .09), c2, 'knit', .012, var=0); slab(G, o, (.09, h_ + .02, d + .02), c2, 'knit', .012, var=0)
        for e in (-1, 1): ball(G, o + Vector((e * .07, h_ / 2 + .035, 0)), (.075, .045, .045), c2, 'knit', 6, 3)
    x, z = BALLS                                                     # snowballs ready to throw
    for dx, dy, dz in ((-.25, 0, .12), (.25, 0, .14), (0, 0, -.28), (0, .38, 0)): ball(G, (x + dx, y0 + .24 + dy, z + dz), (.25, .25, .25), snow, 'terry', 9, 6)
    for x, z in LAMPS:                                               # lanterns on posts
        bar(G, (x, y0, z), (x, y0 + 1.15, z), .055, timber, 6, 'terry'); lathe(G, (x, y0, z), [(.20, 0), (.17, .08), (.07, .13)], snow, 8)
        slab(G, (x, y0 + 1.18, z), (.30, .05, .30), bark, 'terry', .015, var=0); slab(G, (x, y0 + 1.35, z), (.23, .30, .23), (.95, .74, .38), 'knit', .03, var=0); lathe(G, (x, y0 + 1.50, z), [(.22, 0), (.23, .03), (.10, .15), (1e-4, .20)], bark, 8, 'terry')
    for x, z, a, b, d in DRIFTS: ball(G, (x, y0, z), (a, b, d), snow, 'terry', 12, 6)

def oval(m, r):
    """Point at distance r from the middle axis, m metres round from the start line (front middle) toward +x, measured along the middle of the track."""
    m %= TRACK_LAP; L, C = TRACK_L, TRACK_CAP
    if m <= L: return (m, r)
    if m <= L + C: a = (m - L) / TRACK_MID; return (L + r * math.sin(a), r * math.cos(a))
    if m <= 3 * L + C: return (2 * L + C - m, -r)
    if m <= 3 * L + 2 * C: a = (m - 3 * L - C) / TRACK_MID; return (-L - r * math.sin(a), -r * math.cos(a))
    return (m - TRACK_LAP, r)
def track(m, lane): return oval(m, TRACK_MID + lane * (TRACK_OUT - TRACK_IN) / 2)     # lane from -1 (inside) to 1 (outside)
# where the segments meet: 8 on each straight, 16 round each end
TRACK_CUTS = [TRACK_L * i / 4 for i in range(4)] + [TRACK_L + TRACK_CAP * i / 16 for i in range(16)] + [TRACK_L + TRACK_CAP + TRACK_L * i / 4 for i in range(8)] \
    + [3 * TRACK_L + TRACK_CAP + TRACK_CAP * i / 16 for i in range(16)] + [3 * TRACK_L + 2 * TRACK_CAP + TRACK_L * i / 4 for i in range(4)]

def tex_lake():
    """Black ice under a thin frost: deep blue-grey with cloudy depth, branching cracks, skate marks, and the race markings."""
    p = Paint(23, 15.4, (.44, .53, .58)); h, w = p.x.shape; white, red = (.84, .87, .87), (.56, .19, .17)
    deep = smooth(.25, .85, fbm(w, h, 2.1, 71))[..., None]; p.rgb = p.rgb * (1 - .55 * deep) + np.array([.31, .42, .49]) * .55 * deep
    frost = smooth(.55, 1, fbm(w, h, 1.5, 72))[..., None] * .30; p.rgb = p.rgb * (1 - frost) + np.array([.72, .78, .80]) * frost
    rng = random.Random(9)
    def crack(x, z, a, l, wide, depth=0):
        for _ in range(max(2, int(l / .45))):
            a += rng.uniform(-.38, .38); q = (x + .45 * math.cos(a), z + .45 * math.sin(a)); p.line((x, z), q, wide, (.80, .87, .89), alpha=.42, satin=False); x, z = q
            if depth < 2 and rng.random() < .22: crack(x, z, a + rng.choice((-1, 1)) * rng.uniform(.5, 1.1), l * .45, wide * .65, depth + 1)
    for _ in range(26): crack(*track(rng.uniform(0, TRACK_LAP), rng.uniform(-1, 1)), rng.uniform(0, 6.28), rng.uniform(1.5, 4.5), .034)
    for _ in range(150):                                             # skates run along the track
        a, lane, d = rng.uniform(0, TRACK_LAP), rng.uniform(-.85, .85), rng.uniform(.6, 2.0); dl = rng.uniform(-.25, .25)
        for i in range(4): p.line(track(a + d * i / 4, lane + dl * i / 4), track(a + d * (i + 1) / 4, lane + dl * (i + 1) / 4), .018, (.90, .94, .95), alpha=.30, satin=False)
    for lane in (-.93, .93):                                         # edge lines
        q = [track(TRACK_LAP * i / 240, lane) for i in range(241)]
        for a, b in zip(q, q[1:]): p.line(a, b, .07, white, alpha=.75, satin=False)
    arrows = [TRACK_LAP * (i + .5) / 10 for i in range(9)]           # arrows the way round, between the dashes of the middle line
    for a in arrows: t = track(a + .42, 0); p.line(track(a - .36, -.26), t, .15, white, alpha=.6, satin=False); p.line(track(a - .36, .26), t, .15, white, alpha=.6, satin=False)
    n = 48
    for i in range(n):
        a = TRACK_LAP * (i + .5) / n
        if min(abs(a - b) for b in arrows) > .95 and .9 < a < TRACK_LAP - 3.4: p.line(track(a - .27, 0), track(a, 0), .10, (.83, .70, .47), alpha=.9, satin=False); p.line(track(a, 0), track(a + .27, 0), .10, (.83, .70, .47), alpha=.9, satin=False)
    for a in (-1.2, -2.6):                          # starting places, as in mode_race.gd
        for lane in (-.72, -.24, .24, .72):
            f = [track(a + .46, lane + e) for e in (-.19, .19)]; b = [track(a - .17, lane + e) for e in (-.19, .19)]
            for u, v in ((f[0], f[1]), (f[0], b[0]), (f[1], b[1])): p.line(u, v, .06, white, alpha=.85, satin=False)
    z0, z1 = TRACK_IN, TRACK_OUT; p.rect(-.42, .42, z0, z1, white, satin=False); q = (z1 - z0) / 11
    for i in range(11):
        for k in (0, 1):
            if (i + k) % 2: p.rect(-.42 + .42 * k, .42 * k, z0 + q * i, z0 + q * (i + 1), (.15, .15, .17), satin=False)
    for x in (-.47, .47): p.rect(x - .04, x + .04, z0, z1, red, satin=False)
    return p.rgb * (1 + .06 * (fbm(w, h, 1.9, 54) - .5))[..., None], None

SHROOM_R, LOBES = .78, 12      # the rim sits at this fraction of the half texture; the rolled edge uses the rest
def tex_cushion():
    """Top of a plush pincushion: twelve gathered segments, thread over each seam, a leather patch and a button in the middle."""
    n = 1024 * FINE['pixels']; u, v = np.meshgrid((np.arange(n) + .5) / n * 2 - 1, (np.arange(n) + .5) / n * 2 - 1)
    r = np.hypot(u, v) / SHROOM_R; a = np.arctan2(v, u); seg = (a / (2 * math.pi) * LOBES) % 1; off = np.abs(seg - .5)          # .5 on a seam
    d = (.5 - off) * 2 * math.pi / LOBES * np.maximum(r, .02)
    puff = 1 - np.exp(-d / .045); seam = np.exp(-(d / .008) ** 2); f, tuft = fur(n, 55, .5, (170, 300), 18, (30, 60))
    pleat = .5 + .5 * np.cos(seg * 2 * math.pi * 5); pleat *= smooth(.75, 1.15, r)
    lum = .62 + .20 * puff + .26 * f + .10 * (tuft - .5) - .07 * pleat
    rgb = np.array([.50, .175, .145]) * warm(lum)
    thread = np.clip(1 - np.abs(d) / .0075, 0, 1) * (((r * 26) % 1) < .7) * (r > .3); rgb = rgb * (1 - .45 * seam[..., None]); rgb = rgb * (1 - thread[..., None]) + np.array([.84, .74, .55]) * thread[..., None]
    hem = .27 + 0 * a; leaf = np.clip((hem - r) / .006, 0, 1)[..., None]; rim = np.exp(-((r - hem) / .012) ** 2)[..., None]
    edge = (np.abs(r - .235) < .0045) * ((a * 32 / 2 / math.pi) % 1 < .62); rgb = rgb * (1 - .45 * rim)
    grain = np.clip(np.abs(band(n, 70, 120, 57) - .5) * 6, 0, 1); cloth = np.array([.50, .34, .21]) * (.88 + .12 * grain)[..., None]; cloth = np.where(edge[..., None], np.array([.84, .74, .55]), cloth)
    rgb = rgb * (1 - leaf) + cloth * leaf
    btn = np.clip((.075 - r) / .006, 0, 1)[..., None]; hole = np.minimum(np.hypot(np.abs(u) - .02, np.abs(v) - .02), 1) < .010
    rgb = rgb * (1 - btn) + np.array([.20, .15, .13]) * (1 - .6 * hole[..., None]) * btn
    return rgb, normal_map((puff * .7 - seam * .3 - pleat * .25) * (1 - leaf[..., 0]) + f * .05 + tuft * .10 + leaf[..., 0] * .85, 7)

def twill(n, ribs, seed):
    """Denim weave at toy scale (each 0..1): soft diagonal twill lines that come and go, horizontal slubs, and a
    heathered mix of dark warp and light weft flecks, as on real jeans."""
    u, v = np.meshgrid((np.arange(n) + .5) / n, (np.arange(n) + .5) / n)
    wave = fbm(n, n, 1.3, seed + 2, (6, 6)) * .35                     # the lines wander a little
    rib = .5 + .5 * np.sin(2 * np.pi * ((u + v) * ribs + wave)); rib = rib * (.35 + .65 * smooth(.25, .75, fbm(n, n, 1.0, seed + 3)))
    slub = fbm(n, n, 1.2, seed, (1, 14)); heather = fbm(n, n, .15, seed + 4); fleck = smooth(.70, .88, fbm(n, n, .2, seed + 1))
    return rib, slub, fleck, heather

def tex_rock():
    """Sleeper stone with a denim surface: the stone's grey mottling and ochre stains, woven like jeans."""
    n = 512 * FINE['pixels']; big, stain = fbm(n, n, 1.6, 81), fbm(n, n, 1.4, 83); rib, slub, fleck, heather = twill(n, 7, 85); ochre = smooth(.68, .86, stain)
    lum = np.clip(.62 + .14 * (big - .5) + .16 * (rib - .5) + .10 * (slub - .5) + .12 * (heather - .5), .05, 1)
    rgb = np.dstack([lum, lum, lum * 1.02]) * (1 - .35 * ochre[..., None]) + np.array([.70, .56, .36]) * (.35 * ochre[..., None] * lum[..., None] / .62)
    w = (fleck * .22)[..., None]; return rgb * (1 - w) + np.array((.86, .86, .86)) * w, normal_map(big * .2 + rib * .45 + slub * .1 + heather * .1, 3)

def tex_gravel():
    """Track ballast: tileable bed of rounded pebbles of different sizes, greys with some beige and brown, dark gaps;
    each pebble's surface woven like denim."""
    n = 512 * FINE['pixels']; rng = np.random.default_rng(91); P = 64
    u, v = np.meshgrid((np.arange(n) + .5) / n, (np.arange(n) + .5) / n)
    f1, f2, idx = np.full((n, n), 9.), np.full((n, n), 9.), np.zeros((n, n), int)
    for i in range(P):
        px, py, ang, asp, size = *rng.uniform(0, 1, 2), rng.uniform(0, math.pi), rng.uniform(1, 1.7), rng.uniform(.7, 1.35)
        dx = u - px; dx -= np.round(dx); dy = v - py; dy -= np.round(dy); ca, sa = math.cos(ang), math.sin(ang)
        d = np.hypot(dx * ca + dy * sa, (-dx * sa + dy * ca) * asp) / size
        near = d < f1; f2 = np.where(near, f1, np.minimum(f2, d)); idx = np.where(near, i, idx); f1 = np.minimum(f1, d)
    edge = f2 - f1; dome = np.clip(edge / .07, 0, 1) ** .45; gap = 1 - smooth(.0, .012, edge)
    lit = np.clip(.5 + 2.2 * (np.roll(dome, -2, 0) - np.roll(dome, 2, 0) + np.roll(dome, -2, 1) - np.roll(dome, 2, 1)), 0, 1)   # light from the top left
    tones = np.array([(.62, .62, .62), (.54, .55, .57), (.70, .69, .66), (.60, .56, .50), (.47, .48, .52), (.72, .66, .56), (.50, .49, .49), (.66, .60, .58), (.58, .59, .60)])
    tone = tones[rng.integers(len(tones), size=P)][idx]; rib, slub, fleck, heather = twill(n, 10, 95)
    rgb = tone * (.46 + .26 * dome + .20 * (lit - .5) + .14 * rib + .08 * (slub - .5) + .10 * (heather - .5))[..., None] * (1 - .42 * gap)[..., None]
    w = (fleck * .18 * (1 - gap))[..., None]; return rgb * (1 - w) + np.array((.86, .86, .86)) * w, normal_map(dome * 1.1 + rib * .35 + slub * .05, 4)

# name: (texture function or None, roughness)
MATERIALS = {'terry': (tex_terry, .95), 'patch': (tex_patch, .9), 'knit': (tex_knit, .95), 'yarn': (tex_yarn, .9), 'plastic': (None, .35), 'wood': (tex_wood, .55),
             'field': (tex_field, .95), 'satin': (tex_ice, .22), 'lake': (tex_lake, .20), 'water': (None, .10), 'cushion': (tex_cushion, .85), 'rock': (tex_rock, .9), 'gravel': (tex_gravel, .95)}

def material(name):
    if name in bpy.data.materials: return bpy.data.materials[name]
    fn, rough = MATERIALS[name]
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree
    b = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); b.inputs['Roughness'].default_value = rough; m.use_backface_culling = True
    vc = nt.nodes.new('ShaderNodeVertexColor'); vc.layer_name = 'Col'
    if fn is None: nt.links.new(vc.outputs['Color'], b.inputs['Base Color']); return m
    rgb, nrm = fn()
    ti = nt.nodes.new('ShaderNodeTexImage'); ti.image = image(name, rgb)
    mix = nt.nodes.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.blend_type = 'MULTIPLY'; mix.inputs[0].default_value = 1
    nt.links.new(ti.outputs['Color'], mix.inputs[6]); nt.links.new(vc.outputs['Color'], mix.inputs[7])
    nt.links.new(mix.outputs[2], b.inputs['Base Color'])
    if nrm is not None:
        tn = nt.nodes.new('ShaderNodeTexImage'); tn.image = image(name + '_normal', nrm, True)
        nm = nt.nodes.new('ShaderNodeNormalMap'); nt.links.new(tn.outputs['Color'], nm.inputs['Color'])
        nt.links.new(nm.outputs['Normal'], b.inputs['Normal'])
    return m

# ---- geometry (Godot space) ---------------------------------------------------------------------------
class Group:
    def __init__(s, name):
        s.name, s.bm, s.mats = name, bmesh.new(), []
        s.uv = s.bm.loops.layers.uv.new('UVMap'); s.col = s.bm.loops.layers.float_color.new('Col')
    def slot(s, name):
        if name not in s.mats: s.mats.append(name)
        return s.mats.index(name)
    def add(s, verts, faces, mat, tint, uv=None, shade=False, ao=.30):
        """ao: the darkest factor baked occlusion may reach (kept in the colour's alpha until the bake).
        faces: lists of vertex indices. uv: a function (point, normal) or a list per face.
        shade: False flat, True smooth, 'round' smooth with rounded colours, or a function (normal). mat/tint: a value, or a function (face, normal) / (point, normal)."""
        vs = [s.bm.verts.new(v) for v in verts]; made = []
        for fi, f in enumerate(faces):
            try: bf = s.bm.faces.new([vs[i] for i in f])
            except ValueError: continue
            bf.normal_update(); n = bf.normal.copy(); bf.smooth = bool(shade(n) if callable(shade) else shade); made.append((bf, n, fi))
            bf.material_index = s.slot(mat(bf, n) if callable(mat) else mat)
        if shade == 'round':                                         # colour follows the rounded surface, not the facets
            for v in vs: v.normal_update()
        for bf, n, fi in made:
            for li, l in enumerate(bf.loops):
                c = tint(l.vert.co, l.vert.normal if shade == 'round' else n) if callable(tint) else tint
                l[s.col] = (*[max(0, x) ** 2.2 for x in (c if mat in ('field', 'satin', 'cushion', 'lake') else natural(c))], ao(l.vert.co, n) if callable(ao) else ao)
                if uv: l[s.uv].uv = uv[fi][li] if isinstance(uv, list) else uv(l.vert.co, n)
G = B = None       # the arena group and the backdrop group of the current build
R = random.Random(7)

def box_uv(p, n, k=1.3):
    """Plain box projection, for fabrics that tile (k metres per repeat)."""
    i = max(range(3), key=lambda j: abs(n[j])); a, b = [p[j] for j in range(3) if j != i]; return (a / k, b / k)
def uv_knit(p, n):
    i = max(range(3), key=lambda j: abs(n[j])); return (p.z / 1.2, p.x / 1.2) if i == 1 else (p.x / 1.2, p.y / 1.2) if i == 2 else (p.z / 1.2, p.y / 1.2)
UV = {'rock': lambda p, n: box_uv(p, n, 1.0), 'gravel': lambda p, n: box_uv(p, n, 1.4), 'terry': box_uv, 'knit': uv_knit, 'yarn': lambda p, n: box_uv(p, n, .9), 'plastic': None, 'water': None, 'wood': lambda p, n: box_uv(p, n, 3.2)}

def vary(c, a=.05):
    k = 1 + R.uniform(-a, a); w = R.uniform(-a, a) * .4; return (c[0] * (k + w), c[1] * k, c[2] * (k - w))
def patch_uv(u, v, q): return ((q % 2 + .012 + .976 * min(1, max(0, u))) / 2, (q // 2 + .012 + .976 * min(1, max(0, v))) / 2)

def slab(g, c, s, col, mat='patch', r=.12, seg=1, rot=None, q=None, var=.05):
    """Firm cushion or folded blanket: a box with a rolled edge. The big faces stay flat (and flat-shaded)."""
    c, s = Vector(c), Vector(s); r = min(r, min(s) * .45); bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1)
    for v in bm.verts: v.co = Vector([v.co[i] * s[i] for i in range(3)])
    bmesh.ops.bevel(bm, geom=list(bm.edges), offset=r, segments=seg + FINE['bevel'], affect='EDGES', profile=.5)
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4]); bm.verts.index_update(); bm.normal_update()
    m = rot or Matrix.Identity(3); inv = m.transposed(); col = vary(col, var); q = R.randrange(4) if q is None else q
    def uv(p, n):
        p, n = inv @ (p - c), inv @ n
        if mat != 'patch': return UV[mat](p + c, n)
        k = max(range(3), key=lambda i: abs(n[i])); a, b = [i for i in range(3) if i != k]; return patch_uv(p[a] / s[a] + .5, p[b] / s[b] + .5, q)
    g.add([m @ v.co + c for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], mat, col, uv if UV.get(mat, 1) else None,
          lambda n: max(abs(x) for x in inv @ n) < .999); bm.free()

def block(g, c, s, col, mat, jag=0., yaw=0.):
    """A plain box without its bottom (stone laid on the ground), flat faces; jag lifts the top corners unevenly."""
    c, s = Vector(c), Vector(s); bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1); m = Matrix.Rotation(yaw, 3, 'Y')
    for v in bm.verts:
        v.co = Vector([v.co[i] * s[i] for i in range(3)])
        if v.co.y > 0: v.co.y += R.uniform(-jag, jag)
    bm.normal_update(); bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.normal.y < -.9], context='FACES'); bm.verts.index_update()
    g.add([m @ v.co + c for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], mat, col, UV.get(mat)); bm.free()

def rock(g, c, s, col, mat='rock'):
    """A lumpy stone: a jittered icosahedron (20 faces at every quality)."""
    c = Vector(c); bm = bmesh.new(); bmesh.ops.create_icosphere(bm, subdivisions=1, radius=1); m = Matrix.Rotation(R.uniform(0, 6.3), 3, 'Y')
    for v in bm.verts: v.co = Vector([v.co[i] * s[i] * R.uniform(.82, 1.12) for i in range(3)])
    bm.normal_update(); bm.verts.index_update()
    g.add([m @ v.co + c for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces], mat, col, UV.get(mat), 'round'); bm.free()

def puff(g, c, s, col, mat='patch', n=4, power=3.2, pinch=0., rot=None, q=None, var=.05):
    """Stuffed cushion: a superellipsoid on a cube grid; pinch draws the corners out like a sewn pillow."""
    n = more(n); c = Vector(c); m = rot or Matrix.Identity(3); col = vary(col, var); verts, faces, uvs, index = [], [], [], {}
    q = R.randrange(4) if q is None else q
    def vid(p):
        key = tuple(round(x * n) for x in p)
        if key not in index:
            v = Vector(p); l = sum(abs(x) ** power for x in v) ** (1 / power); e = v / l
            if pinch: e = Vector((v.x * (1 - .10 * pinch * (1 - v.z ** 2)), e.y * max(.16, ((1 - v.x ** 4) * (1 - v.z ** 4)) ** .5), v.z * (1 - .10 * pinch * (1 - v.x ** 2))))
            index[key] = len(verts); verts.append(m @ Vector([e[i] * s[i] / 2 for i in range(3)]) + c)
        return index[key]
    for k in range(3):
        for sg in (-1, 1):
            a, b = (k + 1) % 3, (k + 2) % 3
            for i in range(n):
                for j in range(n):
                    quad, uq = [], []
                    for di, dj in ((0, 0), (1, 0), (1, 1), (0, 1)):
                        p = [0, 0, 0]; p[k] = sg; p[a] = -1 + 2 * (i + di) / n; p[b] = -1 + 2 * (j + dj) / n
                        quad.append(vid(p)); uq.append(patch_uv((i + di) / n, (j + dj) / n, q))
                    if sg < 0: quad.reverse(); uq.reverse()
                    faces.append(quad); uvs.append(uq)
    g.add(verts, faces, mat, col, uvs if mat == 'patch' else UV[mat], 'round')

def weld(verts, faces):
    """Merge the points that meet at a pole, so closed caps are triangles instead of zero-width quads."""
    key = {}; ids = [key.setdefault(tuple(round(x, 3) for x in v), i) for i, v in enumerate(verts)]; out = []
    for f in faces:
        q = list(dict.fromkeys(ids[i] for i in f))
        if len(q) > 2: out.append(q)
    used = sorted({i for f in out for i in f}); new = {o: k for k, o in enumerate(used)}
    return [verts[i] for i in used], [[new[i] for i in f] for f in out]

def curve(prof):
    """The finer versions draw a rounded profile as a curve through its points (Catmull-Rom, kept off the axis)."""
    steps = {'low': 1, 'medium': 2, 'high': 3}[QUALITY]; out = []
    for i in range(len(prof) - 1):
        p0, p1, p2, p3 = (prof[min(max(i + k, 0), len(prof) - 1)] for k in (-1, 0, 1, 2))
        for k in range(steps):
            t = k / steps; q = [.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3) for a, b, c, d in zip(p0, p1, p2, p3)]
            out.append((max(1e-4, q[0]), q[1]) if k else p1)
    return out + [prof[-1]]

def lathe(g, c, prof, col, n=12, mat='terry', uv=None, squash=1., shade='round', lobes=0, depth=0.):
    """Surface of revolution from (radius, y) points listed bottom to top; lobes gathers it like a pumpkin."""
    n = more(n)
    if shade == 'round': prof = curve(prof)
    c = Vector(c); verts, faces = [], []
    for r, y in prof:
        for i in range(n):
            a = 2 * math.pi * i / n; k = r * (1 - depth * (1 - abs(math.sin(a * lobes / 2)) ** .6) if lobes else 1); verts.append(c + Vector((k * math.cos(a), y, k * math.sin(a) * squash)))
    for j in range(len(prof) - 1):
        for i in range(n): k = (i + 1) % n; faces.append([j * n + k, j * n + i, (j + 1) * n + i, (j + 1) * n + k])
    g.add(*weld(verts, faces), mat, col, uv or UV[mat], shade)

def ball(g, c, s, col, mat='terry', n=10, m=6, rot=None):
    """Ellipsoid with half sizes s."""
    n, m = more(n), more(m)
    c = Vector(c); w = rot or Matrix.Identity(3); verts, faces = [], []
    for j in range(m + 1):
        t = math.pi * j / m; r = max(1e-4, math.sin(t))
        for i in range(n): a = 2 * math.pi * i / n; verts.append(c + w @ Vector((r * math.cos(a) * s[0], -math.cos(t) * s[1], r * math.sin(a) * s[2])))
    for j in range(m):
        for i in range(n): k = (i + 1) % n; faces.append([j * n + k, j * n + i, (j + 1) * n + i, (j + 1) * n + k])
    if mat == 'yarn':                                                # strands run round the ball, not across box seams
        wrap = [[(i / n * 8, j / m * 4) for i, j in ((i + 1, j), (i, j), (i, j + 1), (i + 1, j + 1))] for j in range(m) for i in range(n)]
        g.add(verts, faces, mat, col, wrap, 'round'); return
    g.add(*weld(verts, faces), mat, col, UV[mat], 'round')

def bar(g, a, b, r, col, n=4, mat='plastic', r2=None, thread=False):
    if not thread: n = more(n)                                       # nobody sees how round a net's strings are
    a, b = Vector(a), Vector(b); d = b - a; q = Vector((0, 1, 0)).rotation_difference(d.normalized()).to_matrix(); verts, faces = [], []
    for e, rr in ((a, r), (b, r if r2 is None else r2)):
        for i in range(n): t = 2 * math.pi * (i + .5) / n; verts.append(e + q @ Vector((rr * math.cos(t), 0, rr * math.sin(t))))
    for i in range(n): j = (i + 1) % n; faces.append([j, i, n + i, n + j])
    g.add(verts, faces, mat, col, UV[mat], 'round' if n > 4 else False)

def sheet(g, x0, x1, z0, z1, y, mat):
    """Flat ground with one texture stretched over it (far side at the top of the image)."""
    g.add([(x0, y, z0), (x0, y, z1), (x1, y, z1), (x1, y, z0)], [[0, 1, 2, 3]], mat, (1, 1, 1), lambda p, n: ((p.x - x0) / (x1 - x0), (z1 - p.z) / (z1 - z0)))

def quilt(g, x0, x1, z0, z1, nx, nz, cols, h=None, bulge=0., skip=None, ao=.8, q=None):
    """Patchwork of nx x nz cells. h(x, z) gives the height; bulge raises each patch's middle."""
    h = h or (lambda x, z: 0.); dx, dz = (x1 - x0) / nx, (z1 - z0) / nz
    for k in range(nz):
        for i in range(nx):
            a, b, c, d = x0 + dx * i, x0 + dx * (i + 1), z0 + dz * k, z0 + dz * (k + 1)
            if skip and skip(a, b, c, d): continue
            kind = R.randrange(4) if q is None else q; col = cols[(i + k) % len(cols)]; vs = [(a, h(a, c), c), (a, h(a, d), d), (b, h(b, d), d), (b, h(b, c), c)]
            uv = [patch_uv(*t, kind) for t in ((0, 1), (0, 0), (1, 0), (1, 1))]
            if bulge and QUALITY != 'low':                            # the finer versions swell in a curve instead of a point
                k2 = {'medium': 2, 'high': 4}[QUALITY]; pt, tx = [], []
                for w in range(k2 + 1):
                    for e in range(k2 + 1):
                        u, v = e / k2, w / k2; y = (vs[0][1] * (1 - u) + vs[3][1] * u) * (1 - v) + (vs[1][1] * (1 - u) + vs[2][1] * u) * v
                        pt.append((a + dx * u, y + bulge * (1 - (2 * u - 1) ** 2) * (1 - (2 * v - 1) ** 2), c + dz * v)); tx.append(patch_uv(u, 1 - v, kind))
                fs = [[w * (k2 + 1) + e, (w + 1) * (k2 + 1) + e, (w + 1) * (k2 + 1) + e + 1, w * (k2 + 1) + e + 1] for w in range(k2) for e in range(k2)]
                g.add(pt, fs, 'patch', vary(col, .025), [[tx[i] for i in f] for f in fs], True, ao=ao)
            elif bulge:
                mx, mz = (a + b) / 2, (c + d) / 2; vs.append((mx, sum(v[1] for v in vs) / 4 + bulge, mz)); m = patch_uv(.5, .5, kind)
                g.add(vs, [[e, (e + 1) % 4, 4] for e in range(4)], 'patch', vary(col, .025), [[uv[e], uv[(e + 1) % 4], m] for e in range(4)], True, ao=ao)
            else: g.add(vs, [[0, 1, 2, 3]], 'patch', vary(col, .025), [uv], False, ao=ao)

def ground(g, x0, x1, z0, z1, nx, nz, col, mat, h, skip=None):
    """One unbroken floor or rug under everything (a grid, so that it can rise toward the back)."""
    pts = [(x0 + (x1 - x0) * i / nx, z0 + (z1 - z0) * k / nz) for k in range(nz + 1) for i in range(nx + 1)]; w = nx + 1; faces = []
    for k in range(nz):
        for i in range(nx):
            a = k * w + i
            if not (skip and skip(pts[a][0], pts[a + 1][0], pts[a][1], pts[a + w][1])): faces.append([a, a + w, a + w + 1, a + 1])
    used = sorted({i for f in faces for i in f}); new = {o: k for k, o in enumerate(used)}; size = {'wood': 6.5, 'terry': 3.0}[mat]
    g.add([(pts[i][0], h(*pts[i]), pts[i][1]) for i in used], [[new[i] for i in f] for f in faces], mat, col, lambda p, n: (p.x / size, p.z / size), 'round', ao=.62)

# ---- props -------------------------------------------------------------------------------------------
RUST, OCHRE, MOSS, SLATE, PLUM, CLAY = (.60, .21, .15), (.74, .52, .24), (.36, .47, .26), (.28, .41, .55), (.45, .26, .38), (.64, .38, .22)
BURLAP, SOOT, BONE, STEEL, WOOD = (.76, .58, .38), (.36, .23, .16), (.86, .79, .66), (.66, .68, .71), (.68, .45, .26)      # camel, chocolate, ivory
CLOTHS = [RUST, OCHRE, MOSS, SLATE, PLUM, CLAY]

def stuffing(g, c, s, col=(.58, .56, .54), flat=.7):
    """Grey wadding spilling out: a few overlapping tufts."""
    c = Vector(c); ball(g, c, (s, s * flat, s * .8), col, n=10, m=6)
    for dx, dy, k in ((-.95, -.15, .66), (.95, -.1, .72), (-.4, .3, .62), (.5, .32, .58)): ball(g, c + Vector((dx * s, dy * s, R.uniform(-.2, .25) * s)), (k * s, k * s * flat * 1.1, k * s * .8), col, n=8, m=5)

def yarn_ball(g, c, r, col, ground=None):
    """Yarn ball: a ball wound one way, with two bands of strands wound across it. ground(x, z): let a loose end lie on it."""
    c = Vector(c); ball(g, c, (r, r, r), col, 'yarn', 14, 8, Matrix.Rotation(R.uniform(-.5, .5), 3, 'Z') @ Matrix.Rotation(R.uniform(.2, .7), 3, 'X')); n = more(16); f = 8 / n
    for tilt in (R.uniform(.9, 1.2), R.uniform(-1.1, -.7)):
        rot = Matrix.Rotation(R.uniform(-.5, .5), 3, 'Y') @ Matrix.Rotation(tilt, 3, 'Z'); verts, faces, uvs = [], [], []
        for w, k in ((-.34, .965), (-.17, 1.035), (.17, 1.035), (.34, .965)):
            for i in range(n): a = 2 * math.pi * i / n; e = math.cos(math.asin(w)) * r * k; verts.append(c + rot @ Vector((math.cos(a) * e, w * r * 1.02, math.sin(a) * e)))
        for q in range(3):
            for i in range(n): k = (i + 1) % n; faces.append([q * n + k, q * n + i, (q + 1) * n + i, (q + 1) * n + k]); uvs.append([((i + 1) * f, q / 3), (i * f, q / 3), (i * f, (q + 1) / 3), ((i + 1) * f, (q + 1) / 3)])
        g.add(verts, faces, 'yarn', [x * 1.06 for x in col], uvs, 'round')
    if ground:
        lay = lambda x, z: Vector((x, ground(x, z) + r * .10 + .25, z)); a = .9; p = lay(c.x + r * .5, c.z + r * .6)
        for i in range(7): q = lay(p.x + math.cos(a) * r * .42, p.z + math.sin(a) * r * .42); bar(g, p, q, r * .06, col, 5, 'yarn'); p = q; a += .6 if i % 4 < 2 else -.6

def button(g, c, r, col, rot=None):
    m = rot or Matrix.Identity(3); c = Vector(c); n = more(16); t = r * .22
    prof = [(1e-4, 0), (r, 0), (r * 1.02, t * .6), (r * .92, t), (r * .74, t), (r * .68, t * .6), (1e-4, t * .6)]; verts, faces = [], []
    for rr, y in prof:
        for i in range(n): a = 2 * math.pi * i / n; verts.append(c + m @ Vector((rr * math.cos(a), y, rr * math.sin(a))))
    for j in range(len(prof) - 1):
        for i in range(n): k = (i + 1) % n; faces.append([j * n + k, j * n + i, (j + 1) * n + i, (j + 1) * n + k])
    g.add(*weld(verts, faces), 'plastic', col, None, False)
    for x in (-1, 1):
        for z in (-1, 1): o = c + m @ Vector((x * r * .22, t * .63, z * r * .22)); g.add([o + m @ Vector((r * .1 * math.cos(-i * math.pi / 3), 0, r * .1 * math.sin(-i * math.pi / 3))) for i in range(6)], [[0, 1, 2, 3, 4, 5]], 'plastic', [x_ * .35 for x_ in col])

def spool(g, c, r, h, col, n=14):
    """Thread spool: turned wooden ends, wound thread between."""
    t = h * .10; c = Vector(c); end = WOOD
    lathe(g, c, [(1e-4, 0), (r, 0), (r, t), (r * .74, t * 1.5)], end, n, 'wood', uv=lambda p, _: ((p.x + p.y * .4) / 5, p.z / 40 + .06), shade=False)
    lathe(g, c, [(r * .78, t * 1.2), (r * .90, h * .3), (r * .90, h * .7), (r * .78, h - t * 1.2)], col, n, 'yarn', uv=lambda p, _: ((p.x + p.z) / .9, p.y / .9))
    lathe(g, c, [(r * .74, h - t * 1.5), (r, h - t), (r, h), (1e-4, h)], end, n, 'wood', uv=lambda p, _: ((p.x + p.y * .4) / 5, p.z / 40 + .06), shade=False)
    lathe(g, c, [(r * .72, h + .01), (r * .68, h + .05), (r * .24, h + .05)], [min(1, x * 1.05) for x in col], n, 'terry', shade=False); lathe(g, c, [(r * .24, h + .05), (1e-4, h + .04)], (.16, .12, .12), n, 'plastic', shade=False)

def needle(g, c, h, lean=(0, 0), r=None, head=None):
    """A steel sewing needle stuck in the ground, its eye at the top; with head a pin with a round glass head."""
    c = Vector(c); d = Vector((lean[0], 1, lean[1])).normalized(); r = r or h * .022; t = c + d * h; bar(g, c, t, r * .75, STEEL, 6, r2=r)
    if head: ball(g, t, (r * 4.5,) * 3, head, 'plastic', 9, 6); return
    side = Vector((r * 1.1, 0, 0)); e = h * .13
    for k in (-1, 1): bar(g, t + side * k * .9, t + d * e + side * k * .9, r * .55, STEEL, 4)
    ball(g, t + d * e, (r * 1.7, r * 1.2, r * .8), STEEL, 'plastic', 6, 4); ball(g, t, (r * 1.7, r * 1.2, r * .8), STEEL, 'plastic', 6, 4)

def pine(g, c, h, col):
    """A stack of knitted cones on a stick."""
    c = Vector(c); bar(g, c, c + Vector((0, h * .5, 0)), h * .05, WOOD, 6, 'terry')
    for y, w in ((.22, .30), (.46, .24), (.68, .17)): lathe(g, c, [(1e-4, h * y), (h * w, h * (y + .02)), (h * w * .92, h * (y + .08)), (h * w * .35, h * (y + .27)), (1e-4, h * (y + .32))], col, 8, 'knit')

def bunting(a, b, sag, n, cols, w=.42, drop=.85):
    """A string of faded pennants from a to b."""
    a, b = Vector(a), Vector(b); pt = lambda t: a.lerp(b, t) - Vector((0, sag * (1 - (2 * t - 1) ** 2), 0)); side = (b - a).normalized() * w
    for i in range(n):
        p, q = pt(i / n), pt((i + 1) / n); bar(B, p, q, .025, BONE, 3); m = (p + q) / 2; d = Vector((0, -drop, 0)); c = cols[i % len(cols)]; u = [patch_uv(*t, i % 4) for t in ((0, 1), (.5, 0), (1, 1))]
        B.add([m - side, m + d, m + side], [[0, 1, 2], [2, 1, 0]], 'patch', c, [u, u[::-1]], False, ao=.9)

def stands(hx, hz, gap, colors, floor, mat, deep, k=1.):
    """Stuffed sacks piled round a pitch of half size hx, hz, across a dark trench, on one floor. k: cushion size."""
    ox, oz = hx + gap, hz + gap
    for s in (-1, 1):                                                # trench walls: fabric going down into the dark
        for a, b in (((-ox, s * oz), (ox, s * oz)), ((s * ox, -oz), (s * ox, oz))):
            v = [(a[0], -.25, a[1]), (b[0], -.25, b[1]), (b[0], -3, b[1]), (a[0], -3, a[1])]; f = [0, 1, 2, 3]
            nrm = (Vector(v[1]) - Vector(v[0])).cross(Vector(v[2]) - Vector(v[0])); G.add(v, [f if nrm.dot(Vector(v[0]) + Vector(v[1])) < 0 else f[::-1]], 'terry', lambda p, n: deep if p.y > -1 else [x * .25 for x in deep], UV['terry'], ao=.8)
    v = [(-ox, -3, -oz), (-ox, -3, oz), (ox, -3, oz), (ox, -3, -oz)]; G.add(v, [[0, 1, 2, 3]], 'terry', [x * .2 for x in deep], UV['terry'], ao=1)
    def row(n, a, b, y, s, pinch=.6, turn=0.):
        for i in range(n):
            t = (i + .5) / n; p = Vector(a).lerp(Vector(b), t); rot = Matrix.Rotation(turn + R.uniform(-.07, .07), 3, 'Y') @ Matrix.Rotation(R.uniform(-.05, .05), 3, 'Z')
            puff(B, (p.x, y + s[1] / 2, p.z), (s[0] * R.uniform(.98, 1.08), s[1], s[2]), colors[(i * 2 + row.k) % len(colors)], rot=rot, n=3, power=3.2)
        row.k += 1
    row.k = 0; n = round(2 * ox / (3.1 * k)); w = 2 * ox / n; m = round((2 * oz + .8) / (2.75 * k)); d = (2 * oz + .8) / m
    row(n, (-ox, 0, -oz - .95 * k), (ox, 0, -oz - .95 * k), -.45, (w, 1.25 * k, 1.9 * k)); row(n - 1, (-ox + w / 2, 0, -oz - 1.75 * k), (ox - w / 2, 0, -oz - 1.75 * k), -.45 + k, (w, 1.25 * k, 1.9 * k))
    for s in (-1, 1):
        row(m, (s * (ox + .95 * k), 0, -oz - .2), (s * (ox + .95 * k), 0, oz + .6), -.45, (d, 1.15 * k, 1.9 * k), turn=math.pi / 2)
        row(2, (s * (ox + 1.5 * k), 0, -oz - .4), (s * (ox + 1.5 * k), 0, -oz - .4 + 2 * d), -.45 + .9 * k, (d, 1.1 * k, 1.8 * k), turn=math.pi / 2)
    row(n, (-ox - .4, 0, oz + .85 * k), (ox + .4, 0, oz + .85 * k), -.95, (w * 1.03, .95, 1.7 * k))                # low in front: never hides the pitch
    ix, iz = ox + .02, oz + .02; cx, cz = ix / 5, iz / 2.5
    hill = lambda x, z: -.62 + max(0, -z - oz - 6.2) * .22 + max(0, abs(x) - ox - 4.9) * .12 + (.6 if mat == 'terry' else 0) * math.sin(x * .33 + 1) * math.sin(z * .4) * min(1, max(0, (max(abs(x) - ix, abs(z) - iz) - 1) / 4))
    ground(B, -ix - 6 * cx, ix + 6 * cx, -iz - 6 * cz, iz + 3 * cz, 22, 14, floor, mat, hill, skip=lambda a, b, c, d: a > -ix - .1 and b < ix + .1 and c > -iz - .1 and d < iz + .1)
    return hill

# ---- arenas -------------------------------------------------------------------------------------------
def football():
    """Pitch 26 x 11.4 (top y 0, 1 m thick, no walls: the edges drop). A felt play mat among cushions."""
    sheet(G, -13, 13, -5.7, 5.7, 0, 'field'); n = 13
    for s in (-1, 1):                                                # mat edge: a padded hem just under the felt
        for i in range(n): slab(G, (-13 + 26 * (i + .5) / n, -.50, s * 5.55), (26 / n - .01, .985, .3), (.30, .42, .22), 'patch', r=.06, seg=1, q=0, var=.02)
        for i in range(5): slab(G, (s * 12.85, -.50, -5.4 + 10.8 * (i + .5) / 5), (.3, .985, 2.15), TEAM1 if s < 0 else TEAM2, 'patch', r=.06, seg=1, q=0)
    hill = stands(13, 5.7, 1.1, [BURLAP, SOOT, CLAY, BONE, (.50, .30, .19)], (.50, .34, .23), 'wood', (.24, .16, .12))
    for x, z, r, h, c in ((-10.6, -11.4, 1.7, 4.6, RUST), (-6.6, -12.2, 1.4, 3.4, SOOT), (.2, -12, 1.8, 5.0, BURLAP), (6.4, -12.2, 1.5, 3.8, SLATE), (11.2, -11.4, 1.7, 4.4, OCHRE)): spool(B, (x, hill(x, z) - .1, z), r, h, c, 12)
    for x, z, h, l in ((-3.4, -11.6, 6.5, (.12, -.1)), (3.6, -12.4, 7.2, (-.16, -.1)), (-16.5, -12.5, 7, (.1, 0)), (17, -12, 6.6, (-.14, 0))): needle(B, (x, hill(x, z) - .5, z), h, l)
    for i, (x, z) in enumerate(((-20, -13), (-16, -17), (-10, -19), (-3, -20), (5, -19), (12, -18), (18, -15), (22, -10), (-23, -7), (-24, 1), (23, 2))): pine(B, (x, hill(x, z) - .2, z), R.uniform(4.6, 7), [(.23, .36, .22), (.30, .38, .21), (.18, .31, .25)][i % 3])

def hockey():
    """Satin ice 34 x 16 inside boards 0.2 thick and 0.7 high; goals are solid 1.5 x 1.3 x 3.75 boxes."""
    sheet(G, -17, 17, -8, 8, 0, 'satin'); white = (.84, .83, .80)
    for s in (-1, 1):                                                # boards: a striped knitted scarf
        n = 16
        for i in range(n): slab(G, (-17.2 + 34.4 * (i + .5) / n, .35, s * 8.1), (34.4 / n - .005, .7, .2), (TEAM1, white)[i % 2] if i < n / 2 else (white, TEAM2)[i % 2], 'knit', r=.03, var=0)
        for i in range(8): slab(G, (s * 17.1, .35, -8 + 16 * (i + .5) / 8), (.2, .7, 2 - .005), (TEAM1 if s < 0 else TEAM2) if i % 2 else white, 'knit', r=.03, var=0)
    for s, col in ((-1, TEAM1), (1, TEAM2)):
        f, b = s * 12.42, s * 13.92; w, h = 1.875, 1.3                 # goal: mouth at f, back at b; padded posts, yarn net
        for z in (-w + .08, w - .08):
            for i in range(5): bar(G, (f, h * i / 5, z), (f, h * (i + 1) / 5, z), .095, white if i % 2 else col, 6, 'terry')
            bar(G, (b, 0, z), (b, h, z), .06, white, 5, 'terry'); bar(G, (f, h - .06, z), (b, h - .06, z), .06, white, 5, 'terry'); bar(G, (f, .06, z), (b, .06, z), .06, white, 5, 'terry')
            ball(G, (f, h, z), (.15, .15, .15), OCHRE, n=8, m=5)
        for i in range(9): bar(G, (f, h - .05, -w + 2 * w * i / 9), (f, h - .05, -w + 2 * w * (i + 1) / 9), .095, white if i % 2 else col, 6, 'terry')
        for y in (h - .06, .06): bar(G, (b, y, -w), (b, y, w), .06, white, 5, 'terry')
        net, r, N = (.88, .86, .80), .024, 10
        for i in range(1, N): z = -w + 2 * w * i / N; bar(G, (b, 0, z), (b, h - .05, z), r, net, 3, thread=True); bar(G, (f, h - .05, z), (b, h - .05, z), r, net, 3, thread=True)
        for i in range(1, 4): bar(G, (b, h * i / 4, -w), (b, h * i / 4, w), r, net, 3, thread=True)
        for i in range(1, 5):
            x = f + (b - f) * i / 5; bar(G, (x, h - .05, -w), (x, h - .05, w), r, net, 3, thread=True)
            for z in (-w + .08, w - .08): bar(G, (x, 0, z), (x, h - .05, z), r, net, 3, thread=True)
        for i in range(1, 4):
            for z in (-w + .08, w - .08): bar(G, (f, h * i / 4, z), (b, h * i / 4, z), r, net, 3, thread=True)
    hill = stands(17.2, 8.2, .9, [(.62, .67, .72), (.24, .32, .44), BONE, SLATE, (.50, .33, .22)], (.50, .56, .63), 'terry', (.18, .24, .34), 1.4)
    for x, r, h, c in ((-14.4, 2.0, 5.6, SLATE), (-7.2, 1.7, 4.4, BONE), (0, 2.1, 6.0, RED), (7.2, 1.7, 4.6, PLUM), (14.4, 2.0, 5.4, (.24, .32, .44))): spool(B, (x, hill(x, -15) - .1, -15), r, h, c, 12)
    for x, h, l in ((-10.8, 8.5, (.1, -.12)), (3.4, 9.2, (-.12, -.1)), (10.9, 8, (.14, -.1))): needle(B, (x, hill(x, -15) - .5, -15), h, l)
    for i, (x, z) in enumerate(((-26.5, -15), (-19, -21), (-5, -23), (9, -23), (24, -17))): pine(B, (x, hill(x, z) - .2, z), R.uniform(6, 8), [(.22, .38, .36), (.66, .70, .73), (.22, .30, .44)][i % 3])

def bridgit():
    """Two decks 5.5 x 8 (x 4.5..10) joined by a span 9 x 2.4, tops at y 0. Stacks of folded jumpers and a knitted scarf."""
    cols = [RED, BONE, (.26, .28, .34)]; n = 14
    for i in range(n): slab(G, (-4.5 + 9 * (i + .5) / n, -.18, 0), (9 / n - .004, .36, 2.4), cols[i % 3], 'knit', r=.03, var=0)
    for s in (-1, 1):                                                # two giant needles carry the scarf
        bar(G, (-5.1, -.60, s * .8), (5.1, -.60, s * .8), .16, STEEL, 8, 'plastic')
        for i in range(27): x = -4.25 + 8.5 * i / 26; bar(G, (x, -.20, s * 1.19), (x + R.uniform(-.05, .05), -.95 - R.uniform(0, .15), s * 1.27), .05, cols[int((x + 4.5) / 9 * n) % 3], 3, 'yarn', r2=.075)
    for s, pal in ((-1, [(.70, .60, .46), OCHRE, RUST, CLAY]), (1, [(.36, .47, .58), PLUM, MOSS, BONE])):
        x, y = s * 7.25, 0.
        slab(G, (x, -.25, 0), (5.5, .5, 8), pal[0], 'knit', r=.07, seg=2); y = -.5
        for i, h in enumerate((.5, .85, .8, .95, .8, 1.0, .9, 1.0, .95, 1.0, 1.1)):                 # the pile keeps going down, a little untidy
            slab(G, (x + R.uniform(-.10, .10), y - h / 2, R.uniform(-.1, .1)), (5.4 + .06 * i, h - .02, 7.85 + .04 * i), pal[(i + 1) % 4], 'knit' if i % 3 else 'patch', r=.28, seg=2 if i < 5 else 1, rot=Matrix.Rotation(R.uniform(-.05, .05) if i else 0, 3, 'Y')); y -= h
    hill = lambda x, z: -9.8 + max(0, -z - 8) * .5
    ground(B, -35, 35, -32, 13, 14, 11, (.47, .32, .22), 'wood', hill)
    for x, z, r, c in ((-14, -11.5, 3.2, RUST), (-7.4, -16, 3.6, OCHRE), (.2, -12, 2.7, MOSS), (7.2, -16.5, 3.7, PLUM), (14.5, -12, 3.2, SLATE), (-20.5, -18, 3.8, SLATE), (21, -18.5, 3.8, CLAY), (-1.6, -22, 3.5, CLAY), (-15.5, 1.5, 1.9, MOSS), (16, .5, 2.0, RUST)):
        yarn_ball(B, (x, hill(x, z) + r * .9, z), r, c, hill if r < 2.6 else None)
        if r > 3:
            for k in (-1, 1): d = Vector((k * .55, 1, -.15)).normalized(); o = Vector((x, hill(x, z) + r * .9, z)); bar(B, o + d * r * .6, o + d * r * 1.75, r * .05, STEEL, 6, 'plastic'); ball(B, o + d * r * 1.8, (r * .12,) * 3, SOOT, 'plastic', 8, 5)
    for x, z, r, c in ((-2.6, -6, 1.2, SLATE), (2.5, -6.5, 1.4, RUST), (-12.2, -5.5, 1.1, OCHRE), (12.4, -6, 1.2, MOSS), (2.2, 3.5, 1.1, OCHRE), (-2.4, 4.5, 1.0, PLUM)): button(B, (x, hill(x, z) + .85, z), r, c, Matrix.Rotation(.35, 3, 'X'))

def rampage():
    """One terrace 15.6 x 0.6 x 4.25, top y 4.41: a tufted leather mattress on clean cotton wadding, hung in a dark blue room."""
    top = 4.41; pal = [(.72, .59, .45)]
    quilt(G, -7.68, 7.68, -2.0, 2.0, 12, 3, pal, lambda x, z: top, q=2)
    for s in (-1, 1):                                                # rolled hem, flush with the top
        for i in range(6): slab(G, (-7.8 + 15.6 * (i + .5) / 6, top - .3, s * 2.0), (2.59, .598, .25), (.36, .23, .16), 'terry', r=.07, var=.02)
        slab(G, (s * 7.67, top - .3, 0), (.26, .598, 3.75), (.36, .23, .16), 'terry', r=.07, var=.02)
        for i in range(13): ball(G, (-7.5 + 15 * i / 12, top - .72, s * 2.08), (.12, .12, .12), STEEL, 'plastic', n=7, m=5)      # upholstery nails
    slab(G, (0, top - .85, 0), (14.6, .55, 3.7), BURLAP, 'terry', r=.25, seg=3)
    R.seed(8)
    for x, y, z, s in ((-5.6, 2.6, .3, 1.6), (-2.0, 2.3, .6, 1.9), (1.9, 2.4, .5, 1.8), (5.5, 2.6, .2, 1.65), (0, 1.1, -.3, 1.7), (-3.8, 1.5, -.5, 1.4), (3.8, 1.5, -.5, 1.4)): stuffing(G, (x, y, z), s, (.80, .77, .72))
    for x, y, z, s in ((-11.5, 1.2, -5, 2.0), (11.8, -.4, -4.5, 2.2), (-7, -2.5, -8.5, 2.6), (3.5, -1.6, -8, 2.4), (14, 1.0, -11, 2.8), (-15, -3.5, -12, 3.2), (-1.5, -5.5, -13, 3.2), (8.8, -6, -12, 3.0), (-11, -6, 0, 2.2), (11, -6, 1, 2.4), (-4, 1.4, -13, 2.4)): stuffing(B, (x, y, z), s, (.31, .34, .42) if z < -10 else (.46, .49, .56))
    for i, (x, y, z, r) in enumerate(((-9.2, 3.2, -6, .8), (-4.6, 2.9, -7, 1.0), (.4, 3.3, -6.5, .7), (5.0, 2.6, -6.6, .9), (-13, 5, -9, 1.1), (8.0, .9, -6.5, .65), (-9.5, -1, -5, .6), (-1.6, .6, -6.5, .6), (14.5, 4.5, -8, .9), (2.6, 4.2, -11, 1.0), (-7.5, 3.6, -12, .9), (-12.5, -2.6, -3, .7), (13, -2.8, -3, .75))):
        k = r * .8
        if i % 3 == 2: bar(B, (x, y - 2.6 * k, z), (x, y + k, z), .02, STEEL, 6, r2=.075)                                      # needles and odd buttons on threads
        else: button(B, (x, y, z), k, (OCHRE, BONE, RUST, SLATE)[i % 4], Matrix.Rotation(R.uniform(-.4, .4), 3, 'Y') @ Matrix.Rotation(.95, 3, 'X'))
        bar(B, (x, y + k * .8, z - (0 if i % 3 == 2 else k * .5)), (x, y + 14, z - 2), .02, (.50, .48, .46), 3)
    ground(B, -34, 34, -34, 10, 14, 9, (.18, .21, .30), 'terry', lambda x, z: -13 + max(0, -z - 4) * .25 + .8 * math.sin(x * .3) * math.cos(z * .35))
    button(B, (9.4, 2.6, -8.5), 2.3, BONE, Matrix.Rotation(.95, 3, 'X')); bar(B, (9.4, 4.3, -9.8), (9.4, 18, -12), .035, (.50, .48, .46), 3)      # a bone button for a moon

def shroom():
    """Ellipse 10 x 7 (half axes), a shallow cone from y 1.72 at the rim to 2.22 in the middle: a red plush pincushion."""
    N, ex, ez = {'low': 72, 'medium': 120, 'high': 168}[QUALITY], 10.0, 7.0; top = lambda r: 2.22 - .5 * r
    lob = [1 - abs(math.sin(math.pi * i * LOBES / N)) ** .7 for i in range(N)]            # 1 on a seam, 0 between
    # (radius, height, texture radius, how deep the seams cut in). Above the rim the shape is the graybox's.
    prof = [(2e-5, 2.22, 0, 0), (.25, top(.25), .25, 0), (.5, top(.5), .5, 0), (.75, top(.75), .75, 0), (1.0, 1.72, 1.0, 0),
            (1.028, 1.50, 1.06, .35), (1.04, 1.10, 1.12, .7), (1.02, .55, 1.17, 1), (.95, -.10, 1.21, 1), (.80, -.75, 1.245, 1), (.55, -1.25, 1.27, .8), (.2, -1.5, 1.28, .4)]
    verts, tex = [], []
    for r, y, t, e in prof:
        for i in range(N):
            a = 2 * math.pi * i / N; k = r * (1 - .085 * lob[i] * e); verts.append((k * ex * math.cos(a), y, k * ez * math.sin(a))); tex.append((.5 + .5 * SHROOM_R * t * math.cos(a), .5 - .5 * SHROOM_R * t * math.sin(a)))
    faces = [[j * N + i, j * N + (i + 1) % N, (j + 1) * N + (i + 1) % N, (j + 1) * N + i] for j in range(len(prof) - 1) for i in range(N)]
    G.add(verts, faces, 'cushion', lambda p, n: [.78 + .22 * max(0, min(1, n.y * 1.6 + .5))] * 3, [[tex[i] for i in f] for f in faces], 'round', ao=.6)
    R.seed(5)                                                        # pins pushed into the side, well below the rim
    for i in range(14):
        a = 2 * math.pi * (i + .5) / 14 + R.uniform(-.08, .08); d = Vector((math.cos(a), -.10 - .25 * R.random(), math.sin(a))).normalized(); p = Vector((ex * .96 * math.cos(a), R.uniform(.2, .8), ez * .96 * math.sin(a))); l = R.uniform(1.1, 1.7)
        bar(G, p, p + d * l, .045, STEEL, 5); ball(G, p + d * l, (.26, .26, .26), CLOTHS[i % 6], 'plastic', 10, 6)
    spool(G, (0, -10.8, 0), 4.6, 9.5, (.24, .36, .34), 22)
    hill = lambda x, z: -10.8 + max(0, -z - 10) * .12
    ground(B, -44, 44, -56, 14, 16, 14, (.47, .32, .22), 'wood', hill)             # the sewing table
    for x, z, r, h, c in ((-13.5, -8, 2.7, 7, SLATE), (-18.5, -13, 3.0, 8.5, OCHRE), (-8, -15, 2.8, 6.5, RUST), (13.5, -9, 2.8, 6, PLUM), (19, -13, 3.0, 9, MOSS), (4, -17, 3.0, 7, CLAY), (-14.5, 3.5, 1.9, 4.2, RUST), (15, 3, 1.9, 4, SLATE)): spool(B, (x, hill(x, z), z), r, h, c, 12)
    for x, z, r, c in ((10.8, -15.5, 2.5, RUST), (-2.8, -13, 2.0, MOSS), (-21, -4, 2.6, PLUM), (21.5, -4, 2.6, CLAY)): yarn_ball(B, (x, hill(x, z) + r * .95, z), r, c, hill)
    for x, z, r, c in ((-10.5, -3.5, 1.3, OCHRE), (11.3, -2, 1.4, MOSS), (-11.2, 7, 1.4, SLATE), (10.5, 7, 1.3, RUST), (7, -12, 1.4, SLATE), (-5.5, 9, 1.1, PLUM), (5, 9, 1.2, OCHRE)): button(B, (x, hill(x, z) + .3, z), r, c, Matrix.Rotation(R.uniform(-.2, .2), 3, 'Z'))

def crag():
    """Two mirrored halves of a pillow fort: cushion walls, blanket walkways and ramps, a blanket bridge between.
    Written 1.5 m further back than the graybox; the last line moves it into place."""
    top, yard, hi = 8.43, 6.93, 10.43; L = .24                       # upper walk, courtyard, tower; blanket thickness
    for s in (-1, 1):
        wall = [(.62, .39, .24), (.70, .49, .31), (.52, .31, .20)] if s > 0 else [(.34, .43, .53), (.44, .52, .60), (.28, .35, .46)]
        rug, rug2 = (TEAM1, (.78, .78, .74)) if s < 0 else (TEAM2, (.82, .73, .57))
        def block(x0, x1, y0, y1, z0, z1, lx=2.4, ly=1.3, lz=2.4, k0=0):
            """Wall of firm cushions filling a graybox block."""
            a, b = sorted((s * x0, s * x1)); nx, ny, nz = max(1, round((b - a) / lx)), max(1, round((y1 - y0) / ly)), max(1, round((z1 - z0) / lz))
            for j in range(ny):
                for i in range(nx):
                    for k in range(nz):
                        if nx > 2 and nz > 2 and 0 < i < nx - 1 and 0 < k < nz - 1: continue            # never seen
                        slab(G, (a + (b - a) * (i + .5) / nx, y0 + (y1 - y0) * (j + .5) / ny, z0 + (z1 - z0) * (k + .5) / nz), ((b - a) / nx - .01, (y1 - y0) / ny - .01, (z1 - z0) / nz - .01), wall[(i + j + k + k0) % 3], r=.16)
        def blanket(x0, x1, y, z0, z1, n, axis, cols=(rug, rug2)):
            a, b = sorted((s * x0, s * x1))
            for i in range(n):
                c = cols[i % len(cols)]
                if axis == 'x': slab(G, (a + (b - a) * (i + .5) / n, y - L / 2, (z0 + z1) / 2), ((b - a) / n - .004, L, z1 - z0), c, 'knit', r=.035, var=0)
                else: slab(G, ((a + b) / 2, y - L / 2, z0 + (z1 - z0) * (i + .5) / n), (b - a, L, (z1 - z0) / n - .004), c, 'knit', r=.035, var=0)
        block(2.0, 7.9, 5.6, top - L, -7.0, .25, lz=7.25, ly=1.3); block(.5, 1.99, 5.6, top - L, -7.0, -1.5, lz=5.5, ly=1.3, k0=1); block(6.6, 7.9, 5.6, top - L, .26, 3.75, lz=1.75, ly=1.3, k0=1)
        block(2.9, 7.9, top - L, hi - L, -7.0, -5.0, ly=1.0, k0=2); block(5.95, 7.85, top - L, 9.3, -4.99, -3.75, k0=1); block(2.0, 6.59, 5.4, yard - .02, .26, 3.75, lz=3.5, ly=1.6, k0=2); block(.5, 1.99, 5.4, yard - .02, 1.26, 3.75, lz=2.5, ly=1.6, k0=1)
        blanket(2.0, 7.9, top, -5.0, .25, 6, 'x'); blanket(2.0, 2.9, top, -7.0, -5.0, 1, 'x'); blanket(.5, 2.0, top, -7.0, -1.5, 4, 'z'); blanket(6.6, 7.9, top, .25, 3.75, 4, 'z'); blanket(2.9, 7.9, hi, -7.0, -5.0, 5, 'x', (OCHRE, (.82, .73, .57)))
        for x, cy, cz, (c, sn), ln, cc, w in ((6.9, 9.1779, -3.6126, (.84030, .54213), 3.6892, (OCHRE, (.82, .73, .57)), 2.0), (1.25, 7.3807, -.20281, (.8779, .47885), 3.2825, (rug, rug2), 1.5)):
            rot = Matrix(((1, 0, 0), (0, c, -sn), (0, sn, c)))
            for i in range(5): slab(G, Vector((s * x, cy, cz)) + rot @ Vector((0, .3 - L / 2, ln * ((i + .5) / 5 - .5))), (w, L, ln / 5 - .004), cc[i % 2], 'knit', r=.035, rot=rot, var=0)
        R.seed(30)                                                   # battlements: stuffed sacks outside the walkway
        for k in range(4): slab(G, (s * (3.5 + k * 1.27), hi + .05, -7.42), (1.15, 1.1, .62), wall[k % 3], r=.2, rot=Matrix.Rotation(R.uniform(-.1, .1), 3, 'Z'))
        for k in range(6): slab(G, (s * 8.25, top - .05, -6.1 + k * 1.75), (.62, 1.0, 1.5), wall[(k + 1) % 3], r=.2)
        x, y = s * 4.7, 5.6                                          # the stack of floor cushions under each half
        for i, (r, h) in enumerate(((3.35, 1.7), (3.0, 2.2), (3.3, 3.0), (3.1, 4.8))):
            y -= h; lathe(G, (x + R.uniform(-.12, .12), y, -1.6), [(r * .6, 0), (r * .97, .2 * h), (r, h * .6), (r * .6, h * 1.02)], (wall + [SOOT, BURLAP])[(i * 2) % 5], 12, 'terry', squash=1.2)
        for e, z in ((3.1, -7.8), (7.8, -7.8)): bar(B, (s * e, hi - 1.5, z), (s * e, hi + 2.2, z), .09, WOOD, 6, 'terry'); ball(B, (s * e, hi + 2.3, z), (.20,) * 3, STEEL, 'plastic', n=8, m=5)
        bunting((s * 3.1, hi + 2.1, -7.8), (s * 7.8, hi + 2.1, -7.8), .35, 5, [rug, SOOT], .30, .6)
        a, b = sorted((s * .5, s * 2.0)); quilt(G, a, b, 1.25, 3.75, 1, 1, [wall[1]], lambda x, z: yard, q=2); a, b = sorted((s * 2.0, s * 6.6)); quilt(G, a, b, .25, 3.75, 2, 2, [wall[1]], lambda x, z: yard, q=2)
    slab(G, (0, yard - .42, 2.875), (.98, .8, 1.74), BURLAP, r=.06, q=0); quilt(G, -.5, .5, 2.0, 3.75, 1, 1, [BURLAP], lambda x, z: yard)      # the bridge in the middle
    quilt(G, -.5, .5, 2.0, 2.0001, 1, 1, [BURLAP], lambda x, z: yard - .01)
    bunting((-3.0, 10.9, -8.0), (3.0, 10.9, -8.0), .9, 8, [TEAM1, SOOT, TEAM2, SOOT], .30, .6)
    hill = lambda x, z: -5.8 + max(0, -z - 9) * .55
    ground(B, -29, 29, -31, 10, 14, 10, (.46, .32, .23), 'wood', hill)
    for x, z, r, h, c in ((-15.2, -15.5, 2.6, 8.5, RUST), (-1.6, -17, 2.4, 10.5, SOOT), (15.2, -15.5, 2.6, 8.0, SLATE)): spool(B, (x, hill(x, z) - .3, z), r, h, c, 12)
    for x, z, h, l in ((-10.5, -14.5, 15, (.10, -.05)), (3.2, -16, 17, (-.10, -.05)), (11, -14.5, 14, (.12, -.05))): needle(B, (x, hill(x, z) - 1, z), h, l, .22)
    for i, (x, z) in enumerate(((-7.5, -15), (7.5, -15), (-14, -2), (14, -2))): puff(B, (x, hill(x, z) + 1.0, z), (4.4, 2.2, 3.4), CLOTHS[i], n=3, power=2.8, rot=Matrix.Rotation(.5 * (-1) ** i, 3, 'Y') @ Matrix.Rotation(.3, 3, 'X'))
    for g in (G, B):
        for v in g.bm.verts: v.co.z += 1.5

def lake():
    """Ice race track (top y 0), two straights and two round ends, round a snowy island, in a dark lake: padded race kerbs, knitted pines, plush snow banks."""
    N = TRACK_N; A = TRACK_CUTS + [TRACK_LAP]; lanes = (-1, -.93, 0, .93, 1); snow = (.80, .81, .82); red, bone = (.50, .20, .17), (.84, .81, .74)
    lx, lz = 11.5, 7.7; verts = [(*(q := track(a, l))[:1], 0, q[1]) for l in lanes for a in A[:-1]]
    G.add(verts, [[j * N + i, (j + 1) * N + i, (j + 1) * N + (i + 1) % N, j * N + (i + 1) % N] for j in range(len(lanes) - 1) for i in range(N)], 'lake', (1, 1, 1),
          lambda p, n: ((p.x + lx) / (2 * lx), (lz - p.z) / (2 * lz)), ao=.55)
    def ring(rad, prof, col, mat='knit'):
        """Sweep a profile of (outward offset, y) points round the track's edge, one colour per block of the kerb."""
        for i in range(N):
            c = col(i); step = TRACK_LAP / N; vs = [(*(q := oval(a, rad + d))[:1], y, q[1]) for d, y in prof for a in (A[i], A[i + 1])]; m = len(prof)
            far = [0.]
            for (d0, y0), (d1, y1) in zip(prof, prof[1:]): far.append(far[-1] + math.hypot(d1 - d0, y1 - y0))
            G.add(vs, [[2 * j, 2 * j + 2, 2 * j + 3, 2 * j + 1] for j in range(m - 1)], mat, c, [[((i + e) * step / 1.2, far[k] / 1.2) for e, k in ((0, j), (0, j + 1), (1, j + 1), (1, j))] for j in range(m - 1)], lambda n: abs(n.y) < .999, ao=.45)
    # kerb: vertical inside, flat top at the collision height, a rolled outer edge going down into the water
    ring(TRACK_OUT, [(0, 0), (0, KERB_H - .03), (.03, KERB_H), (KERB - .03, KERB_H), (KERB, KERB_H - .03), (KERB + .02, .1), (KERB - .04, -.45), (KERB - .2, -1.3)], lambda i: red if i // 2 % 2 else bone)
    ring(TRACK_IN, [(-.42, ISLE_H), (-.03, ISLE_H), (0, ISLE_H - .03), (0, 0)], lambda i: SLATE if i // 2 % 2 else bone)
    e = [oval(a, TRACK_IN - .42) for a in A[:-1]]; c = [(max(-TRACK_L, min(TRACK_L, x)), 0) for x, _ in e]      # top: from the edge in to the middle axis
    G.add(*weld([(x, ISLE_H, z) for x, z in e] + [((x + u) / 2, ISLE_H, z / 2) for (x, z), (u, _) in zip(e, c)] + [(u, ISLE_H, w) for u, w in c],
                [[(j + 1) * N + i, j * N + i, j * N + (i + 1) % N, (j + 1) * N + (i + 1) % N] for j in range(2) for i in range(N)]), 'terry', snow, UV['terry'], False, ao=.55)
    for x, z, k in LAKE_PINES:                                       # inside their collision cylinders, 0.3 round and 1.7 high, times k
        bar(G, (x, ISLE_H, z), (x, ISLE_H + .5 * k, z), .09 * k, WOOD, 6, 'terry')
        for y, r, h in ((.25, .40, .70), (.68, .33, .60), (1.08, .24, .62)): lathe(G, (x, ISLE_H + y * k, z), [(1e-4, 0), (r * k * .92, .015 * k), (r * k, .07 * k), (r * k * .45, h * k * .62), (1e-4, h * k)], (.23, .36, .30), 10, 'knit')
    island_decor(snow)
    # the lake, and plush snow banks round it
    water = (.115, .165, .21); W = 60; far = lambda a: 1.62 + .10 * math.sin(3 * a + 1) + .07 * math.sin(5 * a)
    rim = [2 * math.pi * i / W for i in range(W)]; o = [(10.6 * math.sin(a), -1.0, 6.4 * math.cos(a)) for a in rim]
    shore = [((11 * far(a)) * math.sin(a), -1.0, (7.2 * far(a) + 1.6) * math.cos(a)) for a in rim]
    B.add(o + shore, [[i, W + i, W + (i + 1) % W, (i + 1) % W] for i in range(W)], 'water', water, None, False, ao=.7)
    def bank(k, a):                                                  # rings going outward: up out of the water, then rolling away
        x, _, z = shore[a]; l = math.hypot(x, z); d = (-.4, .25, 1.1, 2.6, 5.5, 11, 20)[k]; y = (-1.25, -.75, -.30, -.05, .25, .5, 1.1)[k]; q = Vector((x, 0, z)) * ((l + d) / l)
        back = max(0, -q.z - 10) * .13; front = min(0, 8 - q.z) * .16 if q.z > 8 else 0; roll = (.35 * math.sin(q.x * .42 + 1) * math.sin(q.z * .5) if k > 2 else .10 * math.sin(a * .9) if k > 0 else 0)
        return (q.x, y + back + front + roll, q.z)
    B.add([bank(k, a) for k in range(7) for a in range(W)], [[k * W + i, (k + 1) * W + i, (k + 1) * W + (i + 1) % W, k * W + (i + 1) % W] for k in range(6) for i in range(W)], 'terry', lambda p, n: (.70, .72, .74) if p.y > -.9 else (.38, .43, .47), lambda p, n: (p.x / 3, p.z / 3), 'round', ao=.62)
    R.seed(12); ground_y = lambda x, z: .15 + max(0, -z - 10) * .13
    for i, (x, z, h) in enumerate(((-19, -9, 4.6), (-16.5, -13, 5.4), (-12.5, -16, 4.9), (-8, -17.5, 5.8), (-3, -18, 5), (2.5, -18.5, 5.7), (7.5, -17.5, 4.8), (12, -16.5, 5.6), (16, -13.5, 5), (19.5, -9.5, 5.6), (-22, -4, 5), (22, -4.5, 4.8), (-14, -20, 6.4), (5, -22, 6.6), (17, -19, 6.2))):
        pine(B, (x, ground_y(x, z) - .2, z), h, [(.22, .35, .29), (.27, .39, .33), (.19, .30, .29)][i % 3])
    for x, z, r, c in ((-10.6, -15.0, 1.0, RUST), (10, -15.2, 1.1, SLATE), (-20.4, 1.5, 1.0, OCHRE), (20.6, 1.0, 1.1, RUST)): yarn_ball(B, (x, ground_y(x, z) + r * .8, z), r, c)
    for x, z, s in ((-14.6, -5.6, 1.0), (14.9, -5.2, 1.2), (-13.9, 5.0, .9), (14.2, 5.4, .8), (4.5, -10.4, .9), (-5.5, -10.2, .7)):       # ice floes
        n = 7; e = [(x + s * R.uniform(.8, 1.15) * math.cos(-2 * math.pi * i / n), z + s * .8 * R.uniform(.8, 1.15) * math.sin(-2 * math.pi * i / n)) for i in range(n)]
        B.add([(a, -.86, b) for a, b in e] + [(a, -1.05, b) for a, b in e], [list(range(n))] + [[(i + 1) % n, i, n + i, n + (i + 1) % n] for i in range(n)], 'water', (.60, .67, .70), None, False, ao=.8)

RAIL_PORTAL, RAIL_Z, RAIL_TRACKS = 10.6, 6.4, (-4.8, -1.6, 1.6, 4.8)
RAIL_TRACK, RAIL_GRAVEL, RAIL_SLEEPER = 2.3, .08, .1                       # each track: width (the train's danger), ballast top, sleeper top
RAIL_STITCH = (.26, .16)                                                     # rail stitches: pitch, stitch length
RAIL_SLEEPER_GAP, RAIL_GAUGE = .78, .66                                    # sleeper spacing, rail offset from the middle (the train's wheels)        # pit half length (tunnel mouths), half width, tracks
RAIL_DECK, RAIL_NORTH, RAIL_SOUTH, RAIL_END, RAIL_HILL = 1.2, -12.0, 9.4, 34.0, 3.6   # platform top, station wall, south hedge, hill ends, hill top
RAIL_LAMP = (3.05, .26)                                               # lamps above each tunnel mouth (height, either side); they are Godot's
RAIL_POSTS = (-8.0, -4.0, 0.0, 4.0, 8.0); RAIL_CANOPY = (-11.4, -7.0, 4.7)       # canopy posts (x, at z -9.6), roof z from, to, top y
RAIL_BENCHES = ((-6.0, -8.3), (6.0, -8.3), (-4.5, 8.3), (4.5, 8.3))             # benches facing the pit (1.8 x .55 x .55 collision)
RAIL_LUGGAGE = ((-9.3, -10.9), (2.2, -11.0))                                      # stacked suitcases against the station wall

def rail():
    """A toy railway station: four stone tracks woven like denim, in a pit between two platforms (the players fight in the pit), tunnels
    through knitted hills at both ends, a canopy, benches and a station building behind. Pit floor y 0, platforms RAIL_DECK."""
    coal, deck = (.08, .07, .08), RAIL_DECK
    ballast = [(.84, .80, .72), (.88, .84, .76), (.80, .77, .70), (.86, .82, .75)]          # the safe floor: light stone
    quilt(G, -RAIL_PORTAL, RAIL_PORTAL, -RAIL_Z, RAIL_Z, 8, 5, ballast, ao=.7)
    sleeper, thread, seam = (.47, .46, .44), (.70, .69, .66), (.16, .13, .12)
    pebbles = [(.58, .57, .55), (.70, .64, .53), (.60, .51, .49), (.46, .46, .48), (.66, .65, .62)]
    for z in RAIL_TRACKS:                                            # each track as wide as the danger: dark pebble ballast, stone sleepers (woven like denim), rails sewn on as topstitching
        w, x = RAIL_TRACK / 2, RAIL_PORTAL + .3
        block(G, (0, RAIL_GRAVEL / 2, z), (2 * x, RAIL_GRAVEL, RAIL_TRACK - .06), (.60, .58, .56), 'gravel')
        n = round(2 * x / RAIL_SLEEPER_GAP); phase = R.uniform(0, RAIL_SLEEPER_GAP)
        for k in range(n):
            sx = -x + phase + k * RAIL_SLEEPER_GAP
            if abs(sx) > x - .2: continue
            block(G, (sx, RAIL_SLEEPER / 2, z), (R.uniform(.32, .40), RAIL_SLEEPER, RAIL_TRACK - R.uniform(0, .08)), vary(sleeper, .09), 'rock', jag=.012, yaw=R.uniform(-.03, .03))
        for k in range(14):                                          # a few loose rocks between the sleepers, half sunk
            rx = -x + phase + (R.randrange(n) + .5) * RAIL_SLEEPER_GAP; r = R.uniform(.07, .13)
            if abs(rx) < x - .3: rock(G, (rx, RAIL_GRAVEL - r * .1, z + R.uniform(-w + .15, w - .15)), (r, r * .38, r * R.uniform(.8, 1.2)), R.choice(pebbles))
        for g in (-RAIL_GAUGE, RAIL_GAUGE):                          # rails as machine topstitching: a dark seam line, then even stitches of white thread
            y, zg = RAIL_SLEEPER + .004, z + g
            G.add([(-x, y, zg - .03), (-x, y, zg + .03), (x, y, zg + .03), (x, y, zg - .03)], [[0, 1, 2, 3]], 'plastic', seam)
            m = int(2 * x / RAIL_STITCH[0])
            for k in range(m):
                x0 = -x + k * RAIL_STITCH[0]; x1 = x0 + RAIL_STITCH[1]; hw, y0, y1 = .032, RAIL_SLEEPER + .008, RAIL_SLEEPER + .024
                if QUALITY == 'high':                                # a rounded thread: two slopes up to a ridge
                    G.add([(x0, y0, zg - hw), (x0 + .02, y1, zg), (x1 - .02, y1, zg), (x1, y0, zg - hw), (x0, y0, zg + hw), (x1, y0, zg + hw)],
                          [[0, 1, 2, 3], [1, 4, 5, 2]], 'plastic', thread)
                else: G.add([(x0, y1, zg - hw), (x0, y1, zg + hw), (x1, y1, zg + hw), (x1, y1, zg - hw)], [[0, 1, 2, 3]], 'plastic', thread)
    stone, paving = [(.62, .45, .35), (.57, .40, .31), (.66, .50, .39)], [(.74, .69, .60), (.68, .63, .55), (.79, .74, .65)]
    for s, z0, z1 in ((-1, RAIL_NORTH, -RAIL_Z), (1, RAIL_Z, RAIL_SOUTH)):          # platforms: cushion walls, paving, an ochre edge
        for i in range(8): slab(G, (-RAIL_PORTAL + RAIL_PORTAL * (i + .5) / 4, (deck - .01) / 2, (z0 + z1) / 2), (RAIL_PORTAL / 4 - .02, deck - .01, z1 - z0), stone[i % 3], 'knit', r=.07, var=.02)
        e = -RAIL_Z if s < 0 else RAIL_Z; f = e + s * .45
        quilt(G, -RAIL_PORTAL, RAIL_PORTAL, min(e, f), max(e, f), 12, 1, [(.70, .55, .30), (.66, .51, .28)], lambda x, z: deck, q=1)
        quilt(G, -RAIL_PORTAL, RAIL_PORTAL, min(f, z0 if s < 0 else z1), max(f, z0 if s < 0 else z1), 10, 3, paving, lambda x, z: deck)
    zc = (RAIL_CANOPY[0] + RAIL_CANOPY[1]) / 2; top = RAIL_CANOPY[2]                   # canopy: posts and a striped awning
    for x in RAIL_POSTS:
        bar(G, (x, deck, -9.6), (x, top - .1, -9.6), .09, (.26, .30, .30), 8, 'knit'); lathe(G, (x, deck, -9.6), [(.2, 0), (.2, .12), (.1, .2)], SOOT, 10, 'knit')
    for i in range(7): slab(G, (-10.5 + 21 * (i + .5) / 7, top - .09, zc), (3.0 - .02, .18, RAIL_CANOPY[1] - RAIL_CANOPY[0]), (.60, .28, .21) if i % 2 else (.80, .74, .62), 'knit', r=.05, var=0)
    for i in range(7): ball(G, (-10.5 + 21 * (i + .5) / 7, top - .2, RAIL_CANOPY[1] - .02), (1.5, .16, .08), (.60, .28, .21) if i % 2 else (.80, .74, .62), 'knit', 8, 4)
    bar(G, (0, top - .2, -7.4), (0, 4.05, -7.4), .03, SOOT, 5, 'knit')                       # the clock hanging under it
    ball(G, (0, 3.7, -7.4), (.44, .44, .1), SOOT, 'knit', 16, 4); ball(G, (0, 3.7, -7.32), (.37, .37, .06), BONE, 'knit', 16, 4)
    slab(G, (0, 3.82, -7.26), (.04, .26, .02), SOOT, 'knit', r=.008, var=0); slab(G, (.08, 3.7, -7.26), (.18, .04, .02), SOOT, 'knit', r=.008, var=0)
    for x, z in RAIL_BENCHES:                                       # benches: seat, back on the far side, two legs
        b = 1 if z < 0 else -1
        slab(G, (x, deck + .48, z), (1.8, .12, .55), WOOD, 'knit', r=.04, var=.03); slab(G, (x, deck + .78, z - b * .3), (1.8, .4, .1), WOOD, 'knit', r=.04, var=.03)
        for e in (-.7, .7): slab(G, (x + e, deck + .22, z), (.12, .44, .5), SOOT, 'knit', r=.03, var=0)
    for x, z in RAIL_LUGGAGE:                                       # suitcases with handles
        for k, (w, h, d, c) in enumerate(((1.3, .5, .8, RUST), (1.1, .42, .7, SLATE), (.8, .36, .55, OCHRE))):
            y = deck + sum((.5, .42, .36)[:k]) + h / 2; slab(G, (x + k * .08, y, z), (w, h, d), c, 'knit', r=.06, var=0)
        bar(G, (x - .1, deck + 1.28 + .02, z), (x + .3, deck + 1.28 + .02, z), .03, SOOT, 5, 'knit')
    for x, z in ((-9.6, -7.0), (9.6, -7.0), (-9.6, 7.0), (9.6, 7.0)):                   # platform lamps
        bar(G, (x, deck, z), (x, deck + 2.6, z), .06, (.26, .30, .30), 6, 'knit'); ball(G, (x, deck + 2.75, z), (.2, .24, .2), BONE, 'knit', 10, 5)
    for s in (-1, 1):                                                # hills at the ends (backdrop: big, and their shadows cost more than they show), four tunnel mouths each, a lamp board above each
        z0, z1 = RAIL_NORTH - .6, RAIL_SOUTH; greens = [(.36, .47, .27), (.31, .42, .26), (.40, .50, .30), (.33, .45, .29), (.38, .46, .25)]
        for k in range(5): slab(B, (s * (RAIL_PORTAL + RAIL_END) / 2, RAIL_HILL / 2 - .06, z0 + (z1 - z0) * (k + .5) / 5), (RAIL_END - RAIL_PORTAL, RAIL_HILL - .02, (z1 - z0) / 5 - .02), greens[k], 'knit', r=.14, var=0)
        a, b = sorted((s * (RAIL_PORTAL + .12), s * 17.0)); quilt(G, a, b, z0, z1, 2, 5, greens, lambda x, z: RAIL_HILL - .05, q=2)      # a flat felt top where a thrown character may land
        slab(B, (s * (RAIL_PORTAL + .1), RAIL_HILL - .2, (z0 + z1) / 2), (.34, .32, z1 - z0 + .1), (.58, .55, .50), 'knit', r=.06, var=0)      # a stone hem along the top of the face
        for x, z, r in ((19.0, -6.5, 2.6), (22.0, 3.0, 2.8), (29.0, -1.0, 3.2)): ball(B, (s * x, RAIL_HILL - .2, z), (r, .9, r * 1.2), greens[int(x) % 5], 'knit', 10, 5)
        for x, z, h in ((20.5, -3.5, 4.4), (18.4, 3.2, 3.6)): pine(B, (s * x, RAIL_HILL - .1, z), h, [(.22, .35, .29), (.27, .39, .33), (.19, .30, .29)][int(h) % 3])
        for z in RAIL_TRACKS:
            arch = [(math.cos(a), math.sin(a)) for a in [math.pi * i / 10 for i in range(11)]]
            pts = [(z + 1.0, .02)] + [(z + 1.0 * u, 1.4 + 1.0 * w) for u, w in arch] + [(z - 1.0, .02)]
            G.add([(s * (RAIL_PORTAL - .07), y, zz) for zz, y in pts], [list(range(len(pts)))[::(-1 if s < 0 else 1)]], 'plastic', coal, None, False, ao=1)
            line = lambda r: [(z + r, 0)] + [(z + r * math.cos(a), 1.4 + r * math.sin(a)) for a in [math.pi * i / 8 for i in range(9)]] + [(z - r, 0)]
            ins, out = line(1.0), line(1.36); n = len(ins); x0, x1 = s * (RAIL_PORTAL - .06), s * (RAIL_PORTAL + .2)
            for i in range(n - 1):                                   # the stone band round the mouth: one block per piece
                q = [ins[i], ins[i + 1], out[i + 1], out[i]]; c = (.66, .62, .56) if i % 2 else (.56, .53, .49)
                faces = [[0, 1, 2, 3], [7, 6, 5, 4], [0, 4, 5, 1], [3, 2, 6, 7]]
                if s > 0: faces = [f[::-1] for f in faces]
                G.add([(x0, y, zz) for zz, y in q] + [(x1, y, zz) for zz, y in q], faces, 'knit', c, None, False, ao=.6)
            slab(G, (s * (RAIL_PORTAL - .01), RAIL_LAMP[0], z), (.1, .36, .9), SOOT, 'knit', r=.04, var=0)
            for e in (-1, 1): ball(G, (s * (RAIL_PORTAL - .07), RAIL_LAMP[0], z + e * RAIL_LAMP[1]), (.04, .11, .11), (.12, .1, .1), 'knit', 8, 4)
    # backdrop: the station building behind the north platform, a hedge and pines beyond the south one, meadow round it
    plaster, roof = (.74, .66, .54), (.50, .24, .19)
    slab(B, (0, deck + 3.6, RAIL_NORTH - .5), (2 * RAIL_END - 4, 7.2, 1.0), plaster, 'knit', r=.1, var=0)
    slab(B, (0, deck + .25, RAIL_NORTH - .02), (2 * RAIL_END - 4, .5, .12), SOOT, 'knit', r=.03, var=0)
    for x in (-15, -10, 10, 15):                                     # arched windows
        slab(B, (x, deck + 2.6, RAIL_NORTH + .02), (2.3, 2.9, .12), OCHRE, 'knit', r=.06, var=0); slab(B, (x, deck + 2.5, RAIL_NORTH + .07), (1.9, 2.5, .08), (.17, .17, .19), 'knit', r=.04, var=0)
        ball(B, (x, deck + 4.05, RAIL_NORTH + .02), (1.15, .6, .06), OCHRE, 'knit', 8, 3); ball(B, (x, deck + 3.85, RAIL_NORTH + .07), (.95, .5, .05), (.17, .17, .19), 'knit', 8, 3)
    slab(B, (0, deck + 1.8, RAIL_NORTH + .05), (3.4, 3.6, .14), (.30, .22, .17), 'knit', r=.06, var=0)      # the door behind the clock
    ball(B, (0, deck + 6.0, RAIL_NORTH + .05), (1.2, 1.2, .1), SOOT, 'knit', 16, 4); ball(B, (0, deck + 6.0, RAIL_NORTH + .12), (1.02, 1.02, .06), BONE, 'knit', 16, 4)
    slab(B, (0, deck + 6.35, RAIL_NORTH + .18), (.1, .75, .03), SOOT, 'knit', r=.01, var=0); slab(B, (.25, deck + 6.0, RAIL_NORTH + .18), (.55, .1, .03), SOOT, 'knit', r=.01, var=0)
    for k in range(6): slab(B, (0, deck + 7.35 + .38 * k, RAIL_NORTH - .9 - .6 * k), (2 * RAIL_END - 3, .3, 1.4), roof if k % 2 else (.44, .21, .17), 'knit', r=.08, var=0)
    R.seed(27)
    meadow = lambda x, z: deck - .02 + max(0, z - 16) * .12 + max(0, -z - 20) * .2
    ground(B, -48, 48, -40, 44, 16, 14, (.42, .46, .34), 'terry', meadow, lambda a, b, c, d: -RAIL_END < a and b < RAIL_END and RAIL_NORTH - 1 < c and d < RAIL_SOUTH + .3)
    for i in range(4): puff(B, (-25.5 + 17 * i, deck + .5, RAIL_SOUTH + .45), (17.1, 1.0, .9), [(.28, .38, .26), (.32, .42, .29)][i % 2], 'knit', n=3, power=2.6)
    for i, (x, z, h) in enumerate(((-18, 14, 5.6), (-9, 17, 6.4), (2, 15.5, 5.2), (12, 17, 6.2), (21, 13.5, 5.6), (-27, -15, 6.6))):
        pine(B, (x, meadow(x, z) - .2, z), h, [(.22, .35, .29), (.27, .39, .33), (.19, .30, .29)][i % 3])
    for x, z, r, c in ((-21, 11.5, 1.1, RUST), (17, 12, 1.0, SLATE)): yarn_ball(B, (x, meadow(x, z) + r * .8, z), r, c)

# ---- build, bake, export ------------------------------------------------------------------------------
BUILDERS = {'football': football, 'hockey': hockey, 'bridgit': bridgit, 'rampage': rampage, 'shroom': shroom, 'crag': crag, 'lake': lake, 'rail': rail}

def make(g, drop):
    for v in g.bm.verts: v.co = Vector((v.co.x, -v.co.z, v.co.y - drop))      # Godot to Blender, ground to 0
    bmesh.ops.triangulate(g.bm, faces=g.bm.faces)
    # Flat faces stay flat. Letting a bevel round the normal of a big face turns it past the view direction at
    # grazing angles, which Godot's Mobile renderer shows as teal slivers along the block edges.
    for e in g.bm.edges: e.smooth = all(f.smooth for f in e.link_faces) and len(e.link_faces) == 2 and e.calc_face_angle(0) < math.radians(72)
    me = bpy.data.meshes.new(g.name); g.bm.to_mesh(me); g.bm.free()
    for m in g.mats: me.materials.append(material(m))
    o = bpy.data.objects.new(g.name, me); bpy.context.scene.collection.objects.link(o); return o

def bake_ao(objs):
    """Ambient occlusion into the vertex colours (multiplied onto the tint)."""
    sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.samples = 96; sc.cycles.device = 'CPU'
    sc.world = bpy.data.worlds.new('ao'); sc.world.light_settings.distance = 1.6
    sc.render.bake.target = 'VERTEX_COLORS'
    for o in objs:
        me = o.data; ao = me.color_attributes.new('ao', 'FLOAT_COLOR', 'CORNER'); me.color_attributes.active_color = ao
        for x in objs: x.select_set(x is o)
        bpy.context.view_layer.objects.active = o; bpy.ops.object.bake(type='AO')
        n = len(me.loops); a, c = np.empty(n * 4, np.float32), np.empty(n * 4, np.float32)
        me.color_attributes['ao'].data.foreach_get('color', a); me.color_attributes['Col'].data.foreach_get('color', c)
        a, c = a.reshape(-1, 4), c.reshape(-1, 4)
        vi = np.empty(n, np.int32); me.loops.foreach_get('vertex_index', vi)                 # one value per smooth corner
        nrm = np.empty(n * 3, np.float32); me.corner_normals.foreach_get('vector', nrm)
        _, inv = np.unique(np.column_stack([vi, np.round(nrm.reshape(-1, 3) * 50).astype(np.int32)]), axis=0, return_inverse=True); inv = inv.ravel()
        a[:, 0] = (np.bincount(inv, a[:, 0]) / np.bincount(inv))[inv]
        low = c[:, 3:4]; k = low + (1 - low) * np.clip(a[:, :1] * 1.15, 0, 1)
        c[:, :3] *= k; c[:, 3] = 1; me.color_attributes['Col'].data.foreach_set('color', c.ravel())
        me.color_attributes.remove(me.color_attributes['ao']); me.color_attributes.active_color = me.color_attributes['Col']
        print(f'[arena] {o.name}: AO mean {a[:, 0].mean():.2f}')

def build(name, out):
    global G, B, R
    bpy.ops.wm.read_factory_settings(use_empty=True); R = random.Random(7)
    G, B = Group('Arena_' + name.capitalize()), Group('Backdrop_' + name.capitalize())
    BUILDERS[name](); objs = [make(g, GROUND.get(name, 0)) for g in (G, B)]
    bake_ao(objs)
    print(f'[arena] {name} {QUALITY}:', ', '.join(f'{o.name} {len(o.data.polygons)} tris {len(o.data.materials)} materials' for o in objs))
    kit.export_glb(out)

if __name__ == '__main__':
    if ARGS[0] != 'all' and ARGS[0] not in BUILDERS: sys.exit(f'unknown arena {ARGS[0]}; known: all, {", ".join(BUILDERS)}')
    for nm in BUILDERS if ARGS[0] == 'all' else [ARGS[0]]: build(nm, opt('--out') if ARGS[0] != 'all' and opt('--out') else f'assets/models/arenas/arena_{nm}{"" if QUALITY == "low" else "_" + QUALITY}.glb')
