"""Regroups a Tripo model in separate segments into the six that ragdoll_parts.py reads (Head, Body, Arm_L,
Arm_R, Foot_L, Foot_R), for a model whose head and body are one piece or whose eyes, beak or belly are
pieces of their own.

blender -b --factory-startup --python join_segments.py -- in.glb out.glb settings.json

settings.json:
  "cut":    {"mesh": "tripo_part_2", "y": 0.66}  cuts that mesh at height y of the file (y up): above is Head,
                                                  below is Body. Leave it out when the head is a piece already.
  "groups": {"Head": ["tripo_part_5", ...], "Body": [...], "Arm_L": [...], ...}  the other pieces of each.
  "mirror": {"Arm_R": "Arm_L"}  makes a group the mirror image (across x = 0) of another: for a model whose two
                                sides differ enough to leave one shoulder or hip open when it bends.
Each group becomes one mesh named after it, with one texture: the pieces' textures side by side in a grid.
In ragdoll_parts.json the character then maps its segments name to name: {"Head": "Head", "Body": "Body", ...}.
"""
import json
import math
import sys

import bmesh
import bpy
import numpy as np

CELL = 1024  # side of each piece's texture in the grid
MARGIN = 0.01  # share of a cell left at its edges, so filtering does not reach the next texture


def image_of(obj):
    return next(n.image for n in obj.data.materials[0].node_tree.nodes if n.type == "TEX_IMAGE")


def pixels_of(image):
    w, h = image.size
    pixels = np.array(image.pixels[:], dtype=np.float32).reshape(h, w, 4)
    rows = (np.arange(CELL) * h / CELL).astype(int)
    cols = (np.arange(CELL) * w / CELL).astype(int)
    return pixels[rows][:, cols]


def world_bmesh(obj):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.transform(obj.matrix_world)
    return bm


def cut(obj, height, keep_above):
    """A copy of `obj` cut at Blender height `height`, keeping one side."""
    bm = world_bmesh(obj)
    geom = list(bm.verts) + list(bm.edges) + list(bm.faces)
    bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=(0, 0, height), plane_no=(0, 0, 1),
                           clear_inner=keep_above, clear_outer=not keep_above)
    return bm


def build(source, target, cfg):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=source)
    meshes = {o.name: o for o in bpy.data.objects if o.type == "MESH"}
    imported = list(bpy.data.objects)
    pieces = {name: [] for name in cfg["groups"]}  # group -> [(bmesh in world space, image)]
    for group, names in cfg["groups"].items():
        for name in names:
            if name not in meshes:
                raise SystemExit("no mesh %s; meshes: %s" % (name, sorted(meshes)))
            pieces[group].append((world_bmesh(meshes[name]), image_of(meshes[name])))
    if "cut" in cfg:
        whole = meshes[cfg["cut"]["mesh"]]
        height = cfg["cut"]["y"]  # glTF y up is Blender z up
        pieces.setdefault("Head", []).insert(0, (cut(whole, height, True), image_of(whole)))
        pieces.setdefault("Body", []).insert(0, (cut(whole, height, False), image_of(whole)))
    for group, other in cfg.get("mirror", {}).items():
        pieces[group] = []
        for bm, image in pieces[other]:
            copy = bm.copy()
            bmesh.ops.scale(copy, vec=(-1, 1, 1), verts=copy.verts)
            bmesh.ops.reverse_faces(copy, faces=copy.faces, flip_multires=False)
            pieces[group].append((copy, image))
    missing = {"Head", "Body", "Arm_L", "Arm_R", "Foot_L", "Foot_R"} - set(pieces)
    if missing:
        raise SystemExit("groups missing: %s" % sorted(missing))
    made = []
    for group, members in pieces.items():
        side = math.ceil(math.sqrt(len(members)))
        atlas = np.zeros((CELL * side, CELL * side, 4), dtype=np.float32)
        atlas[:, :, 3] = 1.0
        joined = bmesh.new()
        for index, (bm, image) in enumerate(members):
            col, row = index % side, index // side
            atlas[row * CELL:(row + 1) * CELL, col * CELL:(col + 1) * CELL] = pixels_of(image)
            uv = bm.loops.layers.uv.active
            for face in bm.faces:
                for loop in face.loops:
                    u, v = (min(1.0, max(0.0, c)) for c in loop[uv].uv)
                    loop[uv].uv = ((col + MARGIN + u * (1 - 2 * MARGIN)) / side, (row + MARGIN + v * (1 - 2 * MARGIN)) / side)
            data = bpy.data.meshes.new("tmp")
            bm.to_mesh(data)
            bm.free()
            joined.from_mesh(data)
            bpy.data.meshes.remove(data)
        image = bpy.data.images.new(group + "_basecolor", CELL * side, CELL * side)
        image.pixels = atlas.ravel()
        image.pack()
        mat = bpy.data.materials.new(group)
        mat.use_nodes = True
        tree = mat.node_tree
        shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
        paint = tree.nodes.new("ShaderNodeTexImage")
        paint.image = image
        tree.links.new(paint.outputs["Color"], shader.inputs["Base Color"])
        data = bpy.data.meshes.new(group)
        joined.to_mesh(data)
        joined.free()
        data.materials.append(mat)
        made.append(bpy.data.objects.new(group, data))
        print("GROUP %s: %d pieces, %d tris" % (group, len(members), sum(len(p.vertices) - 2 for p in data.polygons)))
    for obj in imported:
        bpy.data.objects.remove(obj)
    for obj in made:
        bpy.context.scene.collection.objects.link(obj)
    bpy.ops.export_scene.gltf(filepath=target, export_format="GLB", export_image_format="JPEG", export_yup=True)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    build(args[0], args[1], json.load(open(args[2], encoding="utf-8")))
