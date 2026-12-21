"""Blender (background) script: build an arena's look on top of its graybox, so the model lines up with
the collision shapes that stay in scenes/arenas/<arena>.tscn (only the meshes are swapped in T-506).

blender -b --factory-startup --python tools/blender/arena_build.py -- <arena>|all [--quality low|medium|high] [--out FILE.glb]
arenas: football hockey bridgit rampage shroom crag

The look is our own: the plush characters live in a sewing-box world, so everything is fabric, yarn, cushions,
buttons and thread, with the characters' terry cloth and dashed stitches. Only the walkable shapes come from the graybox.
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
TEAM1, TEAM2 = (.80, .27, .22), (.20, .38, .78)          # west, east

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

def tex_terry():
    """The characters' own fabric: short curly loops (drawn as the zero lines of band noise)."""
    n = 1024 * FINE['pixels']; a = band(n, 44, 66, 41); loop = 1 - np.clip(np.abs(a - .5) * 5, 0, 1); soft = fbm(n, n, 1.8, 42)
    lum = .74 + .20 * loop + .08 * (soft - .5)
    return np.dstack([lum] * 3), normal_map(loop * .6 + soft * .3, 2.6)

def tex_patch():
    """Quilt patches, a 2 x 2 atlas (plain, dots, stripes, gingham): puffed, hemmed with a dashed stitch."""
    n = 512 * FINE['pixels']; u, v = np.meshgrid((np.arange(n) + .5) / n, (np.arange(n) + .5) / n)
    edge = np.minimum(np.minimum(u, 1 - u), np.minimum(v, 1 - v)); along = np.where(np.minimum(u, 1 - u) < np.minimum(v, 1 - v), v, u)
    dash = (np.abs(edge - .075) < .0075) * ((along * 17) % 1 < .62); groove = np.exp(-((edge - .075) / .022) ** 2)
    loop = np.tile(1 - np.clip(np.abs(band(n // 2, 22, 34, 43) - .5) * 5, 0, 1), (2, 2)); big = fbm(n, n, 1.9, 44)
    cell = lambda a, k: np.abs((a * k) % 1 - .5)
    dots = np.maximum(np.hypot(cell(u, 5), cell(v, 5)), 0) < .21; dots |= np.hypot(cell(u + .1, 5), cell(v + .1, 5)) < .0
    stripes = cell(u + v, 5) < .16; ging = .5 * ((u * 5) % 1 < .5) + .5 * ((v * 5) % 1 < .5)
    quads = []
    for pat in (0 * u, .20 * dots, .17 * stripes, .20 * ging):
        lum = .70 + pat + .09 * loop + .06 * (big - .5) - .20 * np.clip(1 - edge / .02, 0, 1) - .10 * groove
        quads.append(np.where(dash, .99, lum))
    h = smooth(0, .16, edge) * .9 - groove * .35 + dash * .25 + loop * .05 + big * .25
    tile = lambda q: np.vstack([np.hstack(q[:2]), np.hstack(q[2:])])
    return np.dstack([tile(quads)] * 3), normal_map(tile([h] * 4), 9)

def tex_knit():
    """Stocking stitch: columns of V's."""
    n = 1024 * FINE['pixels']; u, v = np.meshgrid((np.arange(n) + .5) / n, (np.arange(n) + .5) / n); cols, rows = 12, 16
    x = (u * cols) % 1; half = np.abs(x - .5) * 2; s = (v * rows - half * .75) % 1
    side = np.sin(np.pi * np.clip(half, 0, 1)) ** .5; strand = np.sin(np.pi * s) ** .7 * side
    twist = .5 + .5 * np.sin(2 * np.pi * (s * 3 + half * 2.0))
    lum = .52 + .40 * strand + .07 * twist * strand + .05 * (fbm(n, n, .8, 45) - .5)
    return np.dstack([lum] * 3), normal_map(strand + .12 * twist, 5)

def tex_yarn():
    n = 512 * FINE['pixels']; u, v = np.meshgrid((np.arange(n) + .5) / n, (np.arange(n) + .5) / n)
    t = v * 9 + .10 * np.sin(2 * np.pi * u); strand = np.abs(np.sin(np.pi * t)) ** .6
    twist = .5 + .5 * np.sin(2 * np.pi * (u * 16 + (t % 1) * 1.2))
    lum = .48 + .40 * strand + .12 * twist * strand
    return np.dstack([lum] * 3), normal_map(strand + .2 * twist, 4)

class Paint:
    """Embroider a rectangle of playing surface in metres (Godot x, z), far side (-z) at the top of the image."""
    def __init__(s, lx, lz, base, w=2048, h=1024):
        w, h = w * FINE['pixels'], h * FINE['pixels']
        s.x, s.z = np.meshgrid((np.arange(w) + .5) / w * lx - lx / 2, lz / 2 - (np.arange(h) + .5) / h * lz)
        s.rgb = np.ones((h, w, 3)) * np.array(base); s.px = lx / w; s.h = np.zeros((h, w))
    def put(s, d, col, alpha=1.0, satin=True):
        """Fill where the distance d (m) is negative, as satin stitch (fine slanted threads, dark outline)."""
        m = np.clip(.5 - d / (1.5 * s.px), 0, 1) * alpha; k = 1.0
        if satin:
            line = np.clip(1 - np.abs(d) / .035, 0, 1) * .30 * alpha; s.rgb = s.rgb * (1 - line[..., None])
            k = (.90 + .10 * np.sin(2 * np.pi * (s.x * .8 + s.z) / .075))[..., None]
        s.rgb = s.rgb * (1 - m[..., None]) + np.array(col) * k * m[..., None]
    def rect(s, x0, x1, z0, z1, col, **k): s.put(np.maximum(np.maximum(x0 - s.x, s.x - x1), np.maximum(z0 - s.z, s.z - z1)), col, **k)
    def ring(s, cx, cz, r, w, col, **k): s.put(np.abs(np.hypot(s.x - cx, s.z - cz) - r) - w / 2, col, **k)
    def disc(s, cx, cz, r, col, **k): s.put(np.hypot(s.x - cx, s.z - cz) - r, col, **k)
    def oval(s, cx, cz, rx, rz, col, **k): s.put((np.hypot((s.x - cx) / rx, (s.z - cz) / rz) - 1) * min(rx, rz), col, **k)
    def line(s, a, b, w, col, **k):
        dx, dz = b[0] - a[0], b[1] - a[1]; t = np.clip(((s.x - a[0]) * dx + (s.z - a[1]) * dz) / (dx * dx + dz * dz), 0, 1)
        s.put(np.hypot(s.x - a[0] - t * dx, s.z - a[1] - t * dz) - w / 2, col, **k)
    def heart(s, cx, cz, r, col, **k):
        x, y = np.abs(s.x - cx) / r, -(s.z - cz) / r + .1
        d = np.where(x + y > 1, np.hypot(x - .5, y - .5) - .7071, np.maximum((x - y - 1) * .7071, np.where(y > x, -1., (x + np.abs(y)) * .7071 - .7071)))
        s.put(d * r, col, **k)
    def stitches(s, pts, col, step=.34, w=.045):
        """Running stitch along a polyline."""
        for a, b in zip(pts, pts[1:]):
            l = math.hypot(b[0] - a[0], b[1] - a[1]); n = max(1, round(l / step))
            for i in range(n):
                p, q = (i + .2) / n, (i + .8) / n
                s.line((a[0] + (b[0] - a[0]) * p, a[1] + (b[1] - a[1]) * p), (a[0] + (b[0] - a[0]) * q, a[1] + (b[1] - a[1]) * q), w, col, satin=False)
    def cloth(s, seed, amount=.16):
        h, w = s.x.shape; n = 512 * FINE['pixels']; loop = 1 - np.clip(np.abs(band(n, 60, 90, seed) - .5) * 5, 0, 1); loop = np.tile(loop, (h // n + 1, w // n + 1))[:h, :w]
        return s.rgb * (1 - amount / 2 + amount * loop + .10 * (fbm(w, h, 1.8, seed + 1) - .5))[..., None]

CREAM = (.96, .91, .80)
def tex_field():
    """Felt pitch: appliqued strips, satin-stitched lines, a paw print in the middle, hearts in the end zones."""
    p = Paint(26, 11.4, (.42, .66, .46))
    for i in range(11):
        if i % 2 == 0: p.rect(-11 + 2 * i, -9 + 2 * i, -9, 9, (.50, .73, .50), satin=False)
        if i: p.stitches([(-11 + 2 * i, -5.6), (-11 + 2 * i, 5.6)], (.30, .50, .34), w=.035)
    for s, c, c2 in ((-1, TEAM1, (.95, .62, .55)), (1, TEAM2, (.58, .74, .96))):
        p.rect(min(s * 11, s * 14), max(s * 11, s * 14), -9, 9, c, satin=False)
        for i in range(-4, 5):
            for k in (-1, 1): p.heart(s * 12 + k * .42, i * 1.18 + k * .28, .24, c2)
        p.stitches([(s * 12.8, -5.5), (s * 12.8, 5.5)], CREAM)
    for x in (-11, -6.5, 0, 6.5, 11): p.rect(x - .07, x + .07, -5.5, 5.5, CREAM)
    p.stitches([(-12.8, -5.5), (12.8, -5.5)], CREAM); p.stitches([(-12.8, 5.5), (12.8, 5.5)], CREAM)
    p.disc(0, 0, 1.95, CREAM); p.disc(0, 0, 1.78, (.95, .72, .46)); paw = (.50, .32, .22)
    p.oval(0, .50, .78, .62, paw)
    for x, z, r in ((-.95, -.12, .27), (-.38, -.72, .31), (.38, -.72, .31), (.95, -.12, .27)): p.oval(x, z, r * .88, r * 1.15, paw)
    return p.cloth(51), None

def tex_ice():
    """Pale blue satin with embroidered rink lines and a snowflake."""
    p = Paint(34, 16, (.66, .82, .93)); red, blue, white = (.86, .36, .40), (.34, .50, .84), (.97, .98, 1.0)
    for i in range(-13, 14):                                          # diamond quilting
        for k in (-1, 1): d = np.abs((p.x + k * p.z * 1.0) - i * 2.0) * .7071 - .014; p.put(d, (.52, .70, .85), alpha=.55, satin=False)
    for s in (-1, 1):
        d = np.maximum(np.hypot(p.x - s * 12.5, p.z) - 2.7, (p.x - s * 12.5) * s)
        p.put(d, (.95, .68, .68) if s < 0 else (.55, .68, .95), satin=False); p.put(np.abs(d) - .06, white)
        p.rect(s * 12.75 - .215, s * 12.75 + .215, -1.5, 1.5, TEAM1 if s < 0 else TEAM2)
        p.rect(s * 5.6 - .15, s * 5.6 + .15, -8, 8, blue)
        for z in (-4.6, 4.6):
            p.ring(s * 9.0, z, 1.8, .11, red); p.heart(s * 9.0, z, .34, red); p.disc(s * 3.5, z, .2, red)
    p.rect(-.15, .15, -8, 8, red); p.stitches([(0, -8), (0, 8)], white, step=.5, w=.08)
    p.disc(0, 0, 2.5, white); p.disc(0, 0, 2.28, (.40, .60, .88))
    for i in range(6):
        a = i * math.pi / 3; c, s_ = math.cos(a), math.sin(a); p.line((0, 0), (1.95 * c, 1.95 * s_), .16, white)
        for r in (.9, 1.42):
            for k in (-1, 1): b = a + k * math.pi / 3; p.line((r * c, r * s_), (r * c + .46 * math.cos(b), r * s_ + .46 * math.sin(b)), .13, white)
    return p.cloth(53, .08), None

SHROOM_R, LOBES = .78, 12      # the rim sits at this fraction of the half texture; the rolled edge uses the rest
def tex_cushion():
    """Top of the tomato pincushion: twelve gathered segments, thread over each seam, a felt leaf in the middle."""
    n = 1024 * FINE['pixels']; u, v = np.meshgrid((np.arange(n) + .5) / n * 2 - 1, (np.arange(n) + .5) / n * 2 - 1)
    r = np.hypot(u, v) / SHROOM_R; a = np.arctan2(v, u); seg = (a / (2 * math.pi) * LOBES) % 1; off = np.abs(seg - .5)          # .5 on a seam
    d = (.5 - off) * 2 * math.pi / LOBES * np.maximum(r, .02)
    puff = 1 - np.exp(-d / .045); seam = np.exp(-(d / .008) ** 2); loop = 1 - np.clip(np.abs(band(n, 120, 180, 55) - .5) * 5, 0, 1)
    pleat = .5 + .5 * np.cos(seg * 2 * math.pi * 5); pleat *= smooth(.75, 1.15, r)
    lum = .74 + .20 * puff + .09 * loop - .07 * pleat + .06 * (fbm(n, n, 1.8, 56) - .5)
    rgb = np.array([.90, .33, .27]) * lum[..., None]
    thread = np.clip(1 - np.abs(d) / .0075, 0, 1) * (((r * 26) % 1) < .7) * (r > .3); rgb = rgb * (1 - .45 * seam[..., None]); rgb = rgb * (1 - thread[..., None]) + np.array([.98, .80, .45]) * thread[..., None]
    petal = .15 + .20 * np.abs(np.cos(a * 3)) ** .8; leaf = np.clip((petal - r) / .012, 0, 1)[..., None]; vein = np.exp(-(np.abs(np.sin(a * 3)) * r / .008) ** 2)
    edge = np.exp(-((petal - .022 - r) / .004) ** 2) * ((a * 22) % 1 < .6)
    green = np.array([.36, .62, .34]) * (.82 + .2 * loop - .22 * vein)[..., None]; green = green * (1 - edge[..., None]) + np.array([.85, .92, .62]) * edge[..., None]
    rgb = rgb * (1 - leaf) + green * leaf
    btn = np.clip((.075 - r) / .006, 0, 1)[..., None]; hole = np.minimum(np.hypot(np.abs(u) - .02, np.abs(v) - .02), 1) < .010
    rgb = rgb * (1 - btn) + np.array([.97, .84, .50]) * (1 - .6 * hole[..., None]) * btn
    return rgb, normal_map(puff * .7 - seam * .3 + loop * .04 - pleat * .25 + leaf[..., 0] * .15, 7)

# name: (texture function or None, roughness)
MATERIALS = {'terry': (tex_terry, .95), 'patch': (tex_patch, .9), 'knit': (tex_knit, .95), 'yarn': (tex_yarn, .9), 'plastic': (None, .35),
             'field': (tex_field, .95), 'satin': (tex_ice, .30), 'cushion': (tex_cushion, .85)}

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
                l[s.col] = (*[max(0, x) ** 2.2 for x in c], ao(l.vert.co, n) if callable(ao) else ao)
                if uv: l[s.uv].uv = uv[fi][li] if isinstance(uv, list) else uv(l.vert.co, n)
G = B = None       # the arena group and the backdrop group of the current build
R = random.Random(7)

def box_uv(p, n, k=1.3):
    """Plain box projection, for fabrics that tile (k metres per repeat)."""
    i = max(range(3), key=lambda j: abs(n[j])); a, b = [p[j] for j in range(3) if j != i]; return (a / k, b / k)
def uv_knit(p, n):
    i = max(range(3), key=lambda j: abs(n[j])); return (p.z / 1.2, p.x / 1.2) if i == 1 else (p.x / 1.2, p.y / 1.2) if i == 2 else (p.z / 1.2, p.y / 1.2)
UV = {'terry': box_uv, 'knit': uv_knit, 'yarn': lambda p, n: box_uv(p, n, .9), 'plastic': None}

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

def quilt(g, x0, x1, z0, z1, nx, nz, cols, h=None, bulge=0., skip=None, ao=.8):
    """Patchwork of nx x nz cells. h(x, z) gives the height; bulge raises each patch's middle."""
    h = h or (lambda x, z: 0.); dx, dz = (x1 - x0) / nx, (z1 - z0) / nz; last = None
    for k in range(nz):
        for i in range(nx):
            a, b, c, d = x0 + dx * i, x0 + dx * (i + 1), z0 + dz * k, z0 + dz * (k + 1)
            if skip and skip(a, b, c, d): continue
            q = R.randrange(4); col = R.choice([x for x in cols if x != last]); last = col; vs = [(a, h(a, c), c), (a, h(a, d), d), (b, h(b, d), d), (b, h(b, c), c)]
            uv = [patch_uv(*t, q) for t in ((0, 1), (0, 0), (1, 0), (1, 1))]
            if bulge and QUALITY != 'low':                            # the finer versions swell in a curve instead of a point
                k2 = {'medium': 2, 'high': 4}[QUALITY]; pt, tx = [], []
                for w in range(k2 + 1):
                    for e in range(k2 + 1):
                        u, v = e / k2, w / k2; y = (vs[0][1] * (1 - u) + vs[3][1] * u) * (1 - v) + (vs[1][1] * (1 - u) + vs[2][1] * u) * v
                        pt.append((a + dx * u, y + bulge * (1 - (2 * u - 1) ** 2) * (1 - (2 * v - 1) ** 2), c + dz * v)); tx.append(patch_uv(u, 1 - v, q))
                fs = [[w * (k2 + 1) + e, (w + 1) * (k2 + 1) + e, (w + 1) * (k2 + 1) + e + 1, w * (k2 + 1) + e + 1] for w in range(k2) for e in range(k2)]
                g.add(pt, fs, 'patch', vary(col), [[tx[i] for i in f] for f in fs], True, ao=ao)
            elif bulge:
                mx, mz = (a + b) / 2, (c + d) / 2; vs.append((mx, sum(v[1] for v in vs) / 4 + bulge, mz)); m = patch_uv(.5, .5, q)
                g.add(vs, [[e, (e + 1) % 4, 4] for e in range(4)], 'patch', vary(col), [[uv[e], uv[(e + 1) % 4], m] for e in range(4)], True, ao=ao)
            else: g.add(vs, [[0, 1, 2, 3]], 'patch', vary(col), [uv], False, ao=ao)

# ---- props -------------------------------------------------------------------------------------------
CORAL, BUTTER, MINT, SKY, LILAC, PEACH = (.90, .48, .44), (.95, .78, .42), (.50, .76, .64), (.46, .68, .88), (.68, .58, .84), (.95, .68, .50)
CANDY = [CORAL, BUTTER, MINT, SKY, LILAC, PEACH]

def cloud(g, c, s, col=(.97, .96, .98), flat=.7):
    """Cotton cloud: a few overlapping tufts."""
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
    """Thread spool: pale wooden ends, wound thread between."""
    t = h * .10; c = Vector(c); end = (.86, .72, .54)
    lathe(g, c, [(1e-4, 0), (r, 0), (r, t), (r * .74, t * 1.5)], end, n, 'plastic', shade=False)
    lathe(g, c, [(r * .78, t * 1.2), (r * .90, h * .3), (r * .90, h * .7), (r * .78, h - t * 1.2)], col, n, 'yarn', uv=lambda p, _: ((p.x + p.z) / .9, p.y / .9))
    lathe(g, c, [(r * .74, h - t * 1.5), (r, h - t), (r, h), (1e-4, h)], end, n, 'plastic', shade=False)
    lathe(g, c, [(r * .72, h + .01), (r * .68, h + .05), (r * .24, h + .05)], [min(1, x * 1.05) for x in col], n, 'terry', shade=False); lathe(g, c, [(r * .24, h + .05), (1e-4, h + .04)], (.16, .12, .12), n, 'plastic', shade=False)

def star(g, c, r, col, rot=None, mat='terry', pts=5, inner=.52):
    """Stuffed star: flat outline, domed on both sides."""
    m = rot or Matrix.Identity(3); c = Vector(c); n = pts * 2
    v = [c + m @ Vector((math.sin(math.pi * i / pts) * r * (1 if i % 2 == 0 else inner), math.cos(math.pi * i / pts) * r * (1 if i % 2 == 0 else inner), 0)) for i in range(n)] + [c + m @ Vector((0, 0, r * .3)), c + m @ Vector((0, 0, -r * .3))]
    g.add(v, [[(i + 1) % n, i, n] for i in range(n)] + [[i, (i + 1) % n, n + 1] for i in range(n)], mat, col, UV[mat], 'round')

def tree(g, c, h, col, kind=0):
    """Plush trees: a lollipop of terry cloth, or a stack of knitted cones with a bobble."""
    c = Vector(c); bar(g, c, c + Vector((0, h * .5, 0)), h * .06, (.72, .52, .38), 6, 'terry')
    if kind == 0: ball(g, c + Vector((0, h * .68, 0)), (h * .30, h * .33, h * .30), col, n=12, m=7)
    else:
        for y, w in ((.22, .34), (.46, .27), (.68, .19)): lathe(g, c, [(1e-4, h * y), (h * w, h * (y + .02)), (h * w * .92, h * (y + .08)), (h * w * .35, h * (y + .27)), (1e-4, h * (y + .32))], col, 8, 'knit')
        ball(g, c + Vector((0, h * 1.02, 0)), (h * .06,) * 3, (.97, .95, .92), n=6, m=4)

def buddy(g, c, r, kind, col, belly=(.98, .90, .78), look=0., seated=True):
    """A big plush head and shoulders watching the match: the characters' own look (terry, button eyes). seated: show the belly."""
    c = Vector(c); m = Matrix.Rotation(look, 3, 'Y'); at = lambda x, y, z: c + m @ Vector((x * r, y * r, z * r)); dark = (.10, .08, .09)
    ball(g, at(0, -1.25, -.1), (r * .95, r * .95, r * .8), col, n=10, m=5); ball(g, at(0, 0, 0), (r, r * .92, r * .92), col, n=12, m=7)
    if seated: ball(g, at(0, -1.2, .28), (r * .62, r * .66, r * .52), belly, n=8, m=5)
    ball(g, at(0, -.24, .72), (r * .42, r * .30, r * .32), belly if kind != 'penguin' else (.96, .66, .22), n=8, m=5)
    for s in (-1, 1):
        if kind in ('bear', 'cow'): ball(g, at(s * .78, .70 if kind == 'bear' else .42, -.05), (r * (.30 if kind == 'bear' else .40), r * (.30 if kind == 'bear' else .18), r * .16), col, n=7, m=4)
        if kind == 'bunny': ball(g, at(s * .38, 1.45, -.1), (r * .20, r * .72, r * .14), col, n=8, m=6, rot=Matrix.Rotation(-s * .16, 3, 'Z')); ball(g, at(s * .38, 1.42, .0), (r * .11, r * .52, r * .10), (.96, .70, .70), n=8, m=5, rot=Matrix.Rotation(-s * .16, 3, 'Z'))
        if kind == 'cat': lathe(g, at(s * .60, .58, -.05), [(r * .34, 0), (r * .2, r * .3), (1e-4, r * .58)], col, 6)
        if kind == 'dog': ball(g, at(s * .98, .05, -.02), (r * .20, r * .56, r * .30), [x * .78 for x in col], n=8, m=6, rot=Matrix.Rotation(s * .22, 3, 'Z'))
        ball(g, at(s * .34, .16, .82), (r * .15, r * .17, r * .10), (.97, .97, .97), 'plastic', 7, 4); ball(g, at(s * .31, .14, .90), (r * .075, r * .09, r * .06), dark, 'plastic', 6, 3)
    if kind != 'penguin': ball(g, at(0, -.10, 1.02), (r * .13, r * .09, r * .08), (.35, .20, .16), 'plastic', 8, 4)

def bunting(a, b, sag, n, cols, w=.42, drop=.85):
    """A string of fabric pennants from a to b."""
    a, b = Vector(a), Vector(b); pt = lambda t: a.lerp(b, t) - Vector((0, sag * (1 - (2 * t - 1) ** 2), 0)); side = (b - a).normalized() * w
    for i in range(n):
        p, q = pt(i / n), pt((i + 1) / n); bar(B, p, q, .025, (.95, .92, .85), 3); m = (p + q) / 2; d = Vector((0, -drop, 0)); c = cols[i % len(cols)]; u = [patch_uv(*t, i % 4) for t in ((0, 1), (.5, 0), (1, 1))]
        B.add([m - side, m + d, m + side], [[0, 1, 2], [2, 1, 0]], 'patch', c, [u, u[::-1]], False, ao=.9)

def stands(hx, hz, gap, colors, ground, deep, k=1.):
    """Giant cushions piled round a pitch of half size hx, hz, across a dark trench, on a quilted meadow. k: cushion size."""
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
    ix, iz = ox + .02, oz + .02; cx, cz = ix / 5, iz / 2.5            # patch lines run along the edge of the hole
    hill = lambda x, z: -.62 + max(0, -z - oz - 6.2) * .22 + max(0, abs(x) - ox - 4.9) * .12 + .6 * math.sin(x * .33 + 1) * math.sin(z * .4) * min(1, max(0, (max(abs(x) - ix, abs(z) - iz) - 1) / 4))
    quilt(B, -ix - 6 * cx, ix + 6 * cx, -iz - 6 * cz, iz + 3 * cz, 22, 14, ground, hill, 0, skip=lambda a, b, c, d: a > -ix - .1 and b < ix + .1 and c > -iz - .1 and d < iz + .1)
    return hill

# ---- arenas -------------------------------------------------------------------------------------------
def football():
    """Pitch 26 x 11.4 (top y 0, 1 m thick, no walls: the edges drop). A felt play mat among cushions."""
    sheet(G, -13, 13, -5.7, 5.7, 0, 'field'); n = 13
    for s in (-1, 1):                                                # mat edge: a padded hem just under the felt
        for i in range(n): slab(G, (-13 + 26 * (i + .5) / n, -.50, s * 5.55), (26 / n - .01, .985, .3), MINT if i % 2 else (.40, .64, .50), 'patch', r=.06, seg=1, q=0)
        for i in range(5): slab(G, (s * 12.85, -.50, -5.4 + 10.8 * (i + .5) / 5), (.3, .985, 2.15), TEAM1 if s < 0 else TEAM2, 'patch', r=.06, seg=1, q=1)
    hill = stands(13, 5.7, 1.1, [CORAL, BUTTER, SKY, PEACH, LILAC], [(.56, .74, .44), (.64, .80, .48), (.48, .68, .46), (.74, .82, .50)], (.34, .26, .44))
    for x, k, c in ((-10.4, 'bear', (.78, .50, .32)), (-5.0, 'bunny', (.93, .88, .86)), (.4, 'cat', (.62, .62, .72)), (5.6, 'penguin', (.34, .38, .50)), (10.8, 'dog', (.92, .70, .44))):
        buddy(B, (x, 1.95, -10.6), 1.25, k, c, look=-x * .03, seated=False)
    for i, (x, z) in enumerate(((-20, -13), (-16, -17), (-10, -19), (-3, -20), (5, -19), (12, -18), (18, -15), (22, -10), (-23, -7), (-24, 1), (23, 2))): tree(B, (x, hill(x, z) - .2, z), R.uniform(4.2, 6.2), [(.46, .70, .46), (.95, .62, .58), (.96, .78, .44)][i % 3])

def hockey():
    """Satin ice 34 x 16 inside boards 0.2 thick and 0.7 high; goals are solid 1.5 x 1.3 x 3.75 boxes."""
    sheet(G, -17, 17, -8, 8, 0, 'satin'); white = (.97, .96, .95)
    for s in (-1, 1):                                                # boards: a striped knitted scarf
        n = 16
        for i in range(n): slab(G, (-17.2 + 34.4 * (i + .5) / n, .35, s * 8.1), (34.4 / n - .005, .7, .2), ((.86, .38, .40), white)[i % 2] if i < n / 2 else (white, (.36, .52, .84))[i % 2], 'knit', r=.03, var=0)
        for i in range(8): slab(G, (s * 17.1, .35, -8 + 16 * (i + .5) / 8), (.2, .7, 2 - .005), (TEAM1 if s < 0 else TEAM2) if i % 2 else white, 'knit', r=.03, var=0)
    for s, col in ((-1, TEAM1), (1, TEAM2)):
        f, b = s * 12.42, s * 13.92; w, h = 1.875, 1.3                 # goal: mouth at f, back at b; padded posts, yarn net
        for z in (-w + .08, w - .08):
            for i in range(5): bar(G, (f, h * i / 5, z), (f, h * (i + 1) / 5, z), .095, white if i % 2 else col, 6, 'terry')
            bar(G, (b, 0, z), (b, h, z), .06, white, 5, 'terry'); bar(G, (f, h - .06, z), (b, h - .06, z), .06, white, 5, 'terry'); bar(G, (f, .06, z), (b, .06, z), .06, white, 5, 'terry')
            ball(G, (f, h, z), (.15, .15, .15), BUTTER, n=8, m=5)
        for i in range(9): bar(G, (f, h - .05, -w + 2 * w * i / 9), (f, h - .05, -w + 2 * w * (i + 1) / 9), .095, white if i % 2 else col, 6, 'terry')
        for y in (h - .06, .06): bar(G, (b, y, -w), (b, y, w), .06, white, 5, 'terry')
        net, r, N = (.95, .93, .90), .024, 10
        for i in range(1, N): z = -w + 2 * w * i / N; bar(G, (b, 0, z), (b, h - .05, z), r, net, 3, thread=True); bar(G, (f, h - .05, z), (b, h - .05, z), r, net, 3, thread=True)
        for i in range(1, 4): bar(G, (b, h * i / 4, -w), (b, h * i / 4, w), r, net, 3, thread=True)
        for i in range(1, 5):
            x = f + (b - f) * i / 5; bar(G, (x, h - .05, -w), (x, h - .05, w), r, net, 3, thread=True)
            for z in (-w + .08, w - .08): bar(G, (x, 0, z), (x, h - .05, z), r, net, 3, thread=True)
        for i in range(1, 4):
            for z in (-w + .08, w - .08): bar(G, (f, h * i / 4, z), (b, h * i / 4, z), r, net, 3, thread=True)
    hill = stands(17.2, 8.2, .9, [(.90, .94, .99), SKY, (.95, .72, .76), LILAC, (.78, .90, .94)], [(.84, .90, .97), (.62, .77, .92), (.72, .74, .92), (.90, .94, .99)], (.24, .30, .50), 1.4)
    for x, k, c, hat in ((-14.4, 'penguin', (.36, .42, .58), CORAL), (-7.2, 'bear', (.96, .95, .94), SKY), (0, 'bunny', (.80, .84, .94), None), (7.2, 'cat', (.95, .78, .62), MINT), (14.4, 'penguin', (.36, .42, .58), LILAC)):
        y, z, r = 2.75, -13.9, 1.75; buddy(B, (x, y, z), r, k, c, look=-x * .022, seated=False)
        if hat: lathe(B, (x, y, z), [(r * a, r * b) for a, b in ((.84, .57), (.88, .78), (.72, 1.14), (.4, 1.42), (1e-4, 1.54))], hat, 9, 'knit')
    for i, (x, z) in enumerate(((-26.5, -15), (-19, -21), (-5, -23), (9, -23), (24, -17))): tree(B, (x, hill(x, z) - .2, z), R.uniform(6, 8), [(.30, .62, .60), (.90, .93, .98), (.42, .54, .84)][i % 3], 1)

def bridgit():
    """Two decks 5.5 x 8 (x 4.5..10) joined by a span 9 x 2.4, tops at y 0. Stacks of folded jumpers and a knitted scarf."""
    cols = [CORAL, (.97, .92, .82), (.36, .62, .66)]; n = 14
    for i in range(n): slab(G, (-4.5 + 9 * (i + .5) / n, -.18, 0), (9 / n - .004, .36, 2.4), cols[i % 3], 'knit', r=.03, var=0)
    for s in (-1, 1):                                                # two giant needles carry the scarf
        bar(G, (-5.1, -.60, s * .8), (5.1, -.60, s * .8), .16, (.93, .80, .58), 8, 'plastic')
        for i in range(27): x = -4.25 + 8.5 * i / 26; bar(G, (x, -.20, s * 1.19), (x + R.uniform(-.05, .05), -.95 - R.uniform(0, .15), s * 1.27), .05, cols[int((x + 4.5) / 9 * n) % 3], 3, 'yarn', r2=.075)
    for s, pal in ((-1, [(.93, .58, .42), BUTTER, CORAL, (.97, .90, .78)]), (1, [(.40, .64, .72), LILAC, MINT, (.97, .90, .78)])):
        x, y = s * 7.25, 0.
        slab(G, (x, -.25, 0), (5.5, .5, 8), pal[0], 'knit', r=.07, seg=2); y = -.5
        for i, h in enumerate((.5, .85, .8, .95, .8, 1.0, .9, 1.0, .95, 1.0, 1.1)):                 # the pile keeps going down, a little untidy
            slab(G, (x + R.uniform(-.10, .10), y - h / 2, R.uniform(-.1, .1)), (5.4 + .06 * i, h - .02, 7.85 + .04 * i), pal[(i + 1) % 4], 'knit' if i % 3 else 'patch', r=.28, seg=2 if i < 5 else 1, rot=Matrix.Rotation(R.uniform(-.05, .05) if i else 0, 3, 'Y')); y -= h
    hill = lambda x, z: -9.8 + max(0, -z - 8) * .5 + max(0, abs(x) - 15) * .4 + .5 * math.sin(x * .4) * math.cos(z * .5)
    quilt(B, -35, 35, -32, 13, 18, 11, [(.80, .60, .58), (.88, .72, .56), (.66, .58, .72), (.56, .68, .70), (.90, .80, .66)], hill, .45)
    for x, z, r, c in ((-14, -11.5, 3.2, CORAL), (-7.4, -16, 3.6, BUTTER), (.2, -12, 2.7, MINT), (7.2, -16.5, 3.7, LILAC), (14.5, -12, 3.2, SKY), (-20.5, -18, 3.8, SKY), (21, -18.5, 3.8, PEACH), (-1.6, -22, 3.5, PEACH), (-15.5, 1.5, 1.9, MINT), (16, .5, 2.0, CORAL)):
        yarn_ball(B, (x, hill(x, z) + r * .9, z), r, c, hill if r < 2.6 else None)
        if r > 3:
            for k in (-1, 1): d = Vector((k * .55, 1, -.15)).normalized(); o = Vector((x, hill(x, z) + r * .9, z)); bar(B, o + d * r * .6, o + d * r * 1.75, r * .05, (.93, .80, .58), 6, 'plastic'); ball(B, o + d * r * 1.8, (r * .12,) * 3, CORAL if k > 0 else SKY, 'plastic', 8, 5)
    for x, z, r, c in ((-2.6, -6, 1.2, SKY), (2.5, -6.5, 1.4, CORAL), (-12.2, -5.5, 1.1, BUTTER), (12.4, -6, 1.2, MINT), (2.2, 3.5, 1.1, BUTTER), (-2.4, 4.5, 1.0, LILAC)): button(B, (x, hill(x, z) + .85, z), r, c, Matrix.Rotation(.35, 3, 'X'))

def rampage():
    """One terrace 15.6 x 0.6 x 4.25, top y 4.41: a quilted mattress riding on clouds through a night sky."""
    top = 4.41; pal = [(.60, .56, .86), (.94, .72, .78), (.97, .90, .74), (.52, .70, .88), (.74, .64, .88)]
    quilt(G, -7.68, 7.68, -2.0, 2.0, 12, 3, pal, lambda x, z: top)
    for s in (-1, 1):                                                # rolled hem, flush with the top
        for i in range(6): slab(G, (-7.8 + 15.6 * (i + .5) / 6, top - .3, s * 2.0), (2.59, .598, .25), (.42, .40, .72), 'terry', r=.07, var=.02)
        slab(G, (s * 7.67, top - .3, 0), (.26, .598, 3.75), (.42, .40, .72), 'terry', r=.07, var=.02)
        for i in range(13): ball(G, (-7.5 + 15 * i / 12, top - .72, s * 2.08), (.14, .16, .14), BUTTER, n=7, m=5)      # bobble trim
    slab(G, (0, top - .85, 0), (14.6, .55, 3.7), (.97, .90, .74), 'terry', r=.25, seg=3)
    R.seed(8)
    for x, y, z, s in ((-5.6, 2.6, .3, 1.6), (-2.0, 2.3, .6, 1.9), (1.9, 2.4, .5, 1.8), (5.5, 2.6, .2, 1.65), (0, 1.1, -.3, 1.7), (-3.8, 1.5, -.5, 1.4), (3.8, 1.5, -.5, 1.4)): cloud(G, (x, y, z), s, (.93, .92, .99))
    for x, y, z, s in ((-11.5, 1.2, -5, 2.0), (11.8, -.4, -4.5, 2.2), (-7, -2.5, -8.5, 2.6), (3.5, -1.6, -8, 2.4), (14, 1.0, -11, 2.8), (-15, -3.5, -12, 3.2), (-1.5, -5.5, -13, 3.2), (8.8, -6, -12, 3.0), (-11, -6, 0, 2.2), (11, -6, 1, 2.4), (-4, 1.4, -13, 2.4)): cloud(B, (x, y, z), s, (.70, .68, .90) if z < -10 else (.82, .80, .96))
    tilt = Matrix.Rotation(-.55, 3, 'X')
    for i, (x, y, z, r) in enumerate(((-9.2, 3.2, -6, .8), (-4.6, 2.9, -7, 1.0), (.4, 3.3, -6.5, .7), (5.0, 2.6, -6.6, .9), (-13, 5, -9, 1.1), (8.0, .9, -6.5, .65), (-9.5, -1, -5, .6), (-1.6, .6, -6.5, .6), (14.5, 4.5, -8, .9), (2.6, 4.2, -11, 1.0), (-7.5, 3.6, -12, .9), (-12.5, -2.6, -3, .7), (13, -2.8, -3, .75))):
        star(B, (x, y, z), r, (BUTTER, (.98, .90, .70), PEACH)[i % 3], tilt @ Matrix.Rotation(R.uniform(-.4, .4), 3, 'Z')); bar(B, (x, y + r * .8, z - r * .4), (x, y + 14, z - 2), .02, (.80, .78, .95), 3)
    quilt(B, -34, 34, -34, 10, 14, 9, [(.30, .29, .58), (.26, .28, .54), (.34, .30, .60), (.28, .33, .62)], lambda x, z: -13 + max(0, -z - 4) * .25, .6)
    # a sleepy crescent moon
    c, n = Vector((9.4, 2.6, -8.5)), more(16); rim = []
    for i in range(n + 1): u = -1 + 2 * i / n; a = 1.95 * u; y = 2.32 * math.sin(u * math.pi / 2); rim.append((Vector((math.cos(a) * 2.5, math.sin(a) * 2.5, 0)), Vector((-.925 + 1.75 * (1 - (y / 2.32) ** 2), y, 0))))
    vs = []
    for o, q in rim: mid = (o + q) / 2; th = (o - q).length * .30; vs += [c + tilt @ o, c + tilt @ (mid + Vector((0, 0, th))), c + tilt @ q, c + tilt @ (mid - Vector((0, 0, th)))]
    B.add(vs, [[4 * i + k, 4 * i + 4 + k, 4 * i + 4 + (k + 1) % 4, 4 * i + (k + 1) % 4] for i in range(n) for k in range(4)], 'terry', (.99, .88, .56), UV['terry'], 'round')

def shroom():
    """Ellipse 10 x 7 (half axes), a shallow cone from y 1.72 at the rim to 2.22 in the middle: a tomato pincushion."""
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
    G.add(verts, faces, 'cushion', lambda p, n: [.80 + .20 * max(0, min(1, n.y * 1.6 + .5))] * 3, [[tex[i] for i in f] for f in faces], 'round', ao=.6)
    R.seed(5)                                                        # pins pushed into the side, well below the rim
    for i in range(14):
        a = 2 * math.pi * (i + .5) / 14 + R.uniform(-.08, .08); d = Vector((math.cos(a), -.10 - .25 * R.random(), math.sin(a))).normalized(); p = Vector((ex * .96 * math.cos(a), R.uniform(.2, .8), ez * .96 * math.sin(a))); l = R.uniform(1.1, 1.7)
        bar(G, p, p + d * l, .045, (.78, .80, .86), 5); ball(G, p + d * l, (.26, .26, .26), CANDY[i % 6], 'plastic', 10, 6)
    spool(G, (0, -10.8, 0), 4.6, 9.5, (.42, .66, .62), 22)
    cloth = [(.93, .90, .84), (.60, .76, .80), (.93, .90, .84), (.74, .84, .84)]; hill = lambda x, z: -10.8 + max(0, -z - 10) * .12
    quilt(B, -44, 44, -56, 14, 22, 18, cloth, hill, 0)             # the sewing table
    for x, z, r, h, c in ((-13.5, -8, 2.7, 7, SKY), (-18.5, -13, 3.0, 8.5, BUTTER), (-8, -15, 2.8, 6.5, CORAL), (13.5, -9, 2.8, 6, LILAC), (19, -13, 3.0, 9, MINT), (4, -17, 3.0, 7, PEACH), (-14.5, 3.5, 1.9, 4.2, CORAL), (15, 3, 1.9, 4, SKY)): spool(B, (x, hill(x, z), z), r, h, c, 12)
    for x, z, r, c in ((10.8, -15.5, 2.5, CORAL), (-2.8, -13, 2.0, MINT), (-21, -4, 2.6, LILAC), (21.5, -4, 2.6, PEACH)): yarn_ball(B, (x, hill(x, z) + r * .95, z), r, c, hill)
    for x, z, r, c in ((-10.5, -3.5, 1.3, BUTTER), (11.3, -2, 1.4, MINT), (-11.2, 7, 1.4, SKY), (10.5, 7, 1.3, CORAL), (7, -12, 1.4, SKY), (-5.5, 9, 1.1, LILAC), (5, 9, 1.2, BUTTER)): button(B, (x, hill(x, z) + .3, z), r, c, Matrix.Rotation(R.uniform(-.2, .2), 3, 'Z'))

def crag():
    """Two mirrored halves of a pillow fort: cushion walls, blanket walkways and ramps, a blanket bridge between.
    Written 1.5 m further back than the graybox; the last line moves it into place."""
    top, yard, hi = 8.43, 6.93, 10.43; L = .24                       # upper walk, courtyard, tower; blanket thickness
    for s in (-1, 1):
        wall = [(.93, .60, .50), (.96, .80, .52), (.94, .70, .62)] if s < 0 else [(.48, .68, .82), (.56, .78, .72), (.62, .64, .86)]
        rug, rug2 = ((.90, .46, .44), (.98, .90, .76)) if s < 0 else ((.36, .56, .80), (.94, .94, .90))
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
        blanket(2.0, 7.9, top, -5.0, .25, 6, 'x'); blanket(2.0, 2.9, top, -7.0, -5.0, 1, 'x'); blanket(.5, 2.0, top, -7.0, -1.5, 4, 'z'); blanket(6.6, 7.9, top, .25, 3.75, 4, 'z'); blanket(2.9, 7.9, hi, -7.0, -5.0, 5, 'x', (BUTTER, (.98, .92, .80)))
        for x, cy, cz, (c, sn), ln, cc, w in ((6.9, 9.1779, -3.6126, (.84030, .54213), 3.6892, (BUTTER, (.98, .92, .80)), 2.0), (1.25, 7.3807, -.20281, (.8779, .47885), 3.2825, (rug, rug2), 1.5)):
            rot = Matrix(((1, 0, 0), (0, c, -sn), (0, sn, c)))
            for i in range(5): slab(G, Vector((s * x, cy, cz)) + rot @ Vector((0, .3 - L / 2, ln * ((i + .5) / 5 - .5))), (w, L, ln / 5 - .004), cc[i % 2], 'knit', r=.035, rot=rot, var=0)
        R.seed(30)                                                   # battlements: plump pillows outside the walkway
        for k in range(4): slab(G, (s * (3.5 + k * 1.27), hi + .05, -7.42), (1.15, 1.1, .62), CANDY[(k + (s > 0) * 2) % 6], r=.2, rot=Matrix.Rotation(R.uniform(-.1, .1), 3, 'Z'))
        for k in range(6): slab(G, (s * 8.25, top - .05, -6.1 + k * 1.75), (.62, 1.0, 1.5), CANDY[(k + (s > 0) * 3) % 6], r=.2)
        x, y = s * 4.7, 5.6                                          # the stack of floor cushions under each half
        for i, (r, h) in enumerate(((3.35, 1.7), (3.0, 2.2), (3.3, 3.0), (3.1, 4.8))):
            y -= h; lathe(G, (x + R.uniform(-.12, .12), y, -1.6), [(r * .6, 0), (r * .97, .2 * h), (r, h * .6), (r * .6, h * 1.02)], (wall + CANDY)[(i * 2) % 9], 12, 'terry', squash=1.2)
        for e, z in ((3.1, -7.8), (7.8, -7.8)): bar(B, (s * e, hi - 1.5, z), (s * e, hi + 2.2, z), .09, (.97, .92, .84), 6, 'terry'); ball(B, (s * e, hi + 2.3, z), (.24,) * 3, BUTTER, n=8, m=5)
        bunting((s * 3.1, hi + 2.1, -7.8), (s * 7.8, hi + 2.1, -7.8), .35, 5, CANDY, .30, .6)
        a, b = sorted((s * .5, s * 2.0)); quilt(G, a, b, 1.25, 3.75, 1, 2, [(.97, .88, .68), wall[0]], lambda x, z: yard); a, b = sorted((s * 2.0, s * 6.6)); quilt(G, a, b, .25, 3.75, 3, 3, [(.97, .88, .68), *wall], lambda x, z: yard)
    slab(G, (0, yard - .42, 2.875), (.98, .8, 1.74), (.97, .88, .68), r=.06, q=0); quilt(G, -.5, .5, 2.0, 3.75, 1, 1, [(.97, .88, .68)], lambda x, z: yard)      # the bridge in the middle
    quilt(G, -.5, .5, 2.0, 2.0001, 1, 1, [(.97, .88, .68)], lambda x, z: yard - .01)
    bunting((-3.0, 10.9, -8.0), (3.0, 10.9, -8.0), .9, 8, CANDY, .30, .6)
    hill = lambda x, z: -5.8 + max(0, -z - 9) * .55 + max(0, abs(x) - 13) * .35 + .5 * math.sin(x * .4 + 1) * math.cos(z * .5)
    quilt(B, -29, 29, -31, 10, 14, 10, [(.46, .44, .68), (.56, .48, .70), (.42, .50, .70), (.64, .54, .72), (.50, .56, .74)], hill, .5)
    for x, z, r, k, c, l in ((-15.2, -15.5, 2.3, 'bear', (.80, .54, .38), .35), (0, -15.5, 2.2, 'bunny', (.95, .88, .88), 0), (15.2, -15.5, 2.3, 'cat', (.66, .66, .76), -.35)): buddy(B, (x, hill(x, z) + (2.6 if l else 3.0) * r, z), r, k, c, look=l)
    for i, (x, z) in enumerate(((-7.5, -15), (7.5, -15), (-14, -2), (14, -2))): puff(B, (x, hill(x, z) + 1.0, z), (4.4, 2.2, 3.4), CANDY[i], n=3, power=2.8, rot=Matrix.Rotation(.5 * (-1) ** i, 3, 'Y') @ Matrix.Rotation(.3, 3, 'X'))
    for i, (x, y, z) in enumerate(((-10, 10, -15), (-5, 12.5, -18), (5.5, 12, -17), (10.5, 9.5, -15))): star(B, (x, y, z), 1.0, BUTTER, Matrix.Rotation(-.5, 3, 'X') @ Matrix.Rotation(i, 3, 'Z'))
    for g in (G, B):
        for v in g.bm.verts: v.co.z += 1.5

# ---- build, bake, export ------------------------------------------------------------------------------
BUILDERS = {'football': football, 'hockey': hockey, 'bridgit': bridgit, 'rampage': rampage, 'shroom': shroom, 'crag': crag}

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
