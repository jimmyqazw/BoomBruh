"""Blender (background) script: render a GLB from four sides, textured and with one flat colour
per mesh, and print each mesh's name, triangle count and bounds (Godot axes). Also lists bones.

blender -b --factory-startup --python glb_look.py -- IN.glb RENDER_DIR
Cameras: front = Godot -Z side (Blender +Y), then right, back, left.
"""
import math, os, sys
import bpy
from mathutils import Vector

src, out = sys.argv[sys.argv.index('--') + 1:][:2]
os.makedirs(out, exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
sc = bpy.context.scene
dg = bpy.context.evaluated_depsgraph_get()
meshes = [o for o in sc.objects if o.type == 'MESH']
# The glTF importer adds an 'Icosphere' as the bone display shape; it has no material. Skip it.
for o in meshes:
    if not o.data.materials: o.hide_render = True; print('SKIP helper mesh', o.name, flush=True)
meshes = [o for o in meshes if o.data.materials]
arms = [o for o in sc.objects if o.type == 'ARMATURE']
lo = Vector((1e9,) * 3); hi = Vector((-1e9,) * 3)
for i, o in enumerate(meshes):
    ev = o.evaluated_get(dg); me = ev.to_mesh()
    pts = [o.matrix_world @ v.co for v in me.vertices]
    tris = sum(len(p.vertices) - 2 for p in me.polygons)
    mn = Vector([min(p[k] for p in pts) for k in range(3)]); mx = Vector([max(p[k] for p in pts) for k in range(3)])
    lo = Vector(map(min, lo, mn)); hi = Vector(map(max, hi, mx))
    # Godot: x = bx, y = bz, z = -by
    print(f'MESH {i} {o.name!r} mat={o.active_material.name if o.active_material else None} tris={tris} '
          f'x[{mn.x:+.3f},{mx.x:+.3f}] y[{mn.z:.3f},{mx.z:.3f}] z[{-mx.y:+.3f},{-mn.y:+.3f}]', flush=True)
    ev.to_mesh_clear()
for a in arms:
    print('ARMATURE', a.name, 'bones', len(a.data.bones), flush=True)
    for b in a.data.bones:
        h = a.matrix_world @ b.head_local
        print(f'  BONE {b.name!r} parent={b.parent.name if b.parent else None} head(godot)=({h.x:+.3f},{h.z:.3f},{-h.y:+.3f})', flush=True)
print(f'ALL x[{lo.x:+.3f},{hi.x:+.3f}] y[{lo.z:.3f},{hi.z:.3f}] z[{-hi.y:+.3f},{-lo.y:+.3f}]', flush=True)

sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.samples = 16
sc.render.resolution_x, sc.render.resolution_y = 420, 520
world = bpy.data.worlds.new('w'); sc.world = world; world.use_nodes = True
world.node_tree.nodes['Background'].inputs['Color'].default_value = (0.55, 0.6, 0.68, 1)
sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
sun.data.energy = 3.0; sun.rotation_euler = (math.radians(50), 0, math.radians(150))
sc.collection.objects.link(sun)
cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); cam.data.lens = 50
sc.collection.objects.link(cam); sc.camera = cam
H = hi.z - lo.z; c = (lo + hi) / 2; dist = max(H, hi.x - lo.x, hi.y - lo.y) * 3.1
def shot(name, ang):
    cam.location = c + Vector((math.sin(ang) * dist, math.cos(ang) * dist, H * 0.25))
    cam.rotation_euler = (c - cam.location).to_track_quat('-Z', 'Y').to_euler()
    sc.render.filepath = os.path.join(out, name)
    bpy.ops.render.render(write_still=True)
views = (('front', 0), ('right', math.pi / 2), ('back', math.pi), ('left', -math.pi / 2))
for n, a in views: shot(f'tex_{n}.png', a)
PAL = [(0.95, 0.3, 0.3), (0.6, 0.6, 0.65), (0.25, 0.55, 1.0), (0.2, 0.85, 0.45),
       (1.0, 0.75, 0.15), (0.75, 0.35, 0.95), (0.1, 0.9, 0.9), (1.0, 0.5, 0.75)]
for i, o in enumerate(meshes):
    m = bpy.data.materials.new(f'dbg{i}'); m.use_nodes = True
    m.node_tree.nodes['Principled BSDF'].inputs['Base Color'].default_value = (*PAL[i % 8], 1)
    o.data.materials.clear(); o.data.materials.append(m)
for n, a in views[:2]: shot(f'col_{n}.png', a)
print('done', flush=True)
