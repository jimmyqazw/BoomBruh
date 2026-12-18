"""Rig a single fused body mesh with the six ragdoll bones (BLENDER_PIPELINE.md §2, option A).

blender -b --factory-startup --python rig_skin.py -- BODY.glb PARTS_SRC.glb CONFIG.json OUT.glb
    [--smooth 8] [--renders DIR] [--bones13]

The body keeps only its colour texture; normal and roughness maps are dropped and roughness is
set from the config (default 0.7), the same as prep_parts.py.

BODY.glb      one mesh from lowpoly_bake.py (already scaled and turned).
PARTS_SRC.glb the original part-split model (e.g. Tripo part output); each body vertex takes the
              bone of the nearest original part, so the split follows the model's own parts.
CONFIG.json   the same file prep_parts.py uses: "groups", "pivots" (Godot coordinates, Hand / Foot
              given for +X and mirrored), "height", "turn".
--smooth      rounds of weight smoothing; more rounds = a wider, softer bend at each joint.

Bones: Torso (root, head at the floor centre) and Head, Hand_L, Hand_R, Foot_L, Foot_R as its
children, each with its head at the joint. At most 4 weights per vertex, normalised.

--bones13     for a model with no skeleton of its own: the same 13 bones rig_tripo.py makes, cut from
              the parts' shapes. Torso (pelvis, head at the hip joints), Torso_Spine, Torso_Chest split
              the torso by height; Head_Top is the top half of the head; each arm is cut along its
              length into Hand_X (shoulder, first 15 %), Hand_X_Mid (upper arm, to the elbow at 50 %)
              and Hand_X_Tip (forearm and paw). The feet stay one bone each."""
import sys, json, math, argparse
import bpy, bmesh
from mathutils import Vector
from mathutils.bvhtree import BVHTree

argv = sys.argv[sys.argv.index('--') + 1:]
ap = argparse.ArgumentParser()
ap.add_argument('body'); ap.add_argument('parts'); ap.add_argument('config'); ap.add_argument('out')
ap.add_argument('--smooth', type=int, default=8); ap.add_argument('--renders')
ap.add_argument('--bones13', action='store_true')
a = ap.parse_args(argv)
cfg = json.load(open(a.config, encoding='utf-8'))
def log(*m): print('[rig]', *m, flush=True)
def blender(g): return Vector((g[0], -g[2], g[1]))  # Godot (x, y, z) -> Blender

bpy.ops.wm.read_factory_settings(use_empty=True)

# 1. Original parts, placed the way lowpoly_bake.py places the body (centre, floor, scale, turn).
bpy.ops.import_scene.gltf(filepath=a.parts)
src = [o for o in bpy.context.scene.objects if o.type == 'MESH' and o.data.materials]
for o in src:
    mw = o.matrix_world.copy(); o.parent = None; o.matrix_world = mw
for o in list(bpy.context.scene.objects):
    if o not in src: bpy.data.objects.remove(o)
pts = [o.matrix_world @ v.co for o in src for v in o.data.vertices]
mn = Vector([min(p[i] for p in pts) for i in range(3)]); mx = Vector([max(p[i] for p in pts) for i in range(3)])
k = cfg['height'] / (mx.z - mn.z); turn = cfg.get('turn', 0) * math.pi / 2
c, s = math.cos(turn), math.sin(turn)
def place(p):
    q = Vector(((p.x - (mn.x + mx.x) / 2) * k, (p.y - (mn.y + mx.y) / 2) * k, (p.z - mn.z) * k))
    return Vector((q.x * c - q.y * s, q.x * s + q.y * c, q.z))
trees = {}
for o in src:
    bm = bmesh.new(); bm.from_mesh(o.data)
    for v in bm.verts: v.co = place(o.matrix_world @ v.co)
    bm.verts.ensure_lookup_table()
    trees[o.name] = BVHTree.FromBMesh(bm); bm.free()
for o in src: bpy.data.objects.remove(o)
part_of = {}
for g, names in cfg['groups'].items():
    for n in names: part_of[n] = g

# 2. Body mesh.
bpy.ops.import_scene.gltf(filepath=a.body)
body = [o for o in bpy.context.scene.objects if o.type == 'MESH' and o.data.materials][0]
mw = body.matrix_world.copy(); body.parent = None; body.matrix_world = mw
for o in list(bpy.context.scene.objects):
    if o is not body: bpy.data.objects.remove(o)
bpy.context.view_layer.objects.active = body; body.select_set(True)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
body.name = body.data.name = 'Body'
# glTF splits vertices along UV seams. Weld them back (UVs stay per corner), or each copy gets its
# own weight, smoothing cannot cross the seam, and the skin tears open there when it bends.
bm = bmesh.new(); bm.from_mesh(body.data); n0 = len(bm.verts)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5); bm.to_mesh(body.data); n1 = len(bm.verts); bm.free()
log(f'welded {n0} -> {n1} vertices')
# The custom normals glTF import stored no longer match the welded corners: clear them and shade
# smooth, or the shading breaks into dark creases all over the body.
for o in bpy.context.scene.objects: o.select_set(o is body)
bpy.context.view_layer.objects.active = body
if body.data.has_custom_normals: bpy.ops.mesh.customdata_custom_splitnormals_clear()
for poly in body.data.polygons: poly.use_smooth = True
# Colour only, like prep_parts.py: a baked normal map shows its UV seams as dark lines on the skin.
for mat in body.data.materials:
    if mat and mat.use_nodes:
        for n in [n for n in mat.node_tree.nodes if n.type == 'NORMAL_MAP']:
            mat.node_tree.nodes.remove(n)
        # Roughness map too: its black bake margin turns UV seams glossy, and they reflect as dark lines.
        bsdf = next(n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
        keep = {l.from_node for l in bsdf.inputs['Base Color'].links}
        for n in [n for n in mat.node_tree.nodes if n.type in ('TEX_IMAGE', 'SEPARATE_COLOR', 'SEPARATE_RGB') and n not in keep]:
            mat.node_tree.nodes.remove(n)
        bsdf.inputs['Roughness'].default_value = cfg.get('roughness', 0.7)
        bsdf.inputs['Metallic'].default_value = 0.0

# 3. Joints and armature.
piv = cfg['pivots']
joint = {'Torso': Vector((0, 0, 0)), 'Head': blender(piv['Head'])}
for p in ('Hand', 'Foot'):
    g = piv[p]
    joint[p + '_R'] = blender((abs(g[0]), g[1], g[2])); joint[p + '_L'] = blender((-abs(g[0]), g[1], g[2]))
arm_data = bpy.data.armatures.new('Rig'); arm = bpy.data.objects.new('Rig', arm_data)
bpy.context.scene.collection.objects.link(arm)
bpy.context.view_layer.objects.active = arm
bpy.ops.object.mode_set(mode='EDIT')
eb = arm_data.edit_bones
def bone(name, head, tail, parent=None):
    b = eb.new(name); b.head = head; b.tail = tail
    if parent: b.parent = eb[parent]; b.use_connect = False
    return b
def nearest_group(co):
    best, bd = None, 9
    for on, t in trees.items():
        hit = t.find_nearest(co)
        if hit[0] is not None and hit[3] < bd: bd, best = hit[3], on
    g = part_of[best]
    if g in ('Hand', 'Foot'): g += '_R' if co.x > 0 else '_L'
    return g
group = [nearest_group(v.co) for v in body.data.vertices]
if not a.bones13:
    bone('Torso', joint['Torso'], joint['Torso'] + Vector((0, 0, 0.5)))
    bone('Head', joint['Head'], joint['Head'] + Vector((0, 0, 0.2)), 'Torso')
    for sd, sx in (('L', -1), ('R', 1)):
        h = joint['Hand_' + sd]; bone('Hand_' + sd, h, h + Vector((sx * 0.2, 0, -0.1)), 'Torso')
        f = joint['Foot_' + sd]; bone('Foot_' + sd, f, f + Vector((0, -0.12, -0.08)), 'Torso')
else:
    vs = body.data.vertices
    hip = (joint['Foot_L'].z + joint['Foot_R'].z) / 2; neck = joint['Head'].z
    s1, s2 = hip + (neck - hip) / 3, hip + (neck - hip) * 2 / 3
    top = max(v.co.z for v, g in zip(vs, group) if g == 'Head'); hz = neck + (top - neck) * 0.45
    joint['Torso'] = Vector((0, 0, hip))
    bone('Torso', Vector((0, 0, hip)), Vector((0, 0, s1)))
    bone('Torso_Spine', Vector((0, 0, s1)), Vector((0, 0, s2)), 'Torso')
    bone('Torso_Chest', Vector((0, 0, s2)), Vector((0, joint['Head'].y, neck)), 'Torso_Spine')
    bone('Head', joint['Head'], Vector((joint['Head'].x, joint['Head'].y, hz)), 'Torso_Chest')
    bone('Head_Top', Vector((joint['Head'].x, joint['Head'].y, hz)), Vector((joint['Head'].x, joint['Head'].y, top)), 'Head')
    arm_axis = {}
    for sd in ('L', 'R'):
        h = joint['Hand_' + sd]
        end = max((v.co for v, g in zip(vs, group) if g == 'Hand_' + sd), key=lambda c: (c - h).length)
        L = (end - h).length; ax = (end - h) / L; arm_axis[sd] = (h, ax, L)
        sh, el = h + ax * L * 0.15, h + ax * L * 0.5
        bone('Hand_' + sd, h, sh, 'Torso_Chest'); bone('Hand_' + sd + '_Mid', sh, el, 'Hand_' + sd)
        bone('Hand_' + sd + '_Tip', el, end, 'Hand_' + sd + '_Mid')
        f = joint['Foot_' + sd]; bone('Foot_' + sd, f, f + Vector((0, -0.12, -0.08)), 'Torso')
    for i, v in enumerate(vs):
        g = group[i]
        if g == 'Torso': group[i] = 'Torso' if v.co.z < s1 else 'Torso_Spine' if v.co.z < s2 else 'Torso_Chest'
        elif g == 'Head' and v.co.z > hz: group[i] = 'Head_Top'
        elif g.startswith('Hand_'):
            h, ax, L = arm_axis[g[-1]]; tt = (v.co - h).dot(ax) / L
            group[i] = g if tt < 0.15 else g + '_Mid' if tt < 0.5 else g + '_Tip'
bpy.ops.object.mode_set(mode='OBJECT')

# 4. Weights: nearest original part, then smoothing across the seams.
names = [b.name for b in arm_data.bones]
vg = {n: body.vertex_groups.new(name=n) for n in names}
count = {n: 0 for n in names}
for v, g in zip(body.data.vertices, group):
    vg[g].add([v.index], 1.0, 'REPLACE'); count[g] += 1
log('vertices per bone', count)
bpy.context.view_layer.objects.active = body
for o in bpy.context.scene.objects: o.select_set(o is body)
bpy.ops.object.mode_set(mode='WEIGHT_PAINT')
for n in names:
    body.vertex_groups.active_index = vg[n].index
    bpy.ops.object.vertex_group_smooth(group_select_mode='ACTIVE', factor=0.5, repeat=a.smooth, expand=0.0)
bpy.ops.object.vertex_group_limit_total(group_select_mode='ALL', limit=4)
bpy.ops.object.vertex_group_normalize_all(group_select_mode='ALL', lock_active=False)
bpy.ops.object.mode_set(mode='OBJECT')
blend = sum(1 for v in body.data.vertices if sum(1 for g in v.groups if g.weight > 0.02) > 1)
log(f'{blend} of {len(body.data.vertices)} vertices share two or more bones (the bending skin)')

body.parent = arm
m = body.modifiers.new('Armature', 'ARMATURE'); m.object = arm
tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
assert tris <= 3000, tris

# 5. Export.
for o in bpy.context.scene.objects: o.select_set(True)
bpy.ops.export_scene.gltf(filepath=a.out, export_format='GLB', use_selection=True, export_skins=True,
                          export_animations=False, export_image_format='JPEG', export_yup=True)
import os
log(f'exported {a.out} {os.path.getsize(a.out)/1e6:.2f} MB tris {tris}')
for b in arm_data.bones:
    j = b.head_local; log(f'  {b.name:12s} parent {str(b.parent and b.parent.name):12s} head (godot) x={j.x:+.3f} y={j.z:.3f} z={-j.y:+.3f}')

# 6. Optional weight renders (each bone a colour).
if a.renders:
    cols = {'Torso': (.85, .85, .85), 'Head': (.9, .3, .3), 'Hand_L': (.2, .5, .95), 'Hand_R': (.2, .8, .4),
            'Foot_L': (.95, .7, .1), 'Foot_R': (.7, .3, .9)}
    me = body.data
    ca = me.color_attributes.new('w', 'FLOAT_COLOR', 'POINT')
    gi = {vg[n].index: n for n in names}
    for v in me.vertices:
        col = Vector((0, 0, 0))
        for g in v.groups: col += Vector(cols.get(gi[g.group], cols.get(gi[g.group].split('_')[0], (.5, .5, .5)))) * g.weight
        ca.data[v.index].color = (*col, 1)
    mat = bpy.data.materials.new('wv'); mat.use_nodes = True
    nt = mat.node_tree; at = nt.nodes.new('ShaderNodeAttribute'); at.attribute_name = 'w'
    nt.links.new(at.outputs['Color'], nt.nodes['Principled BSDF'].inputs['Base Color'])
    me.materials.clear(); me.materials.append(mat)
    sc = bpy.context.scene; sc.render.engine = 'BLENDER_EEVEE_NEXT' if 'BLENDER_EEVEE_NEXT' in [e.identifier for e in bpy.types.RenderSettings.bl_rna.properties['engine'].enum_items] else 'BLENDER_EEVEE'
    sc.render.resolution_x, sc.render.resolution_y = 420, 520
    w = bpy.data.worlds.new('w'); w.use_nodes = True; w.node_tree.nodes['Background'].inputs[1].default_value = 1.0; sc.world = w
    cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); sc.collection.objects.link(cam); sc.camera = cam
    ctr = Vector((0, 0, cfg['height'] * .5)); dist = cfg['height'] * 2.6
    for nm, ang in (('front', math.pi), ('side', math.pi / 2), ('back', 0)):
        cam.location = ctr + Vector((math.sin(ang) * dist, -math.cos(ang) * dist, cfg['height'] * .2))
        cam.rotation_euler = (ctr - cam.location).to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = os.path.join(a.renders, f'weights_{nm}.png'); bpy.ops.render.render(write_still=True)
    log('weight renders in', a.renders)
