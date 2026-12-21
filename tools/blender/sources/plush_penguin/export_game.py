"""Phase G: export the game files. Works on a copy in memory, the .blend stays untouched.
    Blender -b tools/blender/sources/plush_penguin/plush_penguin.blend --python-exit-code 1 --python tools/blender/sources/plush_penguin/export_game.py
Writes assets/models/characters/plush_penguin/plush_penguin.glb and plush_penguin_colliders.json."""
import bpy, json, math, os, sys
from mathutils import Matrix, Vector
HERE = bpy.path.abspath("//"); REPO = os.path.abspath(os.path.join(HERE, "../../../..")); sys.path.insert(0, os.path.join(REPO, "tools/blender"))
import kit_utils as kit
DST = os.path.join(REPO, "assets/models/characters", "plush_penguin")
spec = json.loads(bpy.context.scene["penguin_colliders"])
arm = bpy.data.objects["Character_Armature"]; skin = [o for o in bpy.data.collections["Mesh"].all_objects if o.type == 'MESH']
keep = {arm, *skin}
for o in list(bpy.data.objects):
    if o not in keep: bpy.data.objects.remove(o, do_unlink=True)
arm.animation_data_clear()
for pb in arm.pose.bones: pb.matrix_basis = Matrix.Identity(4)        # export the A-pose rest
# one fabric / eye material on the shared atlas, plus the clear dome
atlas = bpy.data.materials["MAT_Fabric_Charcoal"]; atlas.name = "plush_penguin"
next(n for n in atlas.node_tree.nodes if n.type == 'BSDF_PRINCIPLED').inputs["Sheen Weight"].default_value = 0
for o in skin:
    o.hide_set(False); o.hide_viewport = False
    if "ClearPlastic" not in o.name:
        for s in o.material_slots: s.material = atlas
body = bpy.data.objects["Body_Mesh"]; bpy.ops.object.select_all(action='DESELECT')
for o in skin: o.select_set(True)
bpy.context.view_layer.objects.active = body; bpy.ops.object.join()
for a in [a.name for a in body.data.attributes if a.name == "natural"]: body.data.attributes.remove(body.data.attributes[a])
body.name = body.data.name = "plush_penguin"
# Blender -Y becomes glTF +Z, but the game wants the front on -Z: turn everything half way round
for o in (arm, body):
    m = o.modifiers.get("Armature") if o is body else None
    o.parent = None; o.matrix_world = Matrix.Rotation(math.pi, 4, 'Z') @ o.matrix_world
arm.name = arm.data.name = "plush_penguin_rig"
bpy.context.view_layer.update(); kit.apply_transforms(); body.parent = arm
kit.export_glb(os.path.join(DST, "plush_penguin.glb"))
# the exporter centred the model on its floor area; move the record by the same amount
h = arm.matrix_world @ arm.data.bones["Body"].head_local; got = Vector((h.x, h.z, -h.y)); shift = got - Vector(spec["bones"]["Body"]["head"])
for b in spec["bones"].values():
    for k in ("head", "tail"): b[k] = [round(v + d, 5) + 0.0 for v, d in zip(b[k], shift)]
for c in spec["colliders"].values(): c["origin"] = [round(v + d, 5) + 0.0 for v, d in zip(c["origin"], shift)]
for n, b in spec["bones"].items():
    h = arm.matrix_world @ arm.data.bones[n].head_local; assert (Vector((h.x, h.z, -h.y)) - Vector(b["head"])).length < 1e-4, n
with open(os.path.join(DST, "plush_penguin_colliders.json"), "w") as f: json.dump(spec, f, indent=1)
print("EXPORT shift", tuple(round(v, 4) for v in shift), "materials", [m.name for m in body.data.materials], "size", os.path.getsize(os.path.join(DST, "plush_penguin.glb")))
