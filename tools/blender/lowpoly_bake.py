"""Blender (background) script: high-poly GLB -> game-ready low-poly GLB with baked textures.

blender -b --factory-startup --python lowpoly_bake.py -- IN.glb OUT.glb RENDER_DIR
        [--tris 2900] [--tex 1024] [--height 1.18] [--turn 0] [--samples 64] [--margin 64]

--turn N rotates the model N*90 degrees about the vertical axis before export, to set the front.
Renders: high_{front,left,right}.png and low_{front,right,back,left}.png in RENDER_DIR.
The camera for *_front sits on Blender -Y. The model's own front faces Godot -Z when it shows in
low_back.png (Blender +Y). Check the renders and change --turn if it does not.
The mesh, material and texture names come from OUT's file name.
"""
import argparse, math, os, sys, time
import bpy, bmesh
from mathutils import Vector

argv = sys.argv[sys.argv.index('--') + 1:]
ap = argparse.ArgumentParser()
ap.add_argument('src'); ap.add_argument('dst'); ap.add_argument('renders')
ap.add_argument('--tris', type=int, default=2900)
ap.add_argument('--tex', type=int, default=1024)
ap.add_argument('--height', type=float, default=1.18)
ap.add_argument('--turn', type=int, default=0)
# many samples per texel average fine source detail (fur) instead of aliasing it into dark streaks
ap.add_argument('--samples', type=int, default=64)
# colour spread past each UV island; wide enough to fill the gaps between the many small islands, so
# smaller mip levels (the model seen from a distance) do not mix black into the seams as dark streaks
ap.add_argument('--margin', type=int, default=64)
ap.add_argument('--no-renders', action='store_true')
a = ap.parse_args(argv)
os.makedirs(a.renders, exist_ok=True)
NAME = os.path.splitext(os.path.basename(a.dst))[0]
T0 = time.time()
def log(*m): print(f'[{time.time()-T0:7.1f}s]', *m, flush=True)

def tri_count(ob):
    return sum(len(p.vertices) - 2 for p in ob.data.polygons)

def select_only(*obs):
    bpy.ops.object.select_all(action='DESELECT')
    for o in obs: o.select_set(True)
    bpy.context.view_layer.objects.active = obs[-1]

# 1. Clean scene, import.
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=a.src)
# A model made of several parts (Tripo part output) is joined into one; the voxel remesh below
# then fuses the parts into a single closed skin. Meshes without a material are importer helpers.
meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH' and o.data.materials]
assert meshes, 'no mesh with a material'
for o in meshes:  # unparent, keep transform
    mw = o.matrix_world.copy(); o.parent = None; o.matrix_world = mw
for o in list(bpy.context.scene.objects):
    if o not in meshes:
        bpy.data.objects.remove(o)
select_only(*meshes)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
if len(meshes) > 1:
    bpy.ops.object.join()
    log('joined', len(meshes), 'parts')
hi = bpy.context.view_layer.objects.active
log('imported', hi.name, 'tris', tri_count(hi))

# 2. Scale to target height, origin at bottom centre, optional turn.
co = [v.co for v in hi.data.vertices]
mn = Vector((min(c.x for c in co), min(c.y for c in co), min(c.z for c in co)))
mx = Vector((max(c.x for c in co), max(c.y for c in co), max(c.z for c in co)))
k = a.height / (mx.z - mn.z)
hi.location = (-(mn.x + mx.x) / 2 * k, -(mn.y + mx.y) / 2 * k, -mn.z * k)
hi.scale = (k, k, k)
hi.rotation_mode = "XYZ"; hi.rotation_euler = (0, 0, a.turn * math.pi / 2)
select_only(hi)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
log(f'scaled x{k:.3f} to {a.height} m')

# 3. Low copy: weld, decimate, triangulate.
lo = hi.copy(); lo.data = hi.data.copy(); lo.name = NAME; lo.data.name = NAME
bpy.context.scene.collection.objects.link(lo)
lo.data.materials.clear()
bm = bmesh.new(); bm.from_mesh(lo.data)
bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
bm.to_mesh(lo.data); bm.free()
bm = bmesh.new(); bm.from_mesh(lo.data)
log('welded, tris', tri_count(lo), 'verts', len(bm.verts),
    'boundary edges', sum(1 for e in bm.edges if e.is_boundary),
    'non-manifold edges', sum(1 for e in bm.edges if not e.is_manifold))
bm.free()
# Voxel remesh gives one closed, clean surface so collapse decimation can reach the target.
# Colour and detail come back through the bake, so the original topology is not needed.
rm = lo.modifiers.new('remesh', 'REMESH')
rm.mode = 'VOXEL'; rm.voxel_size = 0.003; rm.adaptivity = 0.0
select_only(lo)
bpy.ops.object.modifier_apply(modifier=rm.name)
log('remeshed, tris', tri_count(lo))
target = a.tris
for attempt in range(6):
    mod = lo.modifiers.new('dec', 'DECIMATE')
    mod.decimate_type = 'COLLAPSE'
    mod.ratio = max(1e-6, target / tri_count(lo))
    mod.use_collapse_triangulate = True
    select_only(lo)
    bpy.ops.object.modifier_apply(modifier=mod.name)
    n = tri_count(lo)
    log('decimated ->', n)
    if n <= a.tris:
        break
    target = int(target * 0.95)
tri = lo.modifiers.new('tri', 'TRIANGULATE')
bpy.ops.object.modifier_apply(modifier=tri.name)
lo.data.validate(verbose=True)
for p in lo.data.polygons: p.use_smooth = True
assert tri_count(lo) <= a.tris, tri_count(lo)

# 4. New UVs on the low mesh.
while lo.data.uv_layers: lo.data.uv_layers.remove(lo.data.uv_layers[0])
lo.data.uv_layers.new(name='UVMap')
select_only(lo)
bpy.ops.object.mode_set(mode='EDIT')
bpy.ops.mesh.select_all(action='SELECT')
bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.02)
bpy.ops.object.mode_set(mode='OBJECT')
log('uv unwrapped')

# 5. Bake colour, roughness and normal from high to low.
mat = bpy.data.materials.new(f'{NAME}_mat'); mat.use_nodes = True
lo.data.materials.append(mat)
nt = mat.node_tree; bsdf = nt.nodes['Principled BSDF']
bsdf.inputs['Metallic'].default_value = 0.0
imgs = {}
for key, cs in (('basecolor', 'sRGB'), ('roughness', 'Non-Color'), ('normal', 'Non-Color')):
    im = bpy.data.images.new(f'{NAME}_{key}', a.tex, a.tex, alpha=False)
    im.colorspace_settings.name = cs
    node = nt.nodes.new('ShaderNodeTexImage'); node.image = im; node.name = key
    imgs[key] = (im, node)
sc = bpy.context.scene
sc.render.engine = 'CYCLES'
sc.cycles.device = 'CPU'
sc.cycles.samples = a.samples
bk = sc.render.bake
bk.use_selected_to_active = True
bk.cage_extrusion = 0.015
bk.max_ray_distance = 0.05
bk.margin = a.margin
for key, btype in (('basecolor', 'DIFFUSE'), ('roughness', 'ROUGHNESS'), ('normal', 'NORMAL')):
    im, node = imgs[key]
    for n in nt.nodes: n.select = False
    node.select = True; nt.nodes.active = node
    select_only(hi, lo)
    kw = dict(type=btype)
    if btype == 'DIFFUSE':
        bk.use_pass_direct = False; bk.use_pass_indirect = False; bk.use_pass_color = True
        kw.update(pass_filter={'COLOR'})
    bpy.ops.object.bake(**kw)
    im.pack()
    log('baked', key)
L = nt.links
L.new(imgs['basecolor'][1].outputs['Color'], bsdf.inputs['Base Color'])
L.new(imgs['roughness'][1].outputs['Color'], bsdf.inputs['Roughness'])
nm = nt.nodes.new('ShaderNodeNormalMap')
L.new(imgs['normal'][1].outputs['Color'], nm.inputs['Color'])
L.new(nm.outputs['Normal'], bsdf.inputs['Normal'])

# 6. Export only the low mesh.
select_only(lo)
bpy.ops.export_scene.gltf(filepath=a.dst, export_format='GLB', use_selection=True,
                          export_yup=True, export_apply=True,
                          export_image_format='JPEG', export_image_quality=90)
log('exported', a.dst, f'{os.path.getsize(a.dst)/1024/1024:.2f} MB', 'tris', tri_count(lo))
co = [v.co for v in lo.data.vertices]
log('low bounds z', round(min(c.z for c in co), 4), round(max(c.z for c in co), 4),
    'x', round(min(c.x for c in co), 3), round(max(c.x for c in co), 3),
    'y', round(min(c.y for c in co), 3), round(max(c.y for c in co), 3))

# 7. Preview renders (camera on -Y is "front" = Blender -Y).
if not a.no_renders:
    world = bpy.data.worlds.new('w'); sc.world = world; world.use_nodes = True
    world.node_tree.nodes['Background'].inputs['Color'].default_value = (0.55, 0.6, 0.68, 1)
    world.node_tree.nodes['Background'].inputs['Strength'].default_value = 0.8
    sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN'))
    sun.data.energy = 3.0; sun.rotation_euler = (math.radians(50), 0, math.radians(-30))
    sc.collection.objects.link(sun)
    cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam'))
    cam.data.lens = 50; sc.collection.objects.link(cam); sc.camera = cam
    sc.render.resolution_x, sc.render.resolution_y = 420, 520
    sc.cycles.samples = 24
    sc.render.film_transparent = False
    try: sc.cycles.use_denoising = True
    except Exception: pass
    c = Vector((0, 0, a.height * 0.5)); dist = a.height * 3.1
    def shot(name, ang):
        cam.location = c + Vector((math.sin(ang) * dist, -math.cos(ang) * dist, a.height * 0.25))
        cam.rotation_euler = (c - cam.location).to_track_quat('-Z', 'Y').to_euler()
        sc.render.filepath = os.path.join(a.renders, name)
        bpy.ops.render.render(write_still=True)
        log('rendered', name)
    lo.hide_render = True; shot('high_front.png', 0); shot('high_left.png', -math.pi / 2); shot('high_right.png', math.pi / 2)
    lo.hide_render = False; hi.hide_render = True
    for nm_, ang in (('low_front.png', 0), ('low_right.png', math.pi / 2), ('low_back.png', math.pi), ('low_left.png', -math.pi / 2)):
        shot(nm_, ang)
log('done')
