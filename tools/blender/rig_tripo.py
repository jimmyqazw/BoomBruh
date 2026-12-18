"""Turn a Tripo auto-rigged model (Mixamo skeleton) into the game rig on one fused body mesh.

blender -b --factory-startup --python rig_tripo.py -- BODY.glb RIGGED_SRC.glb OUT.glb
    [--height 1.18] [--turn 2] [--smooth 4] [--roughness 0.7] [--renders DIR] [--arm-joints]

BODY.glb        one mesh from lowpoly_bake.py run on the same source (same --height / --turn).
RIGGED_SRC.glb  Tripo's rigged output (mixamorig:* bones, skinned parts).

The Mixamo weights are copied onto the body (nearest surface, interpolated), then merged into 9 bones.
Each bone belongs to one of the six ragdoll parts; the part's main bone carries the part's name:

  Torso  <- Hips, LeftUpLeg, RightUpLeg      Torso_Spine <- Spine, Spine1
  Torso_Chest <- Spine2, LeftShoulder, RightShoulder (the collarbones stay with the chest)
  Head   <- Neck                             Head_Top    <- Head
  Hand_L <- LeftArm, LeftForeArm, LeftHand and fingers: one stiff arm that turns at the shoulder joint
  Foot_L <- LeftLeg, LeftFoot, toes          (and the same for Right / _R)

--arm-joints gives the older 13-bone arm instead: Hand_L <- LeftShoulder (the collarbone, so it turns
near the neck), Hand_L_Mid <- LeftArm (upper arm), Hand_L_Tip <- LeftForeArm, LeftHand and fingers.

Mixamo "Left" is the character's left; after the turn that is -X in Godot, checked below.
--smooth blends the weights across the seams where Tripo's parts met (Tripo weights each part alone)."""
import sys, os, math, argparse
import bpy, bmesh
from mathutils import Vector, Matrix

argv = sys.argv[sys.argv.index('--') + 1:]
ap = argparse.ArgumentParser()
ap.add_argument('body'); ap.add_argument('src'); ap.add_argument('out')
ap.add_argument('--height', type=float, default=1.18); ap.add_argument('--turn', type=int, default=2)
ap.add_argument('--smooth', type=int, default=4); ap.add_argument('--roughness', type=float, default=0.7)
ap.add_argument('--renders')
ap.add_argument('--arm-joints', action='store_true', help='13 bones: collarbone, upper arm and forearm')
a = ap.parse_args(argv)
def log(*m): print('[rig]', *m, flush=True)

def target(name):
    n = name.split(':')[-1]
    side = '_L' if n.startswith('Left') else '_R' if n.startswith('Right') else ''
    b = n.replace('Left', '').replace('Right', '')
    if b in ('Hips', 'UpLeg'): return 'Torso'
    if b in ('Spine', 'Spine1'): return 'Torso_Spine'
    if b == 'Spine2': return 'Torso_Chest'
    if b == 'Neck': return 'Head'
    if b.startswith('Head') and not b.startswith('HeadTop'): return 'Head_Top'
    if b == 'HeadTop_End': return 'Head_Top'
    if not a.arm_joints:
        if b == 'Shoulder': return 'Torso_Chest'
        if b in ('Arm', 'ForeArm', 'Hand') or b.startswith('Hand'): return 'Hand' + side
    if b == 'Shoulder': return 'Hand' + side
    if b == 'Arm': return 'Hand' + side + '_Mid'
    if b in ('ForeArm', 'Hand') or b.startswith('Hand'): return 'Hand' + side + '_Tip'
    if b in ('Leg', 'Foot', 'ToeBase', 'Toe_End'): return 'Foot' + side
    raise ValueError('unmapped bone ' + name)

bpy.ops.wm.read_factory_settings(use_empty=True)

# 1. Rigged source, placed like lowpoly_bake.py places the body (centre x/y, floor, scale, turn).
bpy.ops.import_scene.gltf(filepath=a.src)
arm = next(o for o in bpy.context.scene.objects if o.type == 'ARMATURE')
src = [o for o in bpy.context.scene.objects if o.type == 'MESH' and o.data.materials]
for o in list(bpy.context.scene.objects):
    if o is not arm and o not in src: bpy.data.objects.remove(o)
pts = [o.matrix_world @ v.co for o in src for v in o.data.vertices]
mn = Vector([min(p[i] for p in pts) for i in range(3)]); mx = Vector([max(p[i] for p in pts) for i in range(3)])
k = a.height / (mx.z - mn.z)
M = (Matrix.Rotation(a.turn * math.pi / 2, 4, 'Z') @ Matrix.Scale(k, 4)
     @ Matrix.Translation(Vector((-(mn.x + mx.x) / 2, -(mn.y + mx.y) / 2, -mn.z))))
# rest-pose bone ends in final space
bones = {b.name: (M @ arm.matrix_world @ b.head_local, M @ arm.matrix_world @ b.tail_local) for b in arm.data.bones}
# source meshes in final space, rest pose, joined into one weight source
for o in src:
    for md in list(o.modifiers): o.modifiers.remove(md)
    mw = M @ o.matrix_world; o.parent = None; o.matrix_world = mw
bpy.data.objects.remove(arm)
for o in bpy.context.scene.objects: o.select_set(o in src)
bpy.context.view_layer.objects.active = src[0]
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
bpy.ops.object.join(); wsrc = bpy.context.view_layer.objects.active
log('source bones', len(bones), 'weight groups', len(wsrc.vertex_groups))

# 2. Body: weld UV-seam splits (else seams tear when skinned), colour-only material.
bpy.ops.import_scene.gltf(filepath=a.body)
body = next(o for o in bpy.context.scene.objects if o.type == 'MESH' and o is not wsrc and o.data.materials)
mw = body.matrix_world.copy(); body.parent = None; body.matrix_world = mw
for o in list(bpy.context.scene.objects):
    if o not in (body, wsrc): bpy.data.objects.remove(o)
for o in bpy.context.scene.objects: o.select_set(o is body)
bpy.context.view_layer.objects.active = body
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
body.name = body.data.name = 'Body'
bm = bmesh.new(); bm.from_mesh(body.data); n0 = len(bm.verts)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5); bm.to_mesh(body.data); bm.free()
log(f'welded {n0} -> {len(body.data.vertices)} vertices')
# The custom normals glTF import stored no longer match the welded corners: clear them and shade
# smooth, or the shading breaks into dark creases all over the body.
for o in bpy.context.scene.objects: o.select_set(o is body)
bpy.context.view_layer.objects.active = body
if body.data.has_custom_normals: bpy.ops.mesh.customdata_custom_splitnormals_clear()
for poly in body.data.polygons: poly.use_smooth = True
for mat in body.data.materials:
    bsdf = next(n for n in mat.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')
    keep = {l.from_node for l in bsdf.inputs['Base Color'].links}
    for n in [n for n in mat.node_tree.nodes if n.type in ('TEX_IMAGE', 'NORMAL_MAP', 'SEPARATE_COLOR', 'SEPARATE_RGB') and n not in keep]:
        mat.node_tree.nodes.remove(n)
    bsdf.inputs['Roughness'].default_value = a.roughness; bsdf.inputs['Metallic'].default_value = 0.0

# 3. Copy weights from the source surface.
for n in wsrc.vertex_groups.keys(): body.vertex_groups.new(name=n)
dt = body.modifiers.new('wt', 'DATA_TRANSFER'); dt.object = wsrc
dt.use_vert_data = True; dt.data_types_verts = {'VGROUP_WEIGHTS'}; dt.vert_mapping = 'POLYINTERP_NEAREST'
dt.layers_vgroup_select_src = 'ALL'; dt.layers_vgroup_select_dst = 'NAME'
bpy.ops.object.modifier_apply(modifier=dt.name)
bpy.data.objects.remove(wsrc)

# 4. Merge into the game bones (9, or 13 with --arm-joints).
arm = (('Hand', ''), ('Hand', '_Mid'), ('Hand', '_Tip')) if a.arm_joints else (('Hand', ''),)
names = ['Torso', 'Torso_Spine', 'Torso_Chest', 'Head', 'Head_Top'] + \
        [f'{p}_{s}{x}' for s in 'LR' for p, x in arm] + ['Foot_L', 'Foot_R']
acc = [{} for _ in body.data.vertices]
for v in body.data.vertices:
    for g in v.groups:
        t = target(body.vertex_groups[g.group].name); acc[v.index][t] = acc[v.index].get(t, 0) + g.weight
for g in list(body.vertex_groups): body.vertex_groups.remove(g)
vg = {n: body.vertex_groups.new(name=n) for n in names}
empty = 0
for i, d in enumerate(acc):
    if not d: d = {'Torso': 1.0}; empty += 1
    for t, w in d.items(): vg[t].add([i], w, 'REPLACE')
if empty: log('vertices with no source weight (given to Torso):', empty)
bpy.ops.object.mode_set(mode='WEIGHT_PAINT')
if a.smooth:
    bpy.ops.object.vertex_group_smooth(group_select_mode='ALL', factor=0.5, repeat=a.smooth, expand=0.0)
bpy.ops.object.vertex_group_limit_total(group_select_mode='ALL', limit=4)
bpy.ops.object.vertex_group_normalize_all(group_select_mode='ALL', lock_active=False)
bpy.ops.object.mode_set(mode='OBJECT')
count = {n: sum(1 for v in body.data.vertices for g in v.groups if g.group == vg[n].index and g.weight > .5) for n in names}
log('vertices mainly on each bone', count)

# 5. Armature from the merged Mixamo bones (head of the first, tail of the last in each group).
def span(*mix):
    h = bones['mixamorig:' + mix[0]][0]; t = bones['mixamorig:' + mix[-1]][1]; return h, t
defs = {
    'Torso': (span('Hips'), None), 'Torso_Spine': (span('Spine', 'Spine1'), 'Torso'),
    'Torso_Chest': (span('Spine2'), 'Torso_Spine'),
    'Head': (span('Neck'), 'Torso_Chest'), 'Head_Top': ((bones['mixamorig:Head'][0], bones['mixamorig:Head'][0] + Vector((0, 0, .2))), 'Head'),
}
for s, m in (('L', 'Left'), ('R', 'Right')):
    if a.arm_joints:
        defs[f'Hand_{s}'] = (span(m + 'Shoulder'), 'Torso_Chest')
        defs[f'Hand_{s}_Mid'] = (span(m + 'Arm'), f'Hand_{s}')
        defs[f'Hand_{s}_Tip'] = (span(m + 'ForeArm', m + 'Hand'), f'Hand_{s}_Mid')
    else:   # head at the shoulder joint, tail at the end of the hand
        defs[f'Hand_{s}'] = (span(m + 'Arm', m + 'ForeArm', m + 'Hand'), 'Torso_Chest')
    defs[f'Foot_{s}'] = (span(m + 'Foot', m + 'ToeBase'), 'Torso')
for s, sign in (('L', -1), ('R', 1)):  # Godot left is -X
    for n in (f'Hand_{s}', f'Foot_{s}'):
        assert defs[n][0][0].x * sign > 0, f'{n} is on the wrong side: x={defs[n][0][0].x:.3f}'
ad = bpy.data.armatures.new('Rig'); rig = bpy.data.objects.new('Rig', ad); bpy.context.scene.collection.objects.link(rig)
for o in bpy.context.scene.objects: o.select_set(o is rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode='EDIT')
for n in names:
    (h, t), p = defs[n]
    b = ad.edit_bones.new(n); b.head = h; b.tail = t if (t - h).length > 0.02 else h + (t - h).normalized() * 0.05
for n in names:
    p = defs[n][1]
    if p: ad.edit_bones[n].parent = ad.edit_bones[p]; ad.edit_bones[n].use_connect = False
bpy.ops.object.mode_set(mode='OBJECT')
body.parent = rig; md = body.modifiers.new('Armature', 'ARMATURE'); md.object = rig
tris = sum(len(p.vertices) - 2 for p in body.data.polygons)
assert tris <= 3000, tris

for o in bpy.context.scene.objects: o.select_set(True)
bpy.ops.export_scene.gltf(filepath=a.out, export_format='GLB', use_selection=True, export_skins=True,
                          export_animations=False, export_image_format='JPEG', export_yup=True)
log(f'exported {a.out} {os.path.getsize(a.out)/1e6:.2f} MB tris {tris} bones {len(names)}')
for n in names:
    h = defs[n][0][0]; log(f'  {n:12s} parent {str(defs[n][1]):12s} head (godot) ({h.x:+.3f}, {h.z:.3f}, {-h.y:+.3f})')

if a.renders:  # weight colours, one per ragdoll part, lighter for the secondary bones
    base = {'Torso': (.85, .85, .85), 'Head': (.9, .3, .3), 'Hand_L': (.2, .5, .95), 'Hand_R': (.2, .8, .4),
            'Foot_L': (.95, .7, .1), 'Foot_R': (.7, .3, .9)}
    def col(n):
        for p, c in base.items():
            if n == p: return Vector(c)
            if n.startswith(p + '_'): return Vector(c) * .55 + Vector((.45, .45, .45)) * (1 if n.endswith('Tip') or n.endswith('Top') or n.endswith('Chest') else .5)
        return Vector((1, 0, 1))
    me = body.data; ca = me.color_attributes.new('w', 'FLOAT_COLOR', 'POINT'); gi = {vg[n].index: n for n in names}
    for v in me.vertices:
        c = Vector((0, 0, 0))
        for g in v.groups: c += col(gi[g.group]) * g.weight
        ca.data[v.index].color = (*c, 1)
    mat = bpy.data.materials.new('wv'); mat.use_nodes = True; nt = mat.node_tree
    at = nt.nodes.new('ShaderNodeAttribute'); at.attribute_name = 'w'
    nt.links.new(at.outputs['Color'], nt.nodes['Principled BSDF'].inputs['Base Color'])
    me.materials.clear(); me.materials.append(mat)
    sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.samples = 16
    sc.render.resolution_x, sc.render.resolution_y = 420, 520
    w = bpy.data.worlds.new('w'); w.use_nodes = True; bg = w.node_tree.nodes['Background']
    bg.inputs[0].default_value = (1, 1, 1, 1); bg.inputs[1].default_value = 1.0; sc.world = w
    cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); sc.collection.objects.link(cam); sc.camera = cam
    ctr = Vector((0, 0, a.height * .5)); dist = a.height * 2.6
    for nm, ang in (('front', math.pi), ('side', math.pi / 2), ('back', 0)):
        cam.location = ctr + Vector((math.sin(ang) * dist, -math.cos(ang) * dist, a.height * .2))
        cam.rotation_euler = (ctr - cam.location).to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = os.path.join(a.renders, f'weights_{nm}.png'); bpy.ops.render.render(write_still=True)
    log('weight renders in', a.renders)
