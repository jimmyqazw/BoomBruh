"""Blender (background) script: turn a 13-bone game character (collarbone Hand_X, upper arm Hand_X_Mid,
forearm Hand_X_Tip) into the 9-bone rig with one stiff arm, without the Tripo source:
  - the collarbone weights go to Torso_Chest, so the shoulders stay with the chest;
  - Hand_X_Mid and Hand_X_Tip become Hand_X, with its head at the shoulder joint (Mid's head).

blender -b --factory-startup --python tools/blender/merge_arm_bones.py -- IN.glb OUT.glb
"""
import os, sys
import bpy
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit_utils as kit

src, dst = sys.argv[sys.argv.index('--') + 1:][:2]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
kit.clean_scene()
rig = next(o for o in bpy.context.scene.objects if o.type == 'ARMATURE')
body = next(o for o in bpy.context.scene.objects if o.type == 'MESH' and o.find_armature() is rig)
if 'Hand_L_Mid' not in rig.data.bones: sys.exit(f'{src} has no Hand_L_Mid: already one bone per arm?')

def move(frm, to):   # add the weights of group frm to group to, then drop frm
    g, t = body.vertex_groups[frm], body.vertex_groups.get(to) or body.vertex_groups.new(name=to)
    for v in body.data.vertices:
        for e in v.groups:
            if e.group == g.index and e.weight > 0: t.add([v.index], e.weight, 'ADD')
    body.vertex_groups.remove(g)

for s in 'LR':
    move(f'Hand_{s}', 'Torso_Chest')
    body.vertex_groups[f'Hand_{s}_Mid'].name = f'Hand_{s}'
    move(f'Hand_{s}_Tip', f'Hand_{s}')
bpy.context.view_layer.objects.active = rig
for o in bpy.context.scene.objects: o.select_set(o is rig)
bpy.ops.object.mode_set(mode='EDIT')
eb = rig.data.edit_bones
for s in 'LR':
    mid, tip = eb[f'Hand_{s}_Mid'], eb[f'Hand_{s}_Tip']
    head, tail = mid.head.copy(), tip.tail.copy()
    for n in (f'Hand_{s}', f'Hand_{s}_Mid', f'Hand_{s}_Tip'): eb.remove(eb[n])
    b = eb.new(f'Hand_{s}'); b.head, b.tail = head, tail; b.parent = eb['Torso_Chest']
bpy.ops.object.mode_set(mode='OBJECT')
print('[merge] bones', [b.name for b in rig.data.bones])
kit.export_glb(dst)
