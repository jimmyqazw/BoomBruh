"""Model kit for BoomBruh (docs/BLENDER_PIPELINE.md): export helpers for Blender scripts, and a
checker for the .glb files in assets/models/ that runs without Blender.

Check every model (plain Python 3, no Blender needed; exit code 1 if any model fails):
    python -I tools/blender/kit_utils.py check assets/models
    python -I tools/blender/kit_utils.py check assets/models/characters/teddy_bear/teddy_bear.glb

Use from a Blender script (blender -b --python your_script.py):
    import sys; sys.path.insert(0, 'tools/blender'); import kit_utils as kit
    kit.export_glb('assets/models/bombs/bomb_basic.glb')   # cleans, applies, sets the origin, exports, checks

What is checked (the category is the folder under assets/models/; a model may sit in a folder of its own name inside it):
  - name: lower-case snake_case file name, in a known category folder.
  - no cameras or lights in the file; every node has scale (1, 1, 1).
  - triangle budget: characters <= 3,000, arenas <= 15,000, items <= 1,500, weapons <= 1,000.
  - origin: arenas keep their graybox .tscn coordinates (ground at y 0, to line up with the
    collision shapes); characters and item boxes stand on the floor centred on (0, 0, 0); bombs and balls
    are centred on (0, 0, 0): the centre of the round body when a fuse sticks up. Tolerance 2 cm (5 %
    of the size for arenas).
  - bombs (bomb_*, not the land mine): body diameter 0.60 m (+-3 %).
  - characters (BLENDER_PIPELINE.md section 2):
      height 1.18 m at the skull, ears and horns up to 30 % above;
      exactly the 13 rigid parts by name, no skin or armature, one shared material;
      every part closed, its origin at its rigid body (PARTS below, +-3 cm), left on -X;
      front: the feet sit toward -Z (Blender -Y).
"""
import json, math, os, re, struct, sys

# Rigid parts and where their bodies stand (Godot axes, soles at y 0); same numbers as ragdoll_parts.py.
PARTS = {'Head': (0, 0.95, 0), 'Torso': (0, 0.497, 0), 'Pelvis': (0, 0.374, 0.004)}
for _side, _sign in (('_L', -1), ('_R', 1)):
    PARTS.update({'UpperArm' + _side: (0.161 * _sign, 0.504, 0.03), 'LowerArm' + _side: (0.153 * _sign, 0.385, -0.013),
                  'UpperLeg' + _side: (0.095 * _sign, 0.28, 0.0), 'LowerLeg' + _side: (0.088 * _sign, 0.125, 0.0),
                  'Foot' + _side: (0.085 * _sign, 0.075, -0.08)})
CATEGORIES = {
    # folder: (origin rule, triangle limit or None)
    'characters': ('floor', 3000),
    'arenas': ('scene', 15000),   # kept in the arena .tscn's coordinates: ground at y 0
    'items': ('floor', 1500),
    'weapons': ('centre', 1000),
    'bombs': ('centre', None),
}
# Finer versions for faster phones stand beside the model as <name>_medium.glb and <name>_high.glb.
# The limits above are those of the plain file, the low version every phone can run.
TIER_LIMITS = {'medium': 2, 'high': 4}
def tier_of(name):
    """('teddy_bear', 4) for 'teddy_bear_high': the model's own name and how many times the limit it may use."""
    base, _, tier = name.rpartition('_')
    return (base, TIER_LIMITS[tier]) if base and tier in TIER_LIMITS else (name, 1)
CENTRED_NAMES = re.compile(r'(^|_)(bomb|ball|puck)(_|$)')   # thrown things: origin at the centre
POLE_NAMES = re.compile(r'(^|_)(flag|snowman|cannon)(_|$)')   # origin at the foot of the pole or body, not the middle of pole + cloth or raised arms
CHAR_HEIGHT = 1.18
BOMB_DIAMETER = 0.60   # ARCHITECTURE_CORE.md; checked on bomb_* files except the flat land mine


def pole_point(pts):
    """Foot of a flag pole: the middle of the vertices in the lowest 10 % (the pole and its base), y at the bottom."""
    lo_y = min(p[1] for p in pts); hi_y = max(p[1] for p in pts)
    low = [p for p in pts if p[1] < lo_y + 0.1 * (hi_y - lo_y)]
    return ((min(p[0] for p in low) + max(p[0] for p in low)) / 2, lo_y, (min(p[2] for p in low) + max(p[2] for p in low)) / 2)

def origin_point(rule, lo, hi):
    """The point of the bounds (Godot axes, y up) that should sit at (0, 0, 0).
    'centre' with something sticking up (a fuse: taller than 5 % over its width) is the centre of the
    round body at the bottom, whose diameter is the width, not the middle of the bounds."""
    cx, cz = (lo[0] + hi[0]) / 2, (lo[2] + hi[2]) / 2
    if rule == 'floor': return (cx, lo[1], cz)
    width = min(hi[0] - lo[0], hi[2] - lo[2])
    if hi[1] - lo[1] > width * 1.05: return (cx, lo[1] + width / 2, cz)
    return (cx, (lo[1] + hi[1]) / 2, cz)


# ---------------------------------------------------------------------------------------------
# glTF reading (no Blender)

def read_glb(path):
    data = open(path, 'rb').read()
    magic, version, length = struct.unpack_from('<4sII', data, 0)
    if magic != b'glTF' or version != 2:
        raise ValueError('not a glTF 2.0 binary')
    off, js, binc = 12, None, b''
    while off < length:
        clen, ctype = struct.unpack_from('<I4s', data, off)
        chunk = data[off + 8:off + 8 + clen]
        if ctype == b'JSON': js = json.loads(chunk)
        elif ctype == b'BIN\x00': binc = chunk
        off += 8 + clen
    return js, binc

COMP = {5120: ('b', 1), 5121: ('B', 1), 5122: ('h', 2), 5123: ('H', 2), 5125: ('I', 4), 5126: ('f', 4)}
NCOMP = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}

def accessor(js, binc, i):
    a = js['accessors'][i]; bv = js['bufferViews'][a['bufferView']]
    fmt, size = COMP[a['componentType']]; n = NCOMP[a['type']]
    stride = bv.get('byteStride') or size * n
    base = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    out = []
    for k in range(a['count']):
        v = struct.unpack_from('<' + fmt * n, binc, base + k * stride)
        if a.get('normalized') and fmt != 'f':
            m = float((1 << (8 * size - (0 if fmt.isupper() else 1))) - 1)
            v = tuple(x / m for x in v)
        out.append(v)
    return out

def mat_mul(a, b):
    return [[sum(a[i][k] * b[k][j] for k in range(4)) for j in range(4)] for i in range(4)]

def node_matrix(n):
    if 'matrix' in n:
        m = n['matrix']; return [[m[c * 4 + r] for c in range(4)] for r in range(4)]
    tx, ty, tz = n.get('translation', (0, 0, 0)); x, y, z, w = n.get('rotation', (0, 0, 0, 1))
    sx, sy, sz = n.get('scale', (1, 1, 1))
    r = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
         [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
         [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]
    return [[r[0][0] * sx, r[0][1] * sy, r[0][2] * sz, tx], [r[1][0] * sx, r[1][1] * sy, r[1][2] * sz, ty],
            [r[2][0] * sx, r[2][1] * sy, r[2][2] * sz, tz], [0, 0, 0, 1]]

def apply(m, p):
    return tuple(m[i][0] * p[0] + m[i][1] * p[1] + m[i][2] * p[2] + m[i][3] for i in range(3))

def world_matrices(js):
    nodes = js.get('nodes', []); parent = {}
    for i, n in enumerate(nodes):
        for c in n.get('children', []): parent[c] = i
    cache = {}
    def w(i):
        if i not in cache:
            m = node_matrix(nodes[i]); cache[i] = mat_mul(w(parent[i]), m) if i in parent else m
        return cache[i]
    return [w(i) for i in range(len(nodes))], parent


# ---------------------------------------------------------------------------------------------
# checks

class Report:
    def __init__(self, path): self.path, self.errors, self.notes = path, [], []
    def error(self, m): self.errors.append(m)
    def note(self, m): self.notes.append(m)

def check_glb(path, category=None):
    r = Report(path)
    name = os.path.splitext(os.path.basename(path))[0]
    if category is None:
        # The category folder, or the one above it when the model has a folder of its own
        # (assets/models/characters/teddy_bear/teddy_bear.glb).
        folder = os.path.dirname(os.path.abspath(path))
        above = os.path.basename(os.path.dirname(folder))
        category = above if os.path.basename(folder) == tier_of(name)[0] and above in CATEGORIES else os.path.basename(folder)
    if not re.fullmatch(r'[a-z0-9]+(_[a-z0-9]+)*', name): r.error(f'file name "{name}" is not snake_case')
    if category not in CATEGORIES:
        r.error(f'folder "{category}" is not a model category ({", ".join(CATEGORIES)})'); return r
    origin_rule, tri_limit = CATEGORIES[category]
    if tri_limit: tri_limit *= tier_of(name)[1]
    if origin_rule == 'floor' and CENTRED_NAMES.search(name): origin_rule = 'centre'
    if origin_rule == 'floor' and POLE_NAMES.search(name): origin_rule = 'pole'
    try:
        js, binc = read_glb(path)
    except Exception as e:
        r.error(f'cannot read: {e}'); return r

    nodes = js.get('nodes', [])
    if js.get('cameras') or any('camera' in n for n in nodes): r.error('contains a camera')
    if 'KHR_lights_punctual' in js.get('extensionsUsed', []) or any('KHR_lights_punctual' in n.get('extensions', {}) for n in nodes):
        r.error('contains a light')
    for n in nodes:
        s = n.get('scale', (1, 1, 1))
        if any(abs(v - 1) > 1e-4 for v in s): r.error(f'node "{n.get("name")}" has scale {tuple(round(v, 4) for v in s)}, apply it')
    wm, parent = world_matrices(js)

    # geometry in model space (a skinned mesh is placed by its skeleton, so its node transform is ignored)
    tris, pts, mesh_pts = 0, [], {}
    for i, n in enumerate(nodes):
        if 'mesh' not in n: continue
        m = wm[i] if 'skin' not in n else [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]]
        verts = []
        for p in js['meshes'][n['mesh']]['primitives']:
            pos = accessor(js, binc, p['attributes']['POSITION'])
            if 'indices' in p: tris += js['accessors'][p['indices']]['count'] // 3
            else: tris += len(pos) // 3
            verts += [apply(m, v) for v in pos]
        mesh_pts[i] = verts; pts += verts
    if not pts: r.error('no mesh'); return r
    lo = [min(p[k] for p in pts) for k in range(3)]; hi = [max(p[k] for p in pts) for k in range(3)]
    size = [hi[k] - lo[k] for k in range(3)]
    r.note(f'{tris} tris, size x {size[0]:.2f} y {size[1]:.2f} z {size[2]:.2f} m')
    if tri_limit and tris > tri_limit: r.error(f'{tris} tris, over the {category} limit {tri_limit}')

    tol = 0.02 if category != 'arenas' else 0.05 * max(size)
    ox, oy, oz = pole_point(pts) if origin_rule == 'pole' else origin_point(origin_rule, lo, hi)
    if origin_rule == 'scene':
        # an arena keeps its graybox scene's coordinates so it lines up with the collision shapes;
        # its ground (where the characters stand) is at y 0, with rock or soil below it
        if not any(abs(p[1]) < 0.01 for p in pts): r.error('no ground at y 0: an arena keeps its .tscn coordinates')
        r.note('arena: kept in its scene coordinates, ground at y 0')
    elif origin_rule in ('floor', 'pole'):
        if origin_rule == 'pole': r.note('flag: origin at the foot of the pole')
        if abs(oy) > tol: r.error(f'bottom is at y {oy:+.3f}, should stand on y 0')
        # A character's tail or snout shifts the middle of its bounds; check_character holds each part to its body.
        if category != 'characters' and (abs(ox) > tol or abs(oz) > tol): r.error(f'not centred on the origin (centre x {ox:+.3f} z {oz:+.3f})')
    else:
        if max(abs(ox), abs(oy), abs(oz)) > tol: r.error(f'not centred on the origin (centre {ox:+.3f} {oy:+.3f} {oz:+.3f})')
    if name.startswith('bomb_') and 'mine' not in name:
        d = min(size[0], size[2])
        r.note(f'body diameter {d:.3f} m')
        if abs(d - BOMB_DIAMETER) > BOMB_DIAMETER * 0.03: r.error(f'body diameter {d:.3f} m, should be {BOMB_DIAMETER}')

    if category == 'characters': check_character(r, js, binc, wm, parent, mesh_pts, size)
    return r

def check_character(r, js, binc, wm, parent, mesh_pts, size):
    nodes = js['nodes']
    # The skull reaches CHAR_HEIGHT, the top of the head body; ears and horns may stand above it.
    if not CHAR_HEIGHT * 0.99 <= size[1] <= CHAR_HEIGHT * 1.3: r.error(f'height {size[1]:.3f} m, should be {CHAR_HEIGHT} plus ears')
    if js.get('skins') or any('skin' in n for n in nodes): r.error('characters are rigid parts: no skin or armature')
    by_name = {n.get('name'): i for i, n in enumerate(nodes) if 'mesh' in n}
    missing = [p for p in PARTS if p not in by_name]
    extra = [n for n in by_name if n not in PARTS]
    if missing: r.error('missing parts: ' + ', '.join(missing))
    if extra: r.error('unknown parts: ' + ', '.join(map(str, extra)))
    used = {p.get('material') for i in by_name.values() for p in js['meshes'][nodes[i]['mesh']]['primitives']}
    if len(used) != 1: r.error(f'{len(used)} materials, all parts should share one')
    if missing: return
    for name, i in by_name.items():
        if name not in PARTS: continue
        at = apply(wm[i], (0, 0, 0))
        want = PARTS[name]
        off = math.dist(at, want)
        if off > 0.03: r.error(f'{name}: origin {off:.3f} m away from its rigid body {want}')
        holes = open_edges(js, binc, nodes[i]['mesh'])
        if holes: r.error(f'{name} is not closed: {holes} open edges')
    r.note(f'{len(by_name)} rigid parts')
    ahead = sum(sum(v[2] for v in mesh_pts[by_name['Foot_' + s]]) / len(mesh_pts[by_name['Foot_' + s]]) for s in 'LR') / 2
    if ahead > 0: r.error('the feet sit behind the body: the front should face -Z (Blender -Y)')


def open_edges(js, binc, mesh):
    """Edges used by an odd number of triangles, after joining vertices at the same place."""
    count = {}
    for prim in js['meshes'][mesh]['primitives']:
        pts = [tuple(round(c, 4) for c in p) for p in accessor(js, binc, prim['attributes']['POSITION'])]
        idx = [v[0] if isinstance(v, (tuple, list)) else v for v in accessor(js, binc, prim['indices'])]
        for t in range(0, len(idx), 3):
            tri = [pts[k] for k in idx[t:t + 3]]
            for a, b in ((0, 1), (1, 2), (2, 0)):
                if tri[a] != tri[b]:
                    key = (min(tri[a], tri[b]), max(tri[a], tri[b]))
                    count[key] = count.get(key, 0) + 1
    return sum(n % 2 for n in count.values())


def check_paths(paths):
    files = []
    for p in paths:
        if os.path.isdir(p):
            for root, _, fs in os.walk(p):
                files += [os.path.join(root, f) for f in sorted(fs) if f.lower().endswith('.glb')]
        else: files.append(p)
    bad = 0
    for f in files:
        r = check_glb(f)
        print(('FAIL ' if r.errors else 'PASS ') + f.replace('\\', '/'))
        for n in r.notes: print('     ' + n)
        for e in r.errors: print('  ERROR ' + e)
        bad += bool(r.errors)
    print(f'{len(files) - bad} PASS / {bad} FAIL')
    return 1 if bad or not files else 0


# ---------------------------------------------------------------------------------------------
# Blender helpers (only inside Blender)

def clean_scene():
    """Remove cameras and lights (BLENDER_PIPELINE.md section 3, step 1), and the meshes that only
    draw bones (the glTF importer adds an 'Icosphere' for that), which would export as a model part."""
    import bpy
    shapes = set()
    for o in bpy.context.scene.objects:
        if o.type == 'ARMATURE' and o.pose:
            for pb in o.pose.bones:
                if pb.custom_shape: shapes.add(pb.custom_shape); pb.custom_shape = None
    for o in list(bpy.context.scene.objects):
        if o.type in ('CAMERA', 'LIGHT') or o in shapes: bpy.data.objects.remove(o, do_unlink=True)

def apply_transforms(objects=None):
    """Apply rotation and scale to every mesh and armature, so all scales are (1, 1, 1) (step 2)."""
    import bpy
    objs = objects or [o for o in bpy.context.scene.objects if o.type in ('MESH', 'ARMATURE')]
    if bpy.context.object and bpy.context.object.mode != 'OBJECT': bpy.ops.object.mode_set(mode='OBJECT')
    for o in bpy.context.scene.objects: o.select_set(o in objs)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)

def set_origin(rule='floor', objects=None):
    """Move the whole model so (0, 0, 0) is its floor centre ('floor') or its middle ('centre')."""
    import bpy
    from mathutils import Vector
    bpy.context.view_layer.update()
    objs = objects or [o for o in bpy.context.scene.objects if o.type == 'MESH']
    # measure the mesh as it is shown (after its armature deforms it), not its raw rest coordinates
    dg = bpy.context.evaluated_depsgraph_get(); pts = []
    for o in objs:
        ev = o.evaluated_get(dg); me = ev.to_mesh()
        pts += [ev.matrix_world @ v.co for v in me.vertices]; ev.to_mesh_clear()
    lo = Vector([min(p[k] for p in pts) for k in range(3)]); hi = Vector([max(p[k] for p in pts) for k in range(3)])
    # Blender (x, y, z) is Godot (x, z, -y)
    g = pole_point([(p.x, p.z, -p.y) for p in pts]) if rule == 'pole' else origin_point(rule, (lo.x, lo.z, -hi.y), (hi.x, hi.z, -lo.y))
    shift = -Vector((g[0], -g[2], g[1]))
    for o in bpy.context.scene.objects:
        if o.parent is None and o.type in ('MESH', 'ARMATURE', 'EMPTY'): o.location += shift
    # Bake the move into the geometry: a skinned mesh is placed by its bones' bind pose, so every
    # object must end at the identity or the mesh and the skeleton disagree after export.
    bpy.context.view_layer.update()
    for o in bpy.context.scene.objects: o.select_set(o.type in ('MESH', 'ARMATURE'))
    bpy.context.view_layer.objects.active = next(o for o in bpy.context.scene.objects if o.type in ('MESH', 'ARMATURE'))
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

def export_glb(path, origin=None, check=True):
    """Clean, apply transforms, set the origin by the category rule, export (+Y up) and check."""
    import bpy
    category = os.path.basename(os.path.dirname(os.path.abspath(path)))
    rule = origin
    if rule is None:
        rule = CATEGORIES.get(category, ('floor', None))[0]
        if rule == 'floor' and CENTRED_NAMES.search(os.path.splitext(os.path.basename(path))[0]): rule = 'centre'
        if rule == 'floor' and POLE_NAMES.search(os.path.splitext(os.path.basename(path))[0]): rule = 'pole'
    clean_scene(); apply_transforms()
    if rule != 'scene': set_origin(rule)
    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    skinned = any(o.type == 'ARMATURE' for o in bpy.context.scene.objects)
    bpy.ops.export_scene.gltf(filepath=path, export_format='GLB', export_yup=True, export_apply=True,
                              export_skins=skinned, export_animations=False, export_cameras=False,
                              export_lights=False, export_image_format='JPEG')
    if check:
        r = check_glb(path)
        for e in r.errors: print('[kit] ERROR', e)
        if r.errors: raise RuntimeError(f'{path} failed the model check')
        print('[kit] PASS', path, '|', '; '.join(r.notes))
    return path


if __name__ == '__main__':
    args = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else sys.argv[1:]
    if len(args) >= 2 and args[0] == 'check':
        sys.exit(check_paths(args[1:]))
    print(__doc__); sys.exit(2)
