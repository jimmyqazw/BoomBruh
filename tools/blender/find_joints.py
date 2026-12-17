"""Find where each part actually touches the torso, to place joints there.

blender -b --factory-startup --python find_joints.py -- IN.glb [--dist 0.015]

For every part other than Torso, the vertices that lie inside the torso or within --dist of its
surface are the contact patch. Prints, in Godot coordinates (x, y, z; -Z is front):
  contact centre, patch size, and a suggested joint pushed a little into the torso along the
  direction from the part's centre to the contact centre, so a rotating part keeps its root buried.
Feet usually do not reach the torso; for them the top of the foot is reported instead."""
import sys, argparse
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree

argv = sys.argv[sys.argv.index('--') + 1:]
ap = argparse.ArgumentParser(); ap.add_argument('src'); ap.add_argument('--dist', type=float, default=0.015)
ap.add_argument('--bury', type=float, default=0.03)
a = ap.parse_args(argv)

bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=a.src)
objs = {o.name: o for o in bpy.data.objects if o.type == 'MESH' and o.data.materials}
dg = bpy.context.evaluated_depsgraph_get()

def world_verts(o):
    return [o.matrix_world @ v.co for v in o.data.vertices]

def g(v):  # Blender -> Godot
    return f'({v.x:+.3f}, {v.z:.3f}, {-v.y:+.3f})'

torso = objs['Torso']
bvh = BVHTree.FromObject(torso, dg)  # object space
inv = torso.matrix_world.inverted()

def inside(p_world):
    p = inv @ p_world
    hit = bvh.find_nearest(p)
    if hit[0] is None: return False, 9
    loc, nrm, _, d = hit
    return (p - loc).dot(nrm) < 0, d

for name in ('Head', 'Hand_L', 'Hand_R', 'Foot_L', 'Foot_R'):
    o = objs.get(name)
    if not o: continue
    vs = world_verts(o)
    centre = sum(vs, Vector()) / len(vs)
    patch = [v for v in vs if (lambda r: r[0] or r[1] < a.dist)(inside(v))]
    pivot_now = o.matrix_world.translation
    if patch:
        c = sum(patch, Vector()) / len(patch)
        lo = Vector([min(v[i] for v in patch) for i in range(3)]); hi = Vector([max(v[i] for v in patch) for i in range(3)])
        d = (c - centre); d = d.normalized() if d.length > 1e-6 else Vector((0, 0, 0))
        sug = c + d * a.bury
        print(f'[joint] {name:7s} contact {len(patch):3d}/{len(vs)} verts  centre {g(c)}  size {(hi-lo).x:.2f}x{(hi-lo).z:.2f}x{(hi-lo).y:.2f}  suggest {g(sug)}  now {g(pivot_now)}')
    else:
        top = max(vs, key=lambda v: v.z)
        ring = [v for v in vs if v.z > top.z - 0.02]
        c = sum(ring, Vector()) / len(ring)
        dist = inside(c)[1]
        print(f'[joint] {name:7s} no contact (gap {dist:.3f} m to torso)  top centre {g(c)}  now {g(pivot_now)}')
