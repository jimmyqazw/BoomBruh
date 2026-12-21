"""Blender (background) script: the red, blue and neutral flags. A thick wooden pole on a stitched leather weight, and
a large felt cloth with a sewn-on emblem.

blender -b --factory-startup --python tools/blender/flag_build.py -- red|blue|white|all [--quality low|medium|high] [--out DIR]

Two meshes: "Pole" (with the sleeve that holds the cloth) and "Cloth", modelled flat towards +x. The game bends the
cloth: assets/materials/flag_cloth.gdshader reads the flat position of each vertex as its place on the simulated grid
of scripts/components/flag_cloth.gd, so WIDTH, HEIGHT and BOTTOM below, times SCALE, must match that script.
Geometry is in Godot coordinates (y up), the origin at the foot of the pole.
"""
import math, os, sys
import bpy
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit_utils as kit
import prop_build as pb
from prop_build import smooth, disc, segment, polygon, pad, opt, ARGS, QUALITY

WIDTH, HEIGHT, BOTTOM = 1.20, .80, .95
SCALE = 5 / 6        # the finished flag; flag_cloth.gd holds the three sizes above times this
THICK = .013
FINE = {'low': dict(nx=16, ny=10, round=10, px=512, normal=False), 'medium': dict(nx=26, ny=16, round=16, px=768, normal=True),
        'high': dict(nx=38, ny=24, round=24, px=1024, normal=True)}[QUALITY]
CREAM, BROWN = np.array((.88, .81, .68)), np.array((.30, .19, .12))
# cloth, border, emblem, thread
LOOKS = {'red': ((.55, .13, .11), CREAM, CREAM, (.36, .05, .05)), 'blue': ((.13, .24, .46), CREAM, CREAM, (.05, .11, .28)),
         'white': ((.86, .80, .69), (.27, .25, .25), (.27, .25, .25), (.93, .88, .78))}


class Picture:
    """Felt painted by position in metres. d: distance to a shape, negative inside."""
    def __init__(s, w, h, wide, high, col, seed):
        s.u, s.v = np.meshgrid((np.arange(w) + .5) / w * wide, (np.arange(h) + .5) / h * high); s.px = wide / w
        n = max(w, h); s.seed = seed
        soft = pb.fbm(n, 1.6, seed)[:h, :w]; fuzz = pb.fbm(n, .55, seed + 1)[:h, :w]; fibre = pb.fbm(n, 0, seed + 2, n * .12, n * .34)[:h, :w]
        twill = .5 + .5 * np.sin((s.u + s.v) / .0085 * 2 * math.pi)
        s.grain = .16 * (soft - .5) + .20 * (fuzz - .5) + .11 * (fibre - .5) + .07 * (twill - .5)
        s.rgb = np.ones((h, w, 3)) * np.array(col, float); s.h = .5 * fibre + .35 * twill + .5 * fuzz
    def fill(s, d, col, rise=0.):
        m = np.clip(.5 - d / (1.5 * s.px), 0, 1); s.rgb = s.rgb * (1 - m[..., None]) + np.array(col, float) * m[..., None]; s.h = s.h + rise * smooth(.003, -.006, d)
    def shade(s, d, w, k): e = np.exp(-(d / w) ** 2); s.rgb = s.rgb * (1 - k * e)[..., None]; s.h = s.h - 1.2 * k * e
    def sew(s, d, along, col, step=.026, w=.0032):
        on = np.maximum(np.abs(d) - w, (np.abs((along / step) % 1 - .5) - .33) * step); s.shade(np.maximum(on, 0), .005, .35); s.fill(on, col, 1.2)
    def patch(s, d, along, col, thread):
        """A sewn-on piece: a shadow around it, a raised edge, stitches just inside."""
        s.shade(np.maximum(d, 0), .010, .38); s.fill(d, col, 1.6); s.sew(d + .012, along, thread)
    def done(s): return np.clip(s.rgb * (1 + s.grain)[..., None], 0, 1), s.h


def paw(u, v):
    """Four toes over a rounded pad."""
    d = np.minimum(np.hypot(u / 1.12, (v + .055)) - .098, segment(u, v, (-.055, -.092), (.055, -.092), .062))
    for x, y, r in ((-.142, .035, .042), (-.055, .108, .047), (.055, .108, .047), (.142, .035, .042)): d = np.minimum(d, np.hypot((u - x), (v - y) * .82) - r)
    return d

def star(u, v, r):
    pts = [((r if i % 2 == 0 else r * .52) * math.sin(i * math.pi / 5), (r if i % 2 == 0 else r * .52) * math.cos(i * math.pi / 5)) for i in range(10)]
    return polygon(u, v, pts) - .012

def cloth_picture(look):
    col, border, emblem, thread = LOOKS[look]; w = FINE['px']; h = int(w * HEIGHT / WIDTH) // 4 * 4; s = Picture(w, h, WIDTH, HEIGHT, col, 3)
    edge = np.minimum(np.minimum(s.v, HEIGHT - s.v), WIDTH - s.u); along = np.where(edge == WIDTH - s.u, s.v, s.u)
    s.shade(edge - .092, .010, .35); s.fill(edge - .092, border, 1.4); s.sew(edge - .079, along, thread); s.sew(edge - .016, along, thread, .022, .0026)
    s.shade(edge, .008, .35)
    s.fill(s.u - .085, np.array(col) * .84, .8); s.sew(s.u - .073, s.v, border if look != 'white' else (.27, .25, .25)); s.shade(s.u - .088, .006, .35)
    u, v = s.u - .597, s.v - HEIGHT / 2
    s.patch(paw(u / 1.28, v / 1.28) * 1.28 if look != 'white' else star(u, v + .015, .265), np.arctan2(v, u) * .2, emblem, thread if look != 'white' else (.86, .80, .69))
    return s.done()


# The pole's picture, three strips side by side: wood, leather, sleeve cloth.
def pole_picture(look):
    n = 256; rgb = np.ones((n, n, 3)); h = np.zeros((n, n)); u, v = np.meshgrid((np.arange(n) + .5) / n, (np.arange(n) + .5) / n)
    warp = pb.fbm(n, 1.5, 9); line = .5 + .5 * np.sin((u * 3 * 9 + warp * 5 + .5 * np.sin(v * 9)) * 2 * math.pi); fine = pb.fbm(n, .3, 11, 20, 110)
    wood = np.array((.50, .31, .17)) * (.80 + .30 * line * .6 + .30 * (fine - .5) + .18 * (warp - .5))[..., None]
    leather = np.array((.36, .21, .13)) * (1 + .5 * (pb.fbm(n, .9, 13, 6, 90) - .5) + .25 * (warp - .5))[..., None]
    felt = np.array(LOOKS[look][0]) * .88 * (1 + .30 * (pb.fbm(n, .5, 15) - .5))[..., None]
    for i, part in enumerate((wood, leather, felt)): at = slice(i * n // 3, (i + 1) * n // 3 if i < 2 else n); rgb[:, at] = part[:, at]; h[:, at] = part[:, at].mean(-1) * 6
    # a stitched ring on the leather, its height on the strip is the distance along the profile
    on = np.maximum(np.abs(v - .60) - .012, (np.abs((u * 3 * 26 / 1) % 1 - .5) - .30) / 78); m = (np.clip(.5 - on * n, 0, 1) * ((u > .34) & (u < .66)))[..., None]; rgb = rgb * (1 - m) + CREAM * m
    return np.clip(rgb, 0, 1), h


def material(name, rgb, high, rough):
    mat = bpy.data.materials.new(name); mat.use_nodes = True; nt = mat.node_tree; shader = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); shader.inputs['Roughness'].default_value = rough
    tex = nt.nodes.new('ShaderNodeTexImage'); tex.image = pb.picture(name + '_basecolor', rgb); nt.links.new(tex.outputs['Color'], shader.inputs['Base Color'])
    if FINE['normal']:
        k = 1.1 * rgb.shape[1] / 768; n = np.dstack([-np.gradient(high, axis=1) * k, -np.gradient(high, axis=0) * k, np.ones_like(high)]); n = n / np.linalg.norm(n, axis=2, keepdims=True) * .5 + .5
        t = nt.nodes.new('ShaderNodeTexImage'); t.image = pb.picture(name + '_normal', n, True); nm = nt.nodes.new('ShaderNodeNormalMap'); nt.links.new(t.outputs['Color'], nm.inputs['Color']); nt.links.new(nm.outputs['Normal'], shader.inputs['Normal'])
    return mat

def add(name, m, mat, smooth_faces=True):
    me = bpy.data.meshes.new(name); me.from_pydata([(x * SCALE, -z * SCALE, y * SCALE) for x, y, z in m.v], [], m.f); me.uv_layers.new(name='UVMap').data.foreach_set('uv', np.array(m.uv, np.float32).ravel())
    me.polygons.foreach_set('use_smooth', [smooth_faces] * len(me.polygons)); assert not me.validate(verbose=True); me.materials.append(mat)
    bpy.context.scene.collection.objects.link(bpy.data.objects.new(name, me))

def turned(m, prof, strip, n, key):
    """A turned piece around the pole. prof: (radius, height) from bottom to top. strip: which third of the picture."""
    walk = np.cumsum([0] + [math.dist(a, b) for a, b in zip(prof, prof[1:])]); walk = walk / walk[-1]
    rows = [[m.vertex((r * math.cos(t * 2 * math.pi / n), h, -r * math.sin(t * 2 * math.pi / n)), key) for t in range(n)] for r, h in prof]
    uv = lambda t, j: ((strip + .04 + .92 * t / n) / 3, .02 + .96 * walk[j])
    for j in range(len(prof) - 1):
        for t in range(n): m.face([rows[j][t], rows[j][(t + 1) % n], rows[j + 1][(t + 1) % n], rows[j + 1][t]], [uv(t, j), uv(t + 1, j), uv(t + 1, j + 1), uv(t, j + 1)])

def arc(r, y, a, b, n, flat=1.): return [(max(r * math.cos(t), 0) if abs(abs(t) - math.pi / 2) > 1e-6 else 0, y + r * flat * math.sin(t)) for t in np.linspace(a, b, n)]

def pole():
    m = pb.Mesh(); n = FINE['round']; k = {'low': 4, 'medium': 6, 'high': 9}[QUALITY]; q = math.pi / 2
    side = [(.150 + .030 * math.cos(t), .036 + .036 * math.sin(t)) for t in np.linspace(-q, q, k + 1)]
    turned(m, [(0, 0)] + side + [(.075, .088), (.052, .090), (0, .090)], 1, n + 4, 'weight')
    turned(m, [(0, .080), (.074, .080), (.074, .122), (.054, .138), (.050, .6), (.047, 1.80), (0, 1.80)], 0, n, 'pole')
    turned(m, [(.045, BOTTOM - .012), (.064, BOTTOM - .008), (.067, BOTTOM + .02), (.067, BOTTOM + HEIGHT - .02), (.064, BOTTOM + HEIGHT + .008), (.045, BOTTOM + HEIGHT + .012)], 2, n, 'sleeve')
    turned(m, [(0, 1.780), (.064, 1.782), (.066, 1.800), (.044, 1.814)] + arc(.086, 1.886, -1.0, q, k + 2), 0, n, 'knob')
    return m

def cloth():
    """A flat pad: front (+z), back and a rim. The hoist edge starts at the middle of the pole, inside the sleeve."""
    m = pb.Mesh(); nx, ny = FINE['nx'], FINE['ny']; at = lambda i, j, s: m.vertex((WIDTH * i / nx, BOTTOM + HEIGHT * j / ny, s * THICK * (.35 if j in (0, ny) or i == nx else 1)), 'cloth')
    uv = lambda i, j: (.002 + .996 * i / nx, .002 + .996 * j / ny)
    for i in range(nx):
        for j in range(ny):
            c = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            m.face([at(*p, 1) for p in c], [uv(*p) for p in c]); m.face([at(*p, -1) for p in c][::-1], [uv(*p) for p in c][::-1])
    ring = [(i, 0) for i in range(nx)] + [(nx, j) for j in range(ny)] + [(i, ny) for i in range(nx, 0, -1)] + [(0, j) for j in range(ny, 0, -1)]
    for a, b in zip(ring, ring[1:] + ring[:1]): m.face([at(*a, -1), at(*b, -1), at(*b, 1), at(*a, 1)], [uv(*a), uv(*b), uv(*b), uv(*a)])
    return m


def build(look, out):
    bpy.ops.wm.read_factory_settings(use_empty=True); name = 'flag_' + look
    add('Pole', pole(), material('pole', *pole_picture(look), .62)); add('Cloth', cloth(), material('cloth', *cloth_picture(look), .92))
    kit.export_glb(os.path.join(out, name, name + ('' if QUALITY == 'low' else '_' + QUALITY) + '.glb'), origin='scene')

if __name__ == '__main__':
    root = opt('--out', os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'models', 'items'))
    for look in (list(LOOKS) if ARGS[0] == 'all' else ARGS[0].split(',')): build(look, os.path.abspath(root))
