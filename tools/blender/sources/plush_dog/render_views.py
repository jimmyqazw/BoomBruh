"""Render the presentation views and a wireframe sheet into renders/<PREFIX>_*.png."""
import bpy, numpy as np
ROOT = bpy.path.abspath("//"); PREFIX = globals().get("PREFIX", "phase_d")
exec(open(ROOT + "compare.py").read())
compare("Camera_MatchFront", "reference_front.webp", ROOT + "renders/%s_compare_front.png" % PREFIX)
compare("Camera_MatchOblique", "reference_oblique.webp", ROOT + "renders/%s_compare_oblique.png" % PREFIX)
s = bpy.context.scene; s.render.resolution_x = s.render.resolution_y = 1200; s.render.film_transparent = False
def shot(cam, name):
    s.camera = bpy.data.objects[cam]; s.render.filepath = ROOT + "renders/%s_%s.png" % (PREFIX, name); bpy.ops.render.render(write_still=True); return px(s.render.filepath)
VIEWS = (("Camera_Front", "front"), ("Camera_Side", "side"), ("Camera_ThreeQuarter", "three_quarter"), ("Camera_Back", "back"))
for c, n in VIEWS: shot(c, n)
# wireframe: every mesh in flat grey with its real edges drawn on top
grey = bpy.data.materials.new("tmp_grey"); ink = bpy.data.materials.new("tmp_ink"); made = []; keep = []
for m, c in ((grey, .55), (ink, .0)):
    m.use_nodes = True; b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"); b.inputs["Base Color"].default_value = (c, c, c, 1); b.inputs["Roughness"].default_value = 1
for o in list(bpy.data.collections["Mesh"].all_objects):
    if o.type != "MESH": continue
    keep.append((o, o.hide_render)); o.hide_render = True
    if "ClearPlastic" in o.name: continue
    for mat_, wire in ((grey, False), (ink, True)):
        d = o.copy(); d.data = o.data.copy(); d.data.materials.clear(); d.data.materials.append(mat_); d.hide_render = False; s.collection.objects.link(d); made.append(d)
        for p in d.data.polygons: p.material_index = 0
        if wire: w = d.modifiers.new("w", "WIREFRAME"); w.thickness = .0026; w.use_even_offset = False; w.offset = 1
tiles = [shot(c, "wire_tmp") for c, _ in VIEWS[:3]]
for d in made: me = d.data; bpy.data.objects.remove(d, do_unlink=True); bpy.data.meshes.remove(me)
for o, h in keep: o.hide_render = h
bpy.data.materials.remove(grey); bpy.data.materials.remove(ink)
import os; os.remove(ROOT + "renders/%s_wire_tmp.png" % PREFIX)
a = np.concatenate(tiles, 1); h, w = a.shape[:2]
im = bpy.data.images.new("sheet", w, h); im.pixels.foreach_set(a[::-1].astype(np.float32).ravel()); im.filepath_raw = ROOT + "renders/%s_wireframe.png" % PREFIX; im.file_format = "PNG"; im.save(); bpy.data.images.remove(im)
s.camera = bpy.data.objects["Camera_Front"]; s.render.filepath = "//renders/"
