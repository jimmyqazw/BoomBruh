"""Compare the average colour of the render with the front picture, patch by patch. Run inside Blender."""
import bpy, numpy as np
ROOT = bpy.path.abspath("//"); ns = {}; exec(open(ROOT + "compare.py").read(), ns)
im = ns["px"](ROOT + "renders/phase_d_compare_front.png")[..., :3]; w = im.shape[1] // 3
for n, x, y in (("body", 360, 980), ("head", 470, 230), ("arm", 330, 740), ("belly", 597, 800), ("belly low", 597, 1030), ("muzzle", 600, 450), ("horn", 300, 260), ("ear lining", 320, 435), ("foot", 460, 1130)):
    a, b = (im[y - 14:y + 14, x + o - 14:x + o + 14].mean((0, 1)) * 255 for o in (0, w)); print(n, a.round().astype(int), b.round().astype(int), (b / a).round(2))
