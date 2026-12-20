"""Model kit for BoomBruh (docs/BLENDER_PIPELINE.md): export helpers for Blender scripts, and a
checker for the .glb files in assets/models/ that runs without Blender.

Check every model (plain Python 3, no Blender needed; exit code 1 if any model fails):
    python -I tools/blender/kit_utils.py check assets/models
    python -I tools/blender/kit_utils.py check assets/models/characters/bear.glb

Use from a Blender script (blender -b --python your_script.py):
    import sys; sys.path.insert(0, 'tools/blender'); import kit_utils as kit
    kit.export_glb('assets/models/bombs/bomb_basic.glb')   # cleans, applies, sets the origin, exports, checks

What is checked (the category is the folder under assets/models/):
  - name: lower-case snake_case file name, in a known category folder.
  - no cameras or lights in the file; every node has scale (1, 1, 1).
  - triangle budget: characters <= 3,000, arenas <= 15,000.
  - origin: arenas keep their graybox .tscn coordinates (ground at y 0, to line up with the
    collision shapes); characters and item boxes stand on the floor centred on (0, 0, 0); bombs and balls
    are centred on (0, 0, 0): the centre of the round body when a fuse sticks up. Tolerance 2 cm (5 %
    of the size for arenas).
  - bombs (bomb_*, not the land mine): body diameter 0.60 m (+-3 %).
  - characters (BLENDER_PIPELINE.md section 2):
      height 1.18 m (+-2 %);
      option A: one skinned mesh, the six main bones by exact name, Torso the root, secondary bones
        named <main bone>_<name> under their main bone, <= 16 bones, at most 4 weights a vertex;
      option B: six mesh nodes with the six names;
      option C: one skinned mesh with exactly the eight bones of MAIN8 (arms with elbows), Body the root;
      left / right: Hand_L and Foot_L on -X, Hand_R and Foot_R on +X;
      front: the toes point to -Z (Blender -Y), judged from the lowest part of each foot.
"""
import json, math, os, re, struct, sys

MAIN = ['Head', 'Torso', 'Hand_L', 'Hand_R', 'Foot_L', 'Foot_R']
# option C: bone -> parent
MAIN8 = {'Body': None, 'Head': 'Body', 'UpperArm_L': 'Body', 'LowerArm_L': 'UpperArm_L', 'UpperArm_R': 'Body',
         'LowerArm_R': 'UpperArm_R', 'Leg_L': 'Body', 'Leg_R': 'Body'}
CATEGORIES = {
    # folder: (origin rule, triangle limit or None)
    'characters': ('floor', 3000),
    'arenas': ('scene', 15000),   # kept in the arena .tscn's coordinates: ground at y 0
    'items': ('floor', None),
    'weapons': ('centre', None),
    'bombs': ('centre', None),
}
CENTRED_NAMES = re.compile(r'(^|_)(bomb|ball|puck)(_|$)')   # thrown things: origin at the centre
POLE_NAMES = re.compile(r'(^|_)flag(_|$)')   # flags: origin at the foot of the pole, not the middle of pole + cloth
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
    category = category or os.path.basename(os.path.dirname(os.path.abspath(path)))
    if not re.fullmatch(r'[a-z0-9]+(_[a-z0-9]+)*', name): r.error(f'file name "{name}" is not snake_case')
    if category not in CATEGORIES:
        r.error(f'folder "{category}" is not a model category ({", ".join(CATEGORIES)})'); return r
    origin_rule, tri_limit = CATEGORIES[category]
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
        if abs(ox) > tol or abs(oz) > tol: r.error(f'not centred on the origin (centre x {ox:+.3f} z {oz:+.3f})')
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
    if abs(size[1] - CHAR_HEIGHT) > CHAR_HEIGHT * 0.02: r.error(f'height {size[1]:.3f} m, should be {CHAR_HEIGHT}')
    by_name = {n.get('name'): i for i, n in enumerate(nodes)}
    skinned = [i for i, n in enumerate(nodes) if 'skin' in n]
    feet = {}   # side -> foot vertices
    pos_of = lambda i: apply(wm[i], (0, 0, 0))
    if skinned:
        if len(skinned) > 1: r.error(f'{len(skinned)} skinned meshes, option A wants one')
        skin = js['skins'][nodes[skinned[0]]['skin']]
        joints = skin['joints']; names = [nodes[j].get('name') for j in joints]
        jset = set(joints)
        eight = 'Body' in names and 'Torso' not in names
        hand, foot = ('LowerArm_', 'Leg_') if eight else ('Hand_', 'Foot_')
        r.note(f'option {"C" if eight else "A"}: {len(names)} bones')
        missing = [b for b in (MAIN8 if eight else MAIN) if b not in names]
        if missing: r.error('missing main bones: ' + ', '.join(missing)); return
        if eight:
            extra = [n for n in names if n not in MAIN8]
            if extra: r.error('option C allows only its eight bones, extra: ' + ', '.join(map(str, extra)))
            for b, up in MAIN8.items():
                k = parent.get(by_name[b]); k = k if k in jset else None
                if (nodes[k].get('name') if k is not None else None) != up: r.error(f'the parent of {b} should be {up}')
        else:
            if len(names) > 16: r.error(f'{len(names)} bones, the limit is 16')
            if parent.get(by_name['Torso']) in jset: r.error('Torso is not the root bone')
        for j, nm in zip(joints, names):
            if eight or nm in MAIN: continue
            main = nm.split('_')[0] if nm.split('_')[0] in ('Head', 'Torso') else '_'.join(nm.split('_')[:2])
            if main not in MAIN: r.error(f'bone "{nm}" is not named <main bone>_<name>'); continue
            k = parent.get(j)
            while k is not None and nodes[k].get('name') != main: k = parent.get(k)
            if k is None: r.error(f'bone "{nm}" is not under {main}')
        # weights
        prim = js['meshes'][nodes[skinned[0]]['mesh']]['primitives']
        over = sum(1 for p in prim if 'JOINTS_1' in p['attributes'])
        if over: r.error('vertices use more than 4 bones (JOINTS_1 present)')
        verts = mesh_pts[skinned[0]]
        jw = []
        for p in prim:
            jw += list(zip(accessor(js, binc, p['attributes']['JOINTS_0']), accessor(js, binc, p['attributes']['WEIGHTS_0'])))
        for side in ('L', 'R'):
            k = names.index(foot + side)
            feet[side] = [v for v, (jj, ww) in zip(verts, jw) if max(range(4), key=lambda q: ww[q]) is not None
                          and jj[max(range(4), key=lambda q: ww[q])] == k]
        side_pos = {nm: pos_of(by_name[nm]) for nm in (hand + 'L', hand + 'R', foot + 'L', foot + 'R')}
        # a bone's head is its node origin; for hands use the bone that ends the arm when there is one
        for nm in ('Hand_L', 'Hand_R'):
            tip = by_name.get(nm + '_Tip')
            if tip is not None: side_pos[nm] = pos_of(tip)
    else:
        missing = [b for b in MAIN if b not in by_name or 'mesh' not in nodes[by_name[b]]]
        if missing: r.error('option B: missing part meshes: ' + ', '.join(missing)); return
        r.note('option B: six parts')
        for side in ('L', 'R'): feet[side] = mesh_pts[by_name['Foot_' + side]]
        side_pos = {nm: tuple(sum(v[k] for v in mesh_pts[by_name[nm]]) / len(mesh_pts[by_name[nm]]) for k in range(3))
                    for nm in ('Hand_L', 'Hand_R', 'Foot_L', 'Foot_R')}
    for nm, p in side_pos.items():
        want = -1 if nm.endswith('_L') else 1
        if p[0] * want <= 0: r.error(f'{nm} is on the {"+" if p[0] > 0 else "-"}X side, the character\'s left is -X')
    # front: the lowest 25 % of each foot (the toes) reaches further forward than the foot's middle
    votes = []
    for side, vs in feet.items():
        if len(vs) < 8: continue
        ys = sorted(v[1] for v in vs); cut = ys[len(ys) // 4]
        low = [v for v in vs if v[1] <= cut]
        front = min(v[2] for v in low); back = max(v[2] for v in low)
        mid = sum(v[2] for v in vs) / len(vs)
        if 'Leg_' + side in side_pos: mid = side_pos['Leg_' + side][2]     # option C: the leg bone, because dense claws pull the average forward
        votes.append((mid - front) - (back - mid))     # > 0: the sole reaches further to -Z
    if votes:
        s = sum(votes) / len(votes)
        if s < -0.005: r.error('the toes point to +Z: the front should face -Z (Blender -Y); turn it 180 degrees')
        elif s < 0.005: r.note('front: the feet are too symmetric to tell which way they point; check a render')
        else: r.note('front: toes point to -Z')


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
