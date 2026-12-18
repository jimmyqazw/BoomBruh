"""Blender (background) script for a GLB that already comes in separate parts (e.g. Tripo part
output with a Mixamo skeleton): drop the skeleton, scale and turn, decimate each part, bake every
texture into one atlas with one material, regroup into Head / Torso / Hand_L / Hand_R / Foot_L /
Foot_R with origins at the joints, and export one GLB.

blender -b --factory-startup --python prep_parts.py -- IN.glb OUT.glb CONFIG.json RENDER_DIR

CONFIG.json:
{
  "groups": {"Head": ["tripo_part_1", ...], "Torso": [...], "Hand": [...], "Foot": [...]},
      object names as imported; Hand and Foot get _L / _R from their side after turning
      (character's left = Godot -X, front -Z)
  "pivot_bones": {"Head": "mixamorig:Neck", "Hand_L": "mixamorig:LeftArm", ...},
      joint for each part, read from the skeleton; or, for a model without one,
  "pivots": {"Head": [0, 0.85, 0], "Hand": [0.22, 0.786, 0], "Foot": [0.14, 0.081, -0.035]},
      joints in final Godot coordinates (after scaling and turning); Hand / Foot are given for
      the +X side and mirrored. Parts with no joint use (0, 0, 0)
  "height": 1.18, "turn": 2, "tris": 2900, "tex": 1024, "roughness": 0.7
}
"""
import json, math, os, sys
import bpy, bmesh
from mathutils import Matrix, Vector

argv = sys.argv[sys.argv.index('--') + 1:]
src, dst, cfg_path, renders = argv[:4]
cfg = json.load(open(cfg_path, encoding='utf-8'))
H_T, TURN = cfg.get('height', 1.18), cfg.get('turn', 0)
TRIS, TEX = cfg.get('tris', 2900), cfg.get('tex', 1024)
NAME = os.path.splitext(os.path.basename(dst))[0]
os.makedirs(renders, exist_ok=True)
def log(*m): print('[prep]', *m, flush=True)
def tri_count(o): return sum(len(p.vertices) - 2 for p in o.data.polygons)
def select_only(*obs):
    bpy.ops.object.select_all(action='DESELECT')
    for o in obs: o.select_set(True)
    bpy.context.view_layer.objects.active = obs[-1]

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
sc = bpy.context.scene

# 1. Joints from the skeleton (world space, before anything moves), then drop the skeleton.
arm = next((o for o in sc.objects if o.type == 'ARMATURE'), None)
joints = {}
if arm:
    for part, bone in cfg.get('pivot_bones', {}).items():
        joints[part] = arm.matrix_world @ arm.data.bones[bone].head_local
wanted = {n for names in cfg['groups'].values() for n in names}
objs = {}
for o in list(sc.objects):
    if o.type == 'MESH' and o.name in wanted:
        mw = o.matrix_world.copy()
        for m in [m for m in o.modifiers if m.type == 'ARMATURE']: o.modifiers.remove(m)
        o.parent = None; o.matrix_world = mw
        o.vertex_groups.clear()
        objs[o.name] = o
for o in list(sc.objects):
    if o.name not in objs: bpy.data.objects.remove(o)
missing = wanted - objs.keys()
assert not missing, f'objects not found: {missing}'
select_only(*objs.values())
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
total = sum(tri_count(o) for o in objs.values())
log('imported', len(objs), 'parts,', total, 'tris')

# 2. Scale to height, origin at bottom centre, turn. Same transform for the joints.
pts = [v.co for o in objs.values() for v in o.data.vertices]
mn = Vector([min(p[k] for p in pts) for k in range(3)]); mx = Vector([max(p[k] for p in pts) for k in range(3)])
k = H_T / (mx.z - mn.z)
M = Matrix.Rotation(TURN * math.pi / 2, 4, 'Z') @ Matrix.Scale(k, 4) @ \
    Matrix.Translation(Vector((-(mn.x + mx.x) / 2, -(mn.y + mx.y) / 2, -mn.z)))
for o in objs.values(): o.data.transform(M)
joints = {p: M @ v for p, v in joints.items()}
for part, g in cfg.get('pivots', {}).items():  # Godot (x, y, z) -> Blender (x, -z, y)
    if part in ('Hand', 'Foot'):
        joints[part + '_R'] = Vector((abs(g[0]), -g[2], g[1]))
        joints[part + '_L'] = Vector((-abs(g[0]), -g[2], g[1]))
    else:
        joints[part] = Vector((g[0], -g[2], g[1]))
log(f'scaled x{k:.3f}, turned {TURN * 90} deg')

# 3. Decimate every part by the same ratio; tag faces with their final part name.
ratio = min(1.0, TRIS / total)
final_of = {}
for g, names in cfg['groups'].items():
    for n in names:
        o = objs[n]
        if g in ('Hand', 'Foot'):
            cx = sum(v.co.x for v in o.data.vertices) / len(o.data.vertices)
            final_of[n] = f'{g}_L' if cx < 0 else f'{g}_R'   # Blender x == Godot x
        else:
            final_of[n] = g
PARTS = ['Head', 'Torso', 'Hand_L', 'Hand_R', 'Foot_L', 'Foot_R']
assert set(final_of.values()) == set(PARTS), f'groups give {sorted(set(final_of.values()))}'
# Keep an untouched copy of every part as the bake source: baking through the decimated
# mesh's own old UVs smears across seams, so colour is ray-cast from the original instead.
highs = []
for o in objs.values():
    h = o.copy(); h.data = o.data.copy(); sc.collection.objects.link(h); highs.append(h)
select_only(*highs); bpy.ops.object.join(); hi = bpy.context.view_layer.objects.active; hi.name = 'bake_source'
# Weld split vertices: Tripo exports faces unwelded, which leaves every face its own UV island
# after unwrapping (black seams everywhere) and stops decimation from collapsing across faces.
for o in objs.values():
    bm = bmesh.new(); bm.from_mesh(o.data)
    nv = len(bm.verts); bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4)
    log(f'{o.name}: welded {nv} -> {len(bm.verts)} verts')
    bm.to_mesh(o.data); bm.free()
total = sum(tri_count(o) for o in objs.values())
ratio = min(1.0, TRIS / total)
for n, o in objs.items():
    for attempt in range(4):
        want = max(8, int(tri_count(o) * ratio)) if attempt == 0 else int(want * 0.93)
        if tri_count(o) <= want: break
        d = o.modifiers.new('dec', 'DECIMATE'); d.decimate_type = 'COLLAPSE'
        d.ratio = want / tri_count(o); d.use_collapse_triangulate = True
        select_only(o); bpy.ops.object.modifier_apply(modifier=d.name)
        if sum(tri_count(x) for x in objs.values()) <= TRIS: break
    t = o.modifiers.new('tri', 'TRIANGULATE'); select_only(o); bpy.ops.object.modifier_apply(modifier=t.name)
    a = o.data.attributes.new('part', 'INT', 'FACE')
    a.data.foreach_set('value', [PARTS.index(final_of[n])] * len(o.data.polygons))
total = sum(tri_count(o) for o in objs.values())
log('decimated to', total, {n: tri_count(o) for n, o in objs.items()})
assert total <= TRIS, total

# 4. Join, add an atlas UV, bake every original texture into it through the old UVs.
select_only(*objs.values()); bpy.ops.object.join()
ob = bpy.context.view_layer.objects.active; ob.name = NAME
old_uv = ob.data.uv_layers[0].name
atlas = ob.data.uv_layers.new(name='atlas'); ob.data.uv_layers.active = atlas
select_only(ob); bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.02)
bpy.ops.object.mode_set(mode='OBJECT')
img = bpy.data.images.new(f'{NAME}_basecolor', TEX, TEX, alpha=False)
for mat in ob.data.materials:
    nt = mat.node_tree
    for n in nt.nodes:  # make every original texture read the original UVs
        if n.type == 'TEX_IMAGE':
            uvn = nt.nodes.new('ShaderNodeUVMap'); uvn.uv_map = old_uv
            nt.links.new(uvn.outputs['UV'], n.inputs['Vector'])
    tgt = nt.nodes.new('ShaderNodeTexImage'); tgt.image = img
    for n in nt.nodes: n.select = False
    tgt.select = True; nt.nodes.active = tgt
sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.samples = 64  # many samples per texel average the 8K fur detail instead of aliasing it
bk = sc.render.bake; bk.use_selected_to_active = True; bk.margin = 8
bk.cage_extrusion = 0.01; bk.max_ray_distance = 0.03
bk.use_pass_direct = False; bk.use_pass_indirect = False; bk.use_pass_color = True
select_only(hi, ob)
bpy.ops.object.bake(type='DIFFUSE', pass_filter={'COLOR'})
bpy.data.objects.remove(hi)
img.pack()
log('baked atlas')

# 5. One material, one UV.
ob.data.uv_layers.remove(ob.data.uv_layers[old_uv])
mat = bpy.data.materials.new(f'{NAME}_mat'); mat.use_nodes = True
nt = mat.node_tree; bsdf = nt.nodes['Principled BSDF']
tx = nt.nodes.new('ShaderNodeTexImage'); tx.image = img
nt.links.new(tx.outputs['Color'], bsdf.inputs['Base Color'])
bsdf.inputs['Roughness'].default_value = cfg.get('roughness', 0.7)
bsdf.inputs['Metallic'].default_value = 0.0
ob.data.materials.clear(); ob.data.materials.append(mat)
for p in ob.data.polygons: p.material_index = 0; p.use_smooth = True

# 6. Split into the six parts, origin at each joint.
part_attr = [0] * len(ob.data.polygons); ob.data.attributes['part'].data.foreach_get('value', part_attr)
parts = []
for i, pn in enumerate(PARTS):
    me = ob.data.copy(); me.name = pn
    bm = bmesh.new(); bm.from_mesh(me)
    bm.faces.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if part_attr[f.index] != i], context='FACES')
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context='VERTS')
    bm.to_mesh(me); bm.free()
    me.attributes.remove(me.attributes['part']); me.validate()
    o = bpy.data.objects.new(pn, me); sc.collection.objects.link(o)
    piv = joints.get(pn, Vector((0, 0, 0)))
    if pn in joints and pn[-2:] in ('_L', '_R'):
        cx = sum(v.co.x for v in me.vertices) / len(me.vertices)
        assert (piv.x < 0) == (cx < 0), f'{pn}: joint bone is on the other side'
    me.transform(Matrix.Translation(-piv)); o.location = piv
    parts.append(o)
bpy.data.objects.remove(ob)
tris = {o.name: tri_count(o) for o in parts}
log('parts', tris, 'total', sum(tris.values()))
assert sum(tris.values()) <= 3000

select_only(*parts)
bpy.ops.export_scene.gltf(filepath=dst, export_format='GLB', use_selection=True, export_yup=True,
                          export_apply=True, export_image_format='JPEG', export_image_quality=90)
log('exported', dst, f'{os.path.getsize(dst) / 1024 / 1024:.2f} MB')
for o in parts:
    log(f'  {o.name:7s} joint (godot) x={o.location.x:+.3f} y={o.location.z:.3f} z={-o.location.y:+.3f}')

# 7. Renders: face should be in *_front (camera on Blender +Y = Godot -Z).
world = bpy.data.worlds.new('w'); sc.world = world; world.use_nodes = True
world.node_tree.nodes['Background'].inputs['Color'].default_value = (0.55, 0.6, 0.68, 1)
sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
sun.data.energy = 3.0; sun.rotation_euler = (math.radians(50), 0, math.radians(150))
sc.collection.objects.link(sun)
cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); cam.data.lens = 50
sc.collection.objects.link(cam); sc.camera = cam
sc.cycles.samples = 16; sc.render.resolution_x, sc.render.resolution_y = 420, 520
c = Vector((0, 0, H_T / 2)); dist = H_T * 3.4
def shot(name, ang):
    cam.location = c + Vector((math.sin(ang) * dist, math.cos(ang) * dist, H_T * 0.25))
    cam.rotation_euler = (c - cam.location).to_track_quat('-Z', 'Y').to_euler()
    sc.render.filepath = os.path.join(renders, name); bpy.ops.render.render(write_still=True)
for n, a in (('front', 0), ('right', math.pi / 2), ('back', math.pi), ('front34', 0.6)):
    shot(f'{NAME}_{n}.png', a)
log('done')
