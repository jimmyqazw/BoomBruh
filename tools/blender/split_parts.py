"""Blender (background) script: split a one-piece character GLB into the six ragdoll parts
Head, Torso, Hand_L, Hand_R, Foot_L, Foot_R, cap the cut holes, put each part's origin at its
joint, and export one GLB.

blender -b --factory-startup --python split_parts.py -- IN.glb OUT.glb PARTS.json RENDER_DIR

All numbers in PARTS.json are in Godot axes (metres, y up, front -Z, character's left = -X):
{
  "foot_y": 0.075,                      faces below this height are feet (split by sign of x)
  "head_y": 0.80,                       faces above this height are the head
  "hand": {"y0": 0.24, "y1": 0.68,      flipper / arm band
           "x_at_y0": 0.31, "x_at_y1": 0.27},   |x| above this line (linear in y) is a hand
  "pivots": {"Head": [0, 0.80, 0], "Torso": [0, 0, 0],
             "Hand": [0.27, 0.64, 0], "Foot": [0.13, 0.075, -0.03]}   Hand/Foot given for +X side
}
Faces are assigned by their centre: foot, then head, then hand, else torso.
Renders: parts_front.png / parts_side.png (one flat colour per part) and parts_textured.png.
"""
import json, math, os, sys
import bpy, bmesh
from mathutils import Vector

argv = sys.argv[sys.argv.index('--') + 1:]
src, dst, cfg_path, renders = argv[:4]
cfg = json.load(open(cfg_path, encoding='utf-8'))
os.makedirs(renders, exist_ok=True)
TRI_LIMIT = 3000

def g2b(v):  # Godot (x, y, z) -> Blender (x, -z, y)
    return Vector((v[0], -v[2], v[1]))

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH']
assert len(meshes) == 1, f'expected one mesh, got {len(meshes)}'
src_ob = meshes[0]
mw = src_ob.matrix_world.copy(); src_ob.parent = None; src_ob.matrix_world = mw
for o in list(bpy.context.scene.objects):
    if o is not src_ob: bpy.data.objects.remove(o)
bpy.ops.object.select_all(action='DESELECT'); src_ob.select_set(True)
bpy.context.view_layer.objects.active = src_ob
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

hand = cfg['hand']

# Cut the mesh along the part boundaries first, so seams are straight lines, not face staircases.
def bisect(bm, co, no, keep):
    geom = [f for f in bm.faces if keep(f)]
    if not geom: return
    geom = list({e for f in geom for e in f.edges}) + list({v for f in geom for v in f.verts}) + geom
    bmesh.ops.bisect_plane(bm, geom=geom, plane_co=co, plane_no=no, dist=1e-5)
bm = bmesh.new(); bm.from_mesh(src_ob.data)
zs = lambda f: [v.co.z for v in f.verts]
bisect(bm, Vector((0, 0, cfg['foot_y'])), Vector((0, 0, 1)), lambda f: min(zs(f)) < cfg['foot_y'] + .03)
bisect(bm, Vector((0, 0, cfg['head_y'])), Vector((0, 0, 1)), lambda f: abs(sum(zs(f)) / 3 - cfg['head_y']) < .05)
dy = hand['y1'] - hand['y0']; dx = hand['x_at_y1'] - hand['x_at_y0']
for s in (-1, 1):
    # Plane through (s*x0, y0) and (s*x1, y1), containing the front-back axis.
    co = Vector((s * hand['x_at_y0'], 0, hand['y0']))
    no = Vector((s * dy, 0, -s * s * dx)).normalized()
    bisect(bm, co, no, lambda f: hand['y0'] - .03 < sum(zs(f)) / 3 < hand['y1'] + .03
           and s * sum(v.co.x for v in f.verts) / 3 > min(hand['x_at_y0'], hand['x_at_y1']) - .06)
bmesh.ops.triangulate(bm, faces=bm.faces)
bm.to_mesh(src_ob.data); bm.free()
src_ob.data.validate()

# Base colour image, used to give each cap the median colour of its rim.
import numpy as np
img = None
for n in src_ob.data.materials[0].node_tree.nodes:
    if n.type == 'TEX_IMAGE' and any(l.to_socket.name == 'Base Color' for l in n.outputs['Color'].links):
        img = n.image
W, H_ = img.size
PIX = np.empty(W * H_ * 4, dtype=np.float32); img.pixels.foreach_get(PIX); PIX = PIX.reshape(H_, W, 4)
def lum(uvv):
    x = min(W - 1, max(0, int(uvv.x % 1 * W))); y = min(H_ - 1, max(0, int(uvv.y % 1 * H_)))
    r, g, b = PIX[y, x, :3]
    return 0.2126 * r + 0.7152 * g + 0.0722 * b

def part_of(c):  # c is a Blender-space face centre
    gx, gy = c.x, c.z
    if gy < cfg['foot_y']:
        return 'Foot_L' if gx < 0 else 'Foot_R'
    if gy > cfg['head_y']:
        return 'Head'
    if hand['y0'] <= gy <= hand['y1']:
        t = (gy - hand['y0']) / (hand['y1'] - hand['y0'])
        xc = hand['x_at_y0'] + (hand['x_at_y1'] - hand['x_at_y0']) * t
        if abs(gx) > xc:
            return 'Hand_L' if gx < 0 else 'Hand_R'
    return 'Torso'

NAMES = ['Head', 'Torso', 'Hand_L', 'Hand_R', 'Foot_L', 'Foot_R']
assign = {n: [] for n in NAMES}
for p in src_ob.data.polygons:
    assign[part_of(p.center)].append(p.index)
print('faces per part', {k: len(v) for k, v in assign.items()}, flush=True)
for n in NAMES:
    assert assign[n], f'part {n} got no faces: adjust PARTS.json'

piv = cfg['pivots']
def pivot(n):
    if n in ('Head', 'Torso'): return g2b(piv[n])
    base = piv[n.split('_')[0]]
    sx = -1 if n.endswith('_L') else 1
    return g2b([sx * abs(base[0]), base[1], base[2]])

parts = []
for n in NAMES:
    me = src_ob.data.copy(); me.name = n
    bm = bmesh.new(); bm.from_mesh(me)
    keep = set(assign[n])
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context='FACES')
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
    # Cap each cut hole. The cap takes one UV from its rim so it shows the colour at the cut.
    uv = bm.loops.layers.uv.active
    rim = [e for e in bm.edges if e.is_boundary]
    old = set(bm.faces)
    if rim:
        rim_uv = {}
        for f in old:
            for l in f.loops:
                rim_uv.setdefault(l.vert, l[uv].uv.copy())
        holes = bmesh.ops.holes_fill(bm, edges=rim, sides=0)['faces']
        for hole in holes:
            cands = sorted((rim_uv[v] for v in hole.verts if v in rim_uv), key=lum)
            c = cands[len(cands) // 2] if cands else None
            tris_ = bmesh.ops.triangulate(bm, faces=[hole])['faces']
            for f in tris_:
                if c is not None:
                    for l in f.loops: l[uv].uv = c
                f.smooth = False
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)  # caps must face outward
    bm.to_mesh(me); bm.free()
    me.validate()
    ob = bpy.data.objects.new(n, me)
    bpy.context.scene.collection.objects.link(ob)
    p = pivot(n)
    me.transform(__import__('mathutils').Matrix.Translation(-p))
    ob.location = p
    parts.append(ob)
bpy.data.objects.remove(src_ob)

tris = {o.name: sum(len(p.vertices) - 2 for p in o.data.polygons) for o in parts}
total = sum(tris.values())
print('tris per part', tris, 'total', total, flush=True)
assert total <= TRI_LIMIT, f'{total} tris is over {TRI_LIMIT}'

bpy.ops.object.select_all(action='DESELECT')
for o in parts: o.select_set(True)
bpy.context.view_layer.objects.active = parts[0]
bpy.ops.export_scene.gltf(filepath=dst, export_format='GLB', use_selection=True,
                          export_yup=True, export_apply=True,
                          export_image_format='JPEG', export_image_quality=90)
print('exported', dst, f'{os.path.getsize(dst)/1024/1024:.2f} MB', flush=True)
for o in parts:
    print(f'  {o.name:7s} origin (godot) x={o.location.x:+.3f} y={o.location.z:.3f} z={-o.location.y:+.3f}', flush=True)

# Preview renders.
sc = bpy.context.scene
sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.samples = 16
sc.render.resolution_x, sc.render.resolution_y = 420, 520
world = bpy.data.worlds.new('w'); sc.world = world; world.use_nodes = True
world.node_tree.nodes['Background'].inputs['Color'].default_value = (0.55, 0.6, 0.68, 1)
sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
sun.data.energy = 3.0; sun.rotation_euler = (math.radians(50), 0, math.radians(150))
sc.collection.objects.link(sun)
cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); cam.data.lens = 50
sc.collection.objects.link(cam); sc.camera = cam
H = max(v.co.z + o.location.z for o in parts for v in o.data.vertices)
c = Vector((0, 0, H * 0.5)); dist = H * 3.1
def shot(name, ang, explode=0.0):
    for o in parts:  # push parts apart from the torso to show the seams
        o['base'] = o.get('base', list(o.location))
        b = Vector(o['base'])
        d = Vector((b.x, b.y, b.z - c.z)); d = d.normalized() if d.length > 1e-6 else Vector()
        o.location = b + d * explode
    # The face looks at Blender +Y, so the front camera sits on +Y.
    cam.location = c + Vector((math.sin(ang) * dist, math.cos(ang) * dist, H * 0.25))
    cam.rotation_euler = (c - cam.location).to_track_quat('-Z', 'Y').to_euler()
    sc.render.filepath = os.path.join(renders, name)
    bpy.ops.render.render(write_still=True)
shot('parts_textured.png', 0.0)
shot('parts_exploded.png', 0.5, explode=0.12)
COL = {'Head': (0.95, 0.3, 0.3), 'Torso': (0.6, 0.6, 0.65), 'Hand_L': (0.25, 0.55, 1.0),
       'Hand_R': (0.2, 0.85, 0.45), 'Foot_L': (1.0, 0.75, 0.15), 'Foot_R': (0.75, 0.35, 0.95)}
for o in parts:
    m = bpy.data.materials.new(o.name + '_dbg'); m.use_nodes = True
    m.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (*COL[o.name], 1)
    o.data.materials.clear(); o.data.materials.append(m)
shot('parts_front.png', 0.0)
shot('parts_side.png', math.pi / 2)
print('done', flush=True)
