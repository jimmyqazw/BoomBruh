"""Blender (background) script: put a baked prop (lowpoly_bake.py output) into the game.
Names the mesh, removes stray triangles the decimation left, then kit_utils.export_glb cleans the
scene, sets the origin by the category rule and checks the result (it stops on a failed check).

blender -b --factory-startup --python tools/blender/prop_export.py -- BAKED.glb assets/models/weapons/bomb_basic.glb [MeshName]
"""
import os, sys
import bpy, bmesh
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kit_utils as kit

args = sys.argv[sys.argv.index('--') + 1:]
src, dst = args[:2]
name = args[2] if len(args) > 2 else ''.join(w.capitalize() for w in os.path.splitext(os.path.basename(dst))[0].split('_'))
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
for o in bpy.context.scene.objects:
    if o.type != 'MESH' or not o.data.materials: continue
    o.name = o.data.name = name
    bm = bmesh.new(); bm.from_mesh(o.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)   # glTF splits vertices at UV seams
    loose = [f for f in bm.faces if all(e.is_boundary for e in f.edges)]
    bmesh.ops.delete(bm, geom=loose, context='FACES')
    print('[prop]', name, 'removed', len(loose), 'stray triangles; open edges', sum(e.is_boundary for e in bm.edges))
    bm.to_mesh(o.data); bm.free()
    for p in o.data.polygons: p.use_smooth = True
kit.export_glb(dst)
