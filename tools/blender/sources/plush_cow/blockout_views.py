"""Phase B renders: four views, a 2 x 2 sheet and the two reference comparisons. Run inside Blender after blockout.py."""
import bpy, numpy as np
ROOT = bpy.path.abspath("//"); ns = {}
exec(open(ROOT + "compare.py").read(), ns)
tiles = []
for n, c in (("front", "Front"), ("side", "Side"), ("three_quarter", "ThreeQuarter"), ("back", "Back")):
    a = ns["render"]("Camera_" + c, ns["TMP"] + "v.png", 1200); al = a[..., 3:4]
    a = np.dstack([a[..., :3] * al + 1 - al, np.ones(a.shape[:2])]).astype(np.float32); tiles.append(a)
    im = bpy.data.images.new("v", 1200, 1200); im.pixels.foreach_set(a[::-1].ravel())
    im.filepath_raw = ROOT + "renders/phase_b_%s.png" % n; im.file_format = 'PNG'; im.save(); bpy.data.images.remove(im)
sh = np.vstack([np.hstack(tiles[:2]), np.hstack(tiles[2:])])
im = bpy.data.images.new("v", 2400, 2400); im.pixels.foreach_set(sh[::-1].ravel().astype(np.float32))
im.filepath_raw = ROOT + "renders/phase_b_sheet.png"; im.file_format = 'PNG'; im.save(); bpy.data.images.remove(im)
for cam, file, out in (("Camera_MatchFront", "reference_front.webp", "front"), ("Camera_MatchOblique", "reference_oblique.webp", "oblique")):
    ns["compare"](cam, file, ROOT + "renders/phase_b_compare_%s.png" % out, range(160, 1220, 60))
# close-up of the horns: front, outer side and from above
import math
from mathutils import Vector
tiles = []
for d in ((0, -1, .05), (.97, -.25, .15), (.5, -.6, .75)):
    c = bpy.data.cameras.new("tmp"); o = bpy.data.objects.new("tmp_horn", c); bpy.context.scene.collection.objects.link(o)
    t = Vector((.26, .02, 1.06)); o.location = t + Vector(d).normalized() * 5; c.lens = 264 * 1.12
    o.rotation_euler = (t - o.location).to_track_quat('-Z', 'Y').to_euler(); bpy.context.view_layer.update()
    a = ns["render"]("tmp_horn", ns["TMP"] + "v.png", 800); al = a[..., 3:4]
    tiles.append(np.dstack([a[..., :3] * al + 1 - al, np.ones(a.shape[:2])]).astype(np.float32))
    bpy.data.objects.remove(o); bpy.data.cameras.remove(c)
sh = np.hstack(tiles); im = bpy.data.images.new("v", 2400, 800); im.pixels.foreach_set(sh[::-1].ravel())
im.filepath_raw = ROOT + "renders/phase_b_horn_detail.png"; im.file_format = 'PNG'; im.save(); bpy.data.images.remove(im)
