"""Blender (background) script: build an arena's look on top of its graybox, so the model lines up with
the collision shapes that stay in scenes/arenas/<arena>.tscn (only the meshes are swapped in T-506).

blender -b --factory-startup --python tools/blender/arena_build.py -- football|bridgit [--out assets/models/arenas/arena_<name>.glb] [--renders DIR]

Everything is placed in Godot coordinates (x right, y up, z toward the camera) and converted to Blender
(x, -z, y). The playing surface is exactly the graybox's top at y 0; nothing with collision is added, so
decorations stand outside the area the characters can reach (beyond the edges, over the void).
Materials are flat-coloured Principled BSDF (toy plastic, roughness 0.38-0.52, BLENDER_PIPELINE.md 2).
Bridgit is built from a Tripo wooden arch block (tools/blender/sources/block_arch.glb): painted copies
for the span, plain copies (its own texture, cut to 1024 px) as the piers, plus boxes in a generated wood grain.
"""
import math, os, random, sys
import bpy, bmesh
from mathutils import Matrix, Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit_utils as kit

args = sys.argv[sys.argv.index('--') + 1:]
ARENA = args[0]
def opt(name, default=None):
    return args[args.index(name) + 1] if name in args else default
OUT = opt('--out', f'assets/models/arenas/arena_{ARENA}.glb')
RENDERS = opt('--renders')
random.seed(7)

def g2b(x, y, z): return Vector((x, -z, y))

# ---- materials ------------------------------------------------------------------------------
MATS = {}
def mat(name, rgb, rough=0.5, metal=0.0):
    if name in MATS: return MATS[name]
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = (*[c ** 2.2 for c in rgb], 1)   # sRGB in, linear stored
    b.inputs['Roughness'].default_value = rough; b.inputs['Metallic'].default_value = metal
    MATS[name] = m; return m

# ---- wood: a generated tileable grain (grey, so one image serves every colour via the base colour factor)
GRAIN = {}
def grain_images(n=512):
    if GRAIN: return GRAIN['base'], GRAIN['normal']
    import numpy as np
    rng = np.random.default_rng(3)
    u, v = np.meshgrid(np.arange(n) / n, np.arange(n) / n)          # rows = v, columns = u
    def waves(ku, kv, count, amp):   # periodic noise from integer frequencies, so the image tiles
        s = np.zeros_like(u)
        for _ in range(count):
            a, b = rng.integers(*ku), rng.integers(*kv)
            s += amp * np.sin(2 * np.pi * (a * u + b * v) + rng.uniform(0, 6.3))
        return s
    t = 9 * v + 0.9 * waves((1, 3), (0, 4), 7, 1.0) / 7 + 0.25 * waves((3, 7), (1, 6), 5, 1.0) / 5   # rings along u, irregular
    ring = (0.5 + 0.5 * np.sin(2 * np.pi * t)) ** 6
    fibre = waves((0, 3), (40, 140), 24, 1.0) / 24             # fine streaks along u
    lum = np.clip(0.96 - 0.09 * ring - 0.09 * fibre, 0, 1)
    h = -lum
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * n / 2 * 0.004; dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * n / 2 * 0.004
    nrm = np.dstack([-dx, -dy, np.ones_like(h)]); nrm /= np.linalg.norm(nrm, axis=2, keepdims=True)
    def image(name, rgb, colour):
        img = bpy.data.images.new(name, n, n); img.colorspace_settings.name = colour
        img.pixels.foreach_set(np.dstack([rgb, np.ones((n, n))]).astype(np.float32).ravel())
        img.pack(); return img
    GRAIN['base'] = image('wood_grain', np.dstack([lum] * 3), 'sRGB')
    GRAIN['normal'] = image('wood_grain_normal', nrm * 0.5 + 0.5, 'Non-Color')
    return GRAIN['base'], GRAIN['normal']

def wood(name, rgb, rough=0.55):
    """Wood (plain or painted): grain image x colour (exported as glTF base colour factor) + grain normal."""
    if name in MATS: return MATS[name]
    base, normal = grain_images()
    m = bpy.data.materials.new(name); m.use_nodes = True; nt = m.node_tree
    b = nt.nodes['Principled BSDF']; b.inputs['Roughness'].default_value = rough
    ti = nt.nodes.new('ShaderNodeTexImage'); ti.image = base
    mix = nt.nodes.new('ShaderNodeMix'); mix.data_type = 'RGBA'; mix.blend_type = 'MULTIPLY'
    mix.inputs['Factor'].default_value = 1.0
    mix.inputs[7].default_value = (*[c ** 2.2 for c in rgb], 1)
    nt.links.new(ti.outputs['Color'], mix.inputs[6]); nt.links.new(mix.outputs[2], b.inputs['Base Color'])
    tn = nt.nodes.new('ShaderNodeTexImage'); tn.image = normal
    nm = nt.nodes.new('ShaderNodeNormalMap'); nt.links.new(tn.outputs['Color'], nm.inputs['Color'])
    nt.links.new(nm.outputs['Normal'], b.inputs['Normal'])
    MATS[name] = m; return m

def grain_uv(o, along='x', scale=1.0):
    """Box-project UVs in Godot space so the grain runs along `along` ('x' = across the bridge, 'y' = up a post)."""
    me = o.data; uv = (me.uv_layers.get('UVMap') or me.uv_layers.new(name='UVMap')).data
    for p in me.polygons:
        n = p.normal; gn = (abs(n.x), abs(n.z), abs(n.y))          # Godot x, y, z
        for li in p.loop_indices:
            b = me.vertices[me.loops[li].vertex_index].co; x, y, z = b.x, b.z, -b.y
            if gn[1] >= max(gn[0], gn[2]): a, c = (x, z) if along == 'x' else (z, x)    # top / bottom
            elif gn[2] >= gn[0]: a, c = (x, y) if along == 'x' else (y, x)             # faces toward +-z
            else: a, c = (z, y) if along != 'y' else (y, z)                           # faces toward +-x
            uv[li].uv = (a / scale, c / scale)

# ---- geometry helpers (all sizes and positions in Godot space) ---------------------------------
PARTS = []
def new_obj(name, bm, material):
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
    if isinstance(material, (list, tuple)):
        for m in material: me.materials.append(m)
    else: me.materials.append(material)
    PARTS.append(o); return o

def box(name, c, s, material, bevel=0.0, segs=2):
    """Box centred at c (Godot) with size s (Godot x, y, z); optional rounded edges."""
    bm = bmesh.new(); bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts: v.co = g2b(c[0] + v.co.x * s[0], c[1] + v.co.z * s[1], c[2] - v.co.y * s[2])
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=segs, affect='EDGES', profile=0.5)
    return new_obj(name, bm, material)

def cyl(name, c, r, h, material, n=12, r_top=None, axis='y'):
    """Cylinder (or cone with r_top) standing on c (Godot) along +y, or lying along x/z."""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=n, radius1=r, radius2=r if r_top is None else r_top, depth=h)
    for v in bm.verts:
        x, y, z = v.co.x, v.co.y, v.co.z + h / 2          # Blender cone: along its z, from 0 to h
        if axis == 'y': p = (c[0] + x, c[1] + z, c[2] + y)
        elif axis == 'x': p = (c[0] + z, c[1] + x, c[2] + y)
        else: p = (c[0] + x, c[1] + y, c[2] + z)
        v.co = g2b(*p)
    return new_obj(name, bm, material)

def quad(name, x0, x1, z0, z1, y, material):
    """Flat rectangle facing up, at height y."""
    bm = bmesh.new()
    vs = [bm.verts.new(g2b(x, y, z)) for x, z in ((x0, z0), (x0, z1), (x1, z1), (x1, z0))]
    f = bm.faces.new(vs); f.normal_update()
    if f.normal.z < 0: f.normal_flip()
    return new_obj(name, bm, material)

def ring(name, cx, cz, r, w, y, material, n=40):
    bm = bmesh.new(); outer, inner = [], []
    for i in range(n):
        a = 2 * math.pi * i / n
        outer.append(bm.verts.new(g2b(cx + (r + w / 2) * math.cos(a), y, cz + (r + w / 2) * math.sin(a))))
        inner.append(bm.verts.new(g2b(cx + (r - w / 2) * math.cos(a), y, cz + (r - w / 2) * math.sin(a))))
    for i in range(n):
        j = (i + 1) % n; f = bm.faces.new((outer[i], outer[j], inner[j], inner[i])); f.normal_update()
        if f.normal.z < 0: f.normal_flip()
    return new_obj(name, bm, material)

def disc(name, cx, cz, r, y, material, n=16):
    bm = bmesh.new(); c = bm.verts.new(g2b(cx, y, cz))
    rim = [bm.verts.new(g2b(cx + r * math.cos(2 * math.pi * i / n), y, cz + r * math.sin(2 * math.pi * i / n))) for i in range(n)]
    for i in range(n):
        f = bm.faces.new((c, rim[i], rim[(i + 1) % n])); f.normal_update()
        if f.normal.z < 0: f.normal_flip()
    return new_obj(name, bm, material)

def island(name, x0, x1, z0, z1, top, depth, mats, rough=0.18, n_side=10):
    """Floating rock under a rectangle: rounded-rectangle rings that shrink and wobble going down.
    mats = (soil, rock); the top ring sits just under `top` so the surface above it stays clean."""
    bm = bmesh.new(); cx, cz, hx, hz = (x0 + x1) / 2, (z0 + z1) / 2, (x1 - x0) / 2, (z1 - z0) / 2
    levels = [(0.0, 1.0), (0.35, 0.97), (0.55, 0.86), (0.75, 0.62), (0.9, 0.34), (1.0, 0.08)]
    def outline(k):
        pts = []; nx, nz = max(3, int(n_side * hx / max(hx, hz))), max(3, int(n_side * hz / max(hx, hz)))
        for i in range(nx): pts.append((-1 + 2 * i / nx, -1))
        for i in range(nz): pts.append((1, -1 + 2 * i / nz))
        for i in range(nx): pts.append((1 - 2 * i / nx, 1))
        for i in range(nz): pts.append((-1, 1 - 2 * i / nz))
        return [(u * hx * k, w * hz * k) for u, w in pts]
    rings = []
    for li, (t, k) in enumerate(levels):
        y = top - t * depth; ring_v = []
        for u, w in outline(k):
            j = 0 if li == 0 else rough * min(hx, hz) * k
            ring_v.append(bm.verts.new(g2b(cx + u + random.uniform(-j, j), y + (0 if li == 0 else random.uniform(-j, j) * .5), cz + w + random.uniform(-j, j))))
        rings.append(ring_v)
    n = len(rings[0])
    for a, b in zip(rings, rings[1:]):
        for i in range(n):
            j = (i + 1) % n; bm.faces.new((a[i], a[j], b[j], b[i]))
    bottom = bm.verts.new(g2b(cx, top - depth * 1.05, cz))
    for i in range(n): bm.faces.new((rings[-1][i], rings[-1][(i + 1) % n], bottom))
    bm.faces.new(list(reversed(rings[0])))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:   # soil band near the top, rock below
        f.material_index = 0 if f.calc_center_median().z > g2b(0, top - depth * 0.3, 0).z else 1
    return new_obj(name, bm, list(mats))


BLOCK = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'sources', 'block_arch.glb')
_block = {}
def arch(name, x0, x1, y0, y1, z0, z1, material=None):
    """The arch block stretched to a box (Godot x0..x1, y0..y1, z0..z1), its length along x so the opening
    faces the camera. material None keeps the block's own texture (cut to 1024 px)."""
    if not _block:
        before = set(bpy.data.objects); bpy.ops.import_scene.gltf(filepath=BLOCK)
        src = [o for o in bpy.data.objects if o not in before and o.type == 'MESH'][0]
        src.data.transform(src.matrix_world); _block['mesh'] = src.data; _block['mat'] = src.data.materials[0]
        for img in {n.image for n in _block['mat'].node_tree.nodes if n.type == 'TEX_IMAGE'}:
            if img.size[0] > 1024: img.scale(1024, 1024)
        bpy.data.objects.remove(src); _block['mat'].name = 'wood_block'
        vs = [v.co for v in _block['mesh'].vertices]
        _block['lo'] = [min(c[i] for c in vs) for i in range(3)]; _block['hi'] = [max(c[i] for c in vs) for i in range(3)]
    me = _block['mesh'].copy(); me.name = name; lo, hi = _block['lo'], _block['hi']
    me.uv_layers[0].name = 'UVMap'
    for v in me.vertices:   # block: width Blender x, length Blender y, height Blender z
        w, l, h = [(v.co[i] - lo[i]) / (hi[i] - lo[i]) for i in range(3)]
        v.co = g2b(x0 + l * (x1 - x0), y0 + h * (y1 - y0), z0 + w * (z1 - z0))
    me.update()
    o = bpy.data.objects.new(name, me); bpy.context.scene.collection.objects.link(o)
    me.materials.clear(); me.materials.append(material or _block['mat'])
    if material: grain_uv(o, 'x')
    PARTS.append(o); return o

def wbox(name, c, s, material, along='x', bevel=0.05):
    o = box(name, c, s, material, bevel=bevel, segs=1); grain_uv(o, along); return o


# ---- arenas -------------------------------------------------------------------------------------
def football():
    """scenes/arenas/arena_football.tscn: pitch 26 x 11.4 (top at y 0, 1 m thick), white lines at
    x 0 and +-6.5, end zones x 11..13 (west team 1, east team 2). No walls: the edges drop into the void."""
    L, W = 26.0, 11.4; hx, hz = L / 2, W / 2
    grass_a, grass_b = mat('grass_light', (.42, .66, .36)), mat('grass_dark', (.35, .58, .31))
    soil, rock = mat('soil', (.47, .33, .22), .52), mat('rock', (.38, .35, .33), .52)
    line = mat('line_white', (.96, .95, .90), .45)
    west, east = mat('team1_west', (.85, .36, .30), .45), mat('team2_east', (.30, .48, .86), .45)
    post = mat('post_white', (.97, .97, .97), .38); net = mat('net_grey', (.82, .84, .86), .5)
    seat_w, seat_e = mat('seat_west', (.80, .30, .26), .42), mat('seat_east', (.26, .42, .80), .42)
    stand = mat('stand_concrete', (.74, .73, .70), .5)

    # pitch body: the graybox box (26 x 1 x 11.4, top at y 0) with rounded edges, grass on top
    body = box('Pitch', (0, -0.5, 0), (L, 1.0, W), soil, bevel=0.12, segs=2)
    body.data.materials.append(grass_b)
    for p in body.data.polygons:
        if p.normal.z > 0.3: p.material_index = 1
    island('PitchRock', -hx + .2, hx - .2, -hz + .2, hz - .2, -0.9, 5.0, (soil, rock))
    # mowing stripes between the end zones (2 m wide), end zones in the team colours
    e = 0.13   # stay inside the rounded edge
    for i in range(11):
        x0 = -11 + 2 * i
        quad(f'Stripe{i}', x0, x0 + 2, -hz + e, hz - e, 0.003, grass_a if i % 2 == 0 else grass_b)
    quad('WestZone', -hx + e, -11, -hz + e, hz - e, 0.003, west)
    quad('EastZone', 11, hx - e, -hz + e, hz - e, 0.003, east)
    # lines: the graybox's three (x 0, +-6.5), the goal lines (x +-11), the side lines, centre circle
    for x in (-11, -6.5, 0, 6.5, 11):
        quad(f'Line{x:+}', x - .04, x + .04, -hz + e, hz - e, 0.006, line)
    for z in (-hz + e + .04, hz - e - .04):
        quad(f'Side{z:+.1f}', -11, 11, z - .04, z + .04, 0.006, line)
    ring('CentreCircle', 0, 0, 1.8, 0.08, 0.006, line)
    disc('CentreSpot', 0, 0, 0.12, 0.006, line)

    # goals: frames beyond each end over the void (decoration only, the goal is the painted zone).
    # They stand LOW (base top at y -0.5) so nothing next to the pitch looks like ground to step on.
    G0 = -0.5
    for side, m_team, name in ((-1, west, 'West'), (1, east, 'East')):
        gx = side * (hx + 0.9); depth = 1.4
        island(f'{name}GoalRock', gx - .7, gx + .7, -3.4, 3.4, G0 - 0.25, 2.2, (soil, rock), n_side=6)
        box(f'{name}GoalBase', (gx, G0 - 0.15, 0), (1.5, 0.3, 7.0), stand, bevel=.06)
        for z in (-3.0, 3.0):
            cyl(f'{name}Post{z:+}', (gx - side * .55, G0, z), .09, 2.2, post, n=10)
            cyl(f'{name}BackPost{z:+}', (gx + side * .55, G0, z), .06, 1.5, net, n=8)
        cyl(f'{name}Bar', (gx - side * .55, G0 + 2.2, 0), .09, 6.0, post, n=10, axis='z')
        cyl(f'{name}BackBar', (gx + side * .55, G0 + 1.5, 0), .06, 6.0, net, n=8, axis='z')
        for z in (-3.0, 3.0):   # side braces from the crossbar down to the back
            bm = bmesh.new(); a, b = g2b(gx - side * .55, G0 + 2.2, z), g2b(gx + side * .55, G0 + 1.5, z)
            d = b - a; mid = (a + b) / 2
            bmesh.ops.create_cone(bm, cap_ends=True, segments=6, radius1=.05, radius2=.05, depth=d.length)
            rot = Vector((0, 0, 1)).rotation_difference(d.normalized())
            for v in bm.verts: v.co = rot @ v.co + mid
            new_obj(f'{name}Brace{z:+}', bm, net)
        for k in range(1, 6):   # net: a few rods across the back, low poly
            cyl(f'{name}Net{k}', (gx + side * .55, G0 + 1.5 * k / 6, 0), .02, 6.0, net, n=4, axis='z')
        box(f'{name}Banner', (gx + side * .55, G0 + 2.65, 0), (.08, .5, 3.2), m_team, bevel=.03)

    # stands: a floating bleacher island along each long side, seats in the two team colours
    for sz in (-1, 1):
        z_in, z_out = sz * (hz + 3.0), sz * (hz + 6.4); z0, z1 = min(z_in, z_out), max(z_in, z_out)
        island(f'StandRock{sz:+}', -10.5, 10.5, z0 - .1, z1 + .1, -0.3, 3.2, (soil, rock))
        box(f'StandBase{sz:+}', (0, -0.15, (z0 + z1) / 2), (21.0, 0.3, z1 - z0 + .2), stand, bevel=.08)
        for tier in range(3):   # three steps rising away from the pitch
            zc = z_in + sz * (0.6 + tier * 1.0); h = 0.45 * (tier + 1)
            box(f'Step{sz:+}{tier}', (0, h / 2, zc), (20.0, h, 1.0), stand, bevel=.05)
            for half, m in ((-1, seat_w), (1, seat_e)):
                for k in range(9):   # seats as small rounded blocks
                    x = half * (1.2 + k * 1.0)
                    box(f'Seat{sz:+}{tier}{half:+}{k}', (x, h + .12, zc + sz * .15), (.7, .24, .45), m, bevel=.06, segs=1)
        box(f'Scoreboard{sz:+}', (0, 2.3, z_out - sz * .25), (4.0, 1.4, .25), stand, bevel=.06)
        box(f'ScoreWest{sz:+}', (-1, 2.3, z_out - sz * .4), (1.6, .9, .08), west, bevel=.02, segs=1)
        box(f'ScoreEast{sz:+}', (1, 2.3, z_out - sz * .4), (1.6, .9, .08), east, bevel=.02, segs=1)

    # corner flags: on little rocks just off each corner
    flag = mat('flag_yellow', (.98, .82, .25), .45)
    for cx in (-1, 1):
        for cz in (-1, 1):
            x, z = cx * (hx + .55), cz * (hz + .55)
            island(f'FlagRock{cx:+}{cz:+}', x - .35, x + .35, z - .35, z + .35, G0, 1.0, (soil, rock), n_side=4)
            cyl(f'FlagPole{cx:+}{cz:+}', (x, G0, z), .03, 1.5, post, n=6)
            bm = bmesh.new()
            vs = [bm.verts.new(g2b(x, 0.92, z)), bm.verts.new(g2b(x, 0.62, z)), bm.verts.new(g2b(x - cx * .38, .77, z))]
            bm.faces.new(vs); new_obj(f'Flag{cx:+}{cz:+}', bm, flag)


def bridgit():
    """scenes/arenas/arena_bridgit.tscn: two platforms 3.5 x 5.25 (x 4..7.5 each side, top y 0, 1 m thick)
    joined by a span 8 x 1.5 (x -4..4, 0.36 thick). A toy-block bridge: four painted arch blocks make the span,
    natural ones stand under the platforms (the graybox piers, 3 x 1.6 x 4.4 at y -2.6..-1), square posts
    under the span joints, a beam below tying it together, each pier on a floating rock."""
    plain = wood('wood_plain', (.82, .58, .34), .6)
    dark = wood('wood_dark', (.60, .40, .24), .65)
    paints = [wood('paint_red', (.88, .34, .28), .45), wood('paint_yellow', (.98, .80, .28), .45),
              wood('paint_green', (.38, .72, .38), .45), wood('paint_blue', (.30, .52, .90), .45)]
    soil, rock = mat('soil', (.47, .33, .22), .52), mat('rock', (.38, .35, .33), .52)
    for i, m in enumerate(paints):   # the span: four arch blocks, 2 m each, bottoms at -0.95
        arch(f'Span{i}', -4 + 2 * i, -2 + 2 * i, -0.95, 0.0, -0.75, 0.75, m)
    for side, name in ((-1, 'West'), (1, 'East')):
        cx = side * 5.75
        wbox(f'{name}Deck', (cx, -0.5, 0), (3.5, 1.0, 5.25), plain, bevel=.08)
        arch(f'{name}Pier', cx - 1.5, cx + 1.5, -2.6, -1.0, -2.2, 2.2)          # the user's block as it is
        island(f'{name}Rock', cx - 1.4, cx + 1.4, -2.0, 2.0, -2.62, 2.4, (soil, rock), n_side=8)
    for x in (-2.0, 0.0, 2.0):   # posts under the span joints, standing on the beam
        wbox(f'Post{x:+}', (x, -1.775, 0), (.42, 1.65, .8), plain, along='y')
    wbox('Beam', (0, -2.8, 0), (9.6, .4, 1.0), dark)
    for x in (-3.0, -1.0, 1.0, 3.0):   # small blocks under each arch opening, sitting on the beam
        wbox(f'Cube{x:+}', (x, -2.42, 0), (.36, .36, .36), paints[int((x + 3) / 2)], bevel=.04)


def rampage():
    """scenes/arenas/arena_rampage.tscn: one terrace 15.6 x 0.6 x 4.25 (top y 4.41) on a 'building'
    15.4 x 5 x 4.05 (y -1..4). Built in scene coordinates; the export moves it down 4.41 so the ground is
    at y 0 (BLENDER_PIPELINE.md 1), and the model node goes back up 4.41 in T-506.
    A toy-block tower: plank deck, a row of arch blocks, block pillars and courses, towers behind."""
    plain = wood('wood_plain', (.82, .58, .34), .6)
    light = wood('wood_light', (.90, .70, .46), .6)
    dark = wood('wood_dark', (.60, .40, .24), .65)
    paints = [wood('paint_red', (.88, .34, .28), .45), wood('paint_yellow', (.98, .80, .28), .45),
              wood('paint_green', (.38, .72, .38), .45), wood('paint_blue', (.30, .52, .90), .45)]
    soil, rock = mat('soil', (.47, .33, .22), .52), mat('rock', (.38, .35, .33), .52)
    TOP, L, W = 4.41, 15.6, 4.25
    # deck: five planks across the terrace (grain front to back), thin seams between them
    n = 5; pw = L / n
    for i in range(n):
        x = -L / 2 + pw * (i + .5)
        o = wbox(f'Plank{i}', (x, TOP - 0.3, 0), (pw - 0.03, 0.6, W), light if i % 2 else plain, along='x', bevel=.05)
        grain_uv(o, 'y')   # 'y' turns the top grain to run along z
    # under the deck: five arch blocks facing the camera, painted, then wooden courses down to the base
    for i in range(n):
        x0 = -7.7 + 3.08 * i
        arch(f'Arch{i}', x0, x0 + 3.08, 2.3, 3.81, -2.0, 2.0, paints[i % 4])
    for i in range(n + 1):   # pillars under the arch joints (the end ones flush with the building)
        x = max(-7.25, min(7.25, -7.7 + 3.08 * i))
        wbox(f'Pillar{i}', (x, 0.9, 0), (0.9, 2.8, 3.6), plain, along='y')
    for i in range(n):   # loose toy blocks between the pillars, alternating front and back
        x = -6.16 + 3.08 * i
        wbox(f'Fill{i}', (x, 0.1, 0.9 if i % 2 else -0.9), (1.3, 1.2, 1.3), paints[(i + 2) % 4], bevel=.06)
    wbox('Base', (0, -0.75, 0), (15.4, 0.5, 4.05), dark)
    island('TowerRock', -7.6, 7.6, -2.0, 2.0, -1.0, 4.0, (soil, rock), n_side=12)
    # behind the deck (off the play area, the camera looks over it): two block towers and a low wall
    for side in (-1, 1):
        x = side * 6.6
        wbox(f'Tower{side:+}a', (x, 3.2, -3.35), (1.2, 2.4, 1.2), plain, along='y')
        wbox(f'Tower{side:+}b', (x, 5.0, -3.35), (1.2, 1.2, 1.2), paints[1 if side < 0 else 3], bevel=.06)
        wbox(f'Tower{side:+}c', (x, 6.0, -3.35), (0.9, 0.8, 0.9), light, along='y')
    for i in range(5):
        wbox(f'Wall{i}', (-4.8 + 2.4 * i, 3.7, -3.2), (2.3, 0.9, 0.7), dark if i % 2 else plain)
    island('BackRock', -7.4, 7.4, -3.9, -2.6, 3.25, 2.4, (soil, rock), n_side=10)


BUILDERS = {'football': football, 'bridgit': bridgit, 'rampage': rampage}
GROUND = {'rampage': 4.41}   # graybox ground height; the model is moved down by it
CAMS = {'football': (((0, 13, 17), (0, 0, 0), 26), ((-17, 3.0, 10), (-4, 0.5, 0), 28), ((0, 34, 0.01), (0, 0, 0), 30)),
        'bridgit': (((0, 8.5, 12), (0, -0.6, 0), 28), ((-11, 1.2, 7), (-2, -0.8, 0), 28), ((0, 24, 0.01), (0, 0, 0), 30)),
        'rampage': (((0, 6.5, 14), (0, -1.5, 0), 26), ((-12, 1.0, 8), (-2, -1.5, 0), 28), ((0, 24, 0.01), (0, 0, 0), 30))}

# ---- build, join, export ------------------------------------------------------------------------
bpy.ops.wm.read_factory_settings(use_empty=True)
if ARENA not in BUILDERS: sys.exit(f'unknown arena {ARENA}; known: {", ".join(BUILDERS)}')
BUILDERS[ARENA]()
for o in bpy.context.scene.objects: o.select_set(o in PARTS)
bpy.context.view_layer.objects.active = PARTS[0]
bpy.ops.object.join()
arena = bpy.context.view_layer.objects.active
arena.name = arena.data.name = 'Arena_' + ARENA.capitalize()
bm = bmesh.new(); bm.from_mesh(arena.data)
bmesh.ops.triangulate(bm, faces=bm.faces); bm.to_mesh(arena.data); bm.free()
if GROUND.get(ARENA): arena.data.transform(Matrix.Translation(g2b(0, -GROUND[ARENA], 0)))
for p in arena.data.polygons: p.use_smooth = False   # flat shading (the block's own normals are dropped too)
tris = len(arena.data.polygons)
print(f'[arena] {ARENA}: {tris} tris, {len(arena.data.materials)} materials')
kit.export_glb(OUT)

if RENDERS:   # three views for checking: overview, low angle from a corner, top
    os.makedirs(RENDERS, exist_ok=True)
    sc = bpy.context.scene; sc.render.engine = 'BLENDER_EEVEE_NEXT' if 'BLENDER_EEVEE_NEXT' in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties['engine'].enum_items] else 'BLENDER_EEVEE'
    sc.render.resolution_x, sc.render.resolution_y = 1280, 720
    w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True
    w.node_tree.nodes['Background'].inputs['Color'].default_value = (.11, .14, .19, 1)
    w.node_tree.nodes['Background'].inputs['Strength'].default_value = 1.2
    sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN')); sc.collection.objects.link(sun)
    sun.data.energy = 3.5; sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(35))
    cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); sc.collection.objects.link(cam); sc.camera = cam
    for nm, (pos, look, lens) in zip(('overview', 'corner', 'top'), CAMS[ARENA]):
        cam.location = g2b(*pos); cam.data.lens = lens
        cam.rotation_euler = (g2b(*look) - g2b(*pos)).to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = os.path.join(RENDERS, f'{ARENA}_{nm}.png'); bpy.ops.render.render(write_still=True)
    print('[arena] renders in', RENDERS)
