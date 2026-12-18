"""Blender (background) script: put a baked prop (lowpoly_bake.py output) into the game.
Names the mesh, removes stray triangles the decimation left, then kit_utils.export_glb cleans the
scene, sets the origin by the category rule and checks the result (it stops on a failed check).

blender -b --factory-startup --python tools/blender/prop_export.py -- BAKED.glb assets/models/weapons/bomb_basic.glb [MeshName]
        [--max-tris N] [--tex PX] [--cloth-x] [--no-normal-map]
--max-tris decimates every mesh by the same ratio so the prop has at most N triangles, --tex shrinks
textures larger than PX, and the meshes are joined into one. --cloth-x turns a flag so its cloth points
to +x, as in scenes/items/game_flag.tscn.
--no-normal-map drops the normal map, which no longer fits a heavily decimated mesh (dark blotches).
"""
import math, os, sys
import bpy, bmesh
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit_utils as kit

args = sys.argv[sys.argv.index('--') + 1:]
def opt(flag, default=None):
    return args[args.index(flag) + 1] if flag in args else default
MAX_TRIS, TEX, CLOTH_X, NO_NORMAL = opt('--max-tris'), opt('--tex'), '--cloth-x' in args, '--no-normal-map' in args
args = [a for i, a in enumerate(args) if not a.startswith('--') and (i == 0 or args[i - 1] not in ('--max-tris', '--tex'))]
src, dst = args[:2]
name = args[2] if len(args) > 2 else ''.join(w.capitalize() for w in os.path.splitext(os.path.basename(dst))[0].split('_'))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
def clean(o):
    """Merge the vertices glTF split at UV seams, drop stray triangles (all edges open)."""
    bm = bmesh.new(); bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    loose = [f for f in bm.faces if all(e.is_boundary for e in f.edges)]
    bmesh.ops.delete(bm, geom=loose, context='FACES')
    bm.to_mesh(o.data); bm.free(); return len(loose)

meshes = [o for o in bpy.context.scene.objects if o.type == 'MESH' and o.data.materials]
for o in meshes:   # Tripo puts the parts under a ROOT empty: keep where they are, drop the empty
    mw = o.matrix_world.copy(); o.parent = None; o.matrix_world = mw
for o in [o for o in bpy.context.scene.objects if o.type == 'EMPTY']: bpy.data.objects.remove(o)
kit.apply_transforms()
for o in meshes:   # each part cleaned, then decimated to its share of --max-tris (seams merged first, or it tears)
    n = clean(o)
    tris = sum(len(p.vertices) - 2 for p in o.data.polygons); share = int(MAX_TRIS) // len(meshes) if MAX_TRIS else 0
    bpy.context.view_layer.objects.active = o
    if share and tris > share:
        m = o.modifiers.new('dec', 'DECIMATE'); m.ratio = share / tris
        bpy.ops.object.modifier_apply(modifier='dec')
        n += clean(o)
    print('[prop]', o.name, tris, '->', sum(len(p.vertices) - 2 for p in o.data.polygons), 'tris; removed', n, 'stray triangles')
if len(meshes) > 1:   # one mesh per prop, a material per part
    for o in bpy.context.scene.objects: o.select_set(o in meshes)
    bpy.context.view_layer.objects.active = meshes[0]; bpy.ops.object.join()
o = bpy.context.view_layer.objects.active if len(meshes) > 1 else meshes[0]
o.name = o.data.name = name
for p in o.data.polygons: p.use_smooth = True
if CLOTH_X:   # the pole is the thin part at the bottom; turn about it so the rest points to +x
    import math
    from mathutils import Matrix, Vector
    ws = [o.matrix_world @ v.co for v in o.data.vertices]
    z0 = min(w.z for w in ws); low = [w for w in ws if w.z < z0 + 0.1]
    pole = Vector(((min(w.x for w in low) + max(w.x for w in low)) / 2, (min(w.y for w in low) + max(w.y for w in low)) / 2, 0))
    far = max(ws, key=lambda w: (w.x - pole.x) ** 2 + (w.y - pole.y) ** 2)
    ang = math.atan2(far.y - pole.y, far.x - pole.x)   # Blender +x is Godot +x
    o.data.transform(Matrix.Translation(pole) @ Matrix.Rotation(-ang, 4, 'Z') @ Matrix.Translation(-pole))
    print('[prop] cloth turned by', round(math.degrees(-ang), 1), 'deg about the pole')
if NO_NORMAL:   # a decimated mesh no longer matches the normal map baked for the full one: drop it
    for mt in o.data.materials:
        for nd in [nd for nd in mt.node_tree.nodes if nd.type == 'NORMAL_MAP']:
            for l in list(nd.outputs['Normal'].links): mt.node_tree.links.remove(l)
if TEX:
    for img in bpy.data.images:
        if img.size[0] > int(TEX): img.scale(int(TEX), int(TEX) * img.size[1] // img.size[0])
kit.export_glb(dst)
