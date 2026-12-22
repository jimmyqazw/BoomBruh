"""Cuts a character .glb (skinned, or already in separate segments) into the 13 rigid parts of docs/BLENDER_PIPELINE.md section 2.

blender -b --factory-startup --python ragdoll_parts.py -- in.glb out.glb [settings.json]
An output name that ends in _medium or _high makes that quality version, with the settings of TIERS below.

Each part is one closed mesh whose origin and axes are those of its rigid body in SpazBody, so the
game can draw it straight on that body. Joints get domes on both sides that sit inside each other.
Coordinates below are Godot's (x right, y up, -z front); B() converts to Blender.
"""
import json
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector, geometry
from mathutils.bvhtree import BVHTree

# Standing pose of the bodies, measured in game: origin and z axis; x stays sideways.
POSE = {
    "Head": ((0, 0.95, 0), (0, 0, 1)), "Torso": ((0, 0.497, 0), (0, 0, 1)),
    "Pelvis": ((0, 0.374, 0.004), (0, 0.389, 0.921)),
    "UpperArm": ((0.161, 0.504, 0.03), (0, 0.951, -0.308)), "LowerArm": ((0.153, 0.385, -0.013), (0, 0.582, 0.813)),
    "UpperLeg": ((0.095, 0.28, 0.0), (0, 1, 0)), "LowerLeg": ((0.088, 0.125, 0.0), (0, 1, 0)),
    "Foot": ((0.085, 0.075, -0.08), (0, 1, 0)),
}
DEFAULTS = {
    "neck": None, "waist": 0.36, "hip": 0.12, "shoulder": -0.02, "belly_bottom": 0.2,
    "leg_split": None, "arm_width": 0.9, "body_width": 0.86,
    # Height of the neck and size of the head after the cut; None keeps the model's own.
    "neck_to": None, "head_size": 1.0, "cap_rise": 0.09, "hip_rise": 0.035,
    "upper_arm": 0.17, "lower_arm": 0.22, "foot_forward": 0.0, "source_tris": 2000, "loose_share": None, "round": 8, "leg_radius": 0.07, "leg_low": 0.128, "limit": 2980, "tail_y": -9.0,
    # Where the belly meets the inside of a foot (x, height). The belly between the feet comes off there,
    # along a slope; None when the feet hang on legs of their own.
    "crotch": None,
    # A model in separate segments without a skeleton: mesh name -> Head, Body, Arm_L, Arm_R, Foot_L, Foot_R or
    # Tail (_L is the character's own left, +x in a file that faces -y). "scale" brings its skull to 1.18 m, "shares" says how the triangles are divided.
    "rounding": 0,  # how often every triangle is split in four along the curve of the surface before the reduction
    "smoothing": 1,  # finer meshes need more passes of shoulder_smooth for the same effect
    "tier": False,
    "paint": None,  # a larger colour texture with the same layout
    "segments": None, "scale": 1.2, "atlas": 1024,
    "shares": {"Head": 0.42, "Body": 0.28, "Arm": 0.075, "Foot": 0.055, "Tail": 0.04},
    "elbow_girth": 0.07,  # most the elbow may stand out from the arm's axis; the forearm narrows with it
    "arm_girth": 0.125,  # most an upper arm may stand out from its axis
    # The forearm's own girth as a share of what the elbow allows (sideways, front to back): flat flippers, slim paws.
    # Only the model gets slimmer; the physics capsule of the arm stays as it is and may stand out of it.
    "forearm": (1.0, 1.0),
    "ball": (30, 60),  # rings of the elbow ball, in degrees
    "plain_arms": False,  # a simple cap on the shoulder end, to leave more faces for the body
    # Feet above this height take one colour: the belly patch of the toys reaches down to the instep.
    "instep": 0.07, "seat": 0.3,
    "head_most": 1.25, "shoulder_smooth": 8, "arm_from": 0.03,  # where the arm starts below its joint; its round end lies in the shoulder
}
# Finer versions of the same character for faster phones. They go over the character's own settings;
# a character may correct them in the settings file under "medium" or "high".
TIERS = {
    "medium": {"rounding": 1, "source_tris": 5000, "limit": 6000, "round": 14, "ball": (22, 45, 68), "loose_share": None, "plain_arms": False, "smoothing": 3},
    "high": {"rounding": 2, "source_tris": 10500, "limit": 12000, "round": 22, "ball": (15, 30, 45, 60, 75), "loose_share": None, "plain_arms": False, "smoothing": 6, "atlas": 2048},
}
# Physics shapes of SpazBody (docs/DESIGN_ACTIVE.md 1.6) in their body's own frame: axis, half length along it, radius.
SOLID = {"Head": ((0, 0, 1), 0, 0.23), "Torso": ((0, 0, 1), 0, 0.15), "Pelvis": ((1, 0, 0), 0.06, 0.09)}


def B(v):
    return Vector((v[0], -v[2], v[1]))


def frame(part, side):
    origin, z = POSE[part]
    origin, z = Vector(origin), Vector(z).normalized()
    origin.x *= side
    x = Vector((1, 0, 0))
    y = z.cross(x)
    m = Matrix.Identity(4)
    # Godot basis, conjugated into Blender axes.
    g = Matrix(((x.x, y.x, z.x), (x.y, y.y, z.y), (x.z, y.z, z.z)))
    c = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))
    m = (c @ g @ c.transposed()).to_4x4()
    m.translation = B(origin)
    return m


def loops_of(bm):
    edges = {e for e in bm.edges if e.is_boundary}
    found = []
    while edges:
        edge = edges.pop()
        start, at = edge.verts
        ring = [start, at]
        while True:
            step = next((e for e in at.link_edges if e in edges), None)
            if step is None:
                break
            edges.discard(step)
            at = step.other_vert(at)
            if at == ring[0]:
                break
            ring.append(at)
        found.append(ring)
    return found


def puv_of(bm):
    return bm.loops.layers.uv.active


def base_of(name):
    return name.rsplit("_", 1)[0]


def skull_fit(part, most):
    """Moves and enlarges a head so that its skull, not its ears, lies around the head body's ball."""
    centre, radius = B(POSE["Head"][0]), SOLID["Head"][2]
    main = islands(part)[0]
    verts = list({v for f in main for v in f.verts})
    number = {v: i for i, v in enumerate(verts)}
    tree = BVHTree.FromPolygons([v.co.copy() for v in verts], [[number[v] for v in f.verts] for f in main])
    base = min(v.co.z for v in verts)
    foot = Vector((0, 0, base))
    rays = [Vector((math.cos(a) * math.sqrt(1 - h * h), math.sin(a) * math.sqrt(1 - h * h), h))
            for h in (-0.5, -0.2, 0.1, 0.4, 0.65, 0.85, 0.97) for a in [i * math.tau / 14 for i in range(14)]]
    best = None
    for size in [1.0 + 0.05 * i for i in range(11) if 1.0 + 0.05 * i <= most + 1e-6]:
        for ahead in [0.02 * i for i in range(-3, 7)]:
            lack = 0.0
            start = foot + (centre - Vector((0, ahead, 0)) - foot) / size
            for ray in rays:
                hit = tree.ray_cast(start, ray)[0]
                reach = (hit - start).length * size if hit else 0.0
                lack += max(0.0, radius * 1.03 - reach) ** 2 + 0.15 * max(0.0, reach - radius * 1.25) ** 2
            score = lack / len(rays) + 0.0008 * (size - 1.0) + 0.002 * abs(ahead)
            if best is None or score < best[0]:
                best = (score, size, ahead)
    _, size, ahead = best
    for v in part.verts:
        v.co = foot + (v.co - foot) * size + Vector((0, ahead * min(1.0, (v.co.z - base) / 0.12), 0))
    print("   head x%.2f, %+.2f m ahead" % (size, ahead))
    return ahead


def hold(part, centre, axis, half, radius, loose=False):
    """Pushes the surface out until the physics shape lies inside; loose pieces (eyes, nose) ride along."""
    want = radius * 1.03 + 0.002

    def push(p):
        rel = p - centre
        core = axis * max(-half, min(half, rel.dot(axis)))
        rel = rel - core
        return rel.normalized() * max(0.0, want - rel.length) if rel.length > 1e-4 else Vector()

    # Wide flat faces would cut through the shape between their corners.
    inner = part.verts.layers.int.get("inner")
    ball = half == 0
    for _ in range(2 if ball else 0):
        wide = [e for e in part.edges
                if e.calc_length() > radius * 0.75 and not any(v[inner] for v in e.verts)
                and push((e.verts[0].co + e.verts[1].co) / 2).length > 0.002]
        if not wide:
            break
        bmesh.ops.subdivide_edges(part, edges=wide, cuts=1, use_grid_fill=False)
    bmesh.ops.triangulate(part, faces=[f for f in part.faces if len(f.verts) > 3])
    groups = islands(part)
    main = list({v for f in groups[0] for v in f.verts})
    number = {v: i for i, v in enumerate(main)}
    before = BVHTree.FromPolygons([v.co.copy() for v in main], [[number[v] for v in f.verts] for f in groups[0]])
    if not loose:
        main = list(part.verts)
    for group in groups[1:] if loose else []:
        verts = {v for f in group for v in f.verts}
        middle = sum((v.co for v in verts), Vector()) / len(verts)
        near = before.find_nearest(middle)[0]
        move = push(near) if near else Vector()
        for v in verts:
            v.co += move
    # Domes of neck and waist stay where they are, inside the body.
    own = {v for v in main if not v[inner]}
    if loose:  # folds under the outer surface (the bear's neck) stay under it
        lids = BVHTree.FromBMesh(part)
        own = {v for v in own if (v.co - centre).length < 1e-4 or (v.co - centre).length > want
               or lids.ray_cast(v.co + (v.co - centre).normalized() * 0.004, (v.co - centre).normalized(), 0.2)[0] is None}
    for v in own:
        v.co += push(v.co)
    # Faces that still cut through the shape between their corners move out whole.
    faces = [f for f in part.faces if all(v in own for v in f.verts)]
    for _ in range(40 if ball else 0):
        moves = {}
        for f in faces:
            near = min((geometry.closest_point_on_tri(centre + axis * half * t, *[v.co for v in f.verts])
                        - (centre + axis * half * t) for t in (-1.0, -0.5, 0.0, 0.5, 1.0)), key=lambda r: r.length)
            lack = radius * 1.01 - near.length
            if lack > 1e-4 and near.length > 1e-4:
                for v in f.verts:
                    move = near.normalized() * lack
                    if v not in moves or moves[v].length < move.length:
                        moves[v] = move
        if not moves:
            break
        for v, move in moves.items():
            v.co += move * 0.7


def cap(bm, uv, tallest, hip_most, fur, head=False, plain=False, body=False, elbow=None, ball=(), even=False):
    """Closes every hole with a dome that bulges away from the mesh. The hole at `elbow` gets a ball that
    fills the bent joint on the lower arm, and a flat cap inside that ball on the upper arm."""
    for ring in loops_of(bm):
        most = tallest
        known = set(bm.verts)
        inner_mark = bm.verts.layers.int["inner"]
        if len(ring) < 3:
            continue
        centre = sum((v.co for v in ring), Vector()) / len(ring)
        normal = Vector()
        for i, v in enumerate(ring):
            normal += (v.co - centre).cross(ring[(i + 1) % len(ring)].co - centre)
        if normal.length < 1e-9:
            continue
        normal.normalize()
        inside = sum((f.calc_center_median() for v in ring for f in v.link_faces), Vector()) / sum(len(v.link_faces) for v in ring)
        if (inside - centre).dot(normal) > 0:
            normal.negate()
        radius = sum((v.co - centre).length for v in ring) / len(ring)
        uvs = {v: next(l[uv].uv.copy() for l in v.link_loops) for v in ring}
        # The colour beside each edge of the hole, carried on over the cut.
        beside = []
        for i, v in enumerate(ring):
            edge = bm.edges.get((v, ring[(i + 1) % len(ring)]))
            beside.append(fur.shade(bm, edge.link_faces[0] if edge and edge.link_faces else v.link_faces[0]))
        if even:  # one colour, the usual one along the cut
            usual = np.median(beside, axis=0)
            best = min(range(len(ring)), key=lambda i: np.linalg.norm(beside[i] - usual))
            uvs, beside = dict.fromkeys(ring, uvs[ring[best]]), [beside[best]] * len(ring)
        made = [[] for _ in ring]
        if normal.z < -0.8 and centre.z < 0.3:  # under the belly: fur, not the belly patch or the seam
            best = max(range(len(ring)), key=lambda i: abs(ring[i].co.x) - ring[i].co.y)
            uvs = dict.fromkeys(ring, uvs[ring[best]])
            beside = [beside[best]] * len(ring)
        if body and abs(normal.x) > 0.5 and centre.z > 0.3:
            most = min(most, 0.02)  # where the arms were: nearly flat, the arm's own ball covers it
        waist = abs(normal.z) > 0.8 and 0.3 < centre.z < 0.45
        if waist:
            most = min(most, 0.03)  # belly and chest are drawn nearly as one, so a tall dome only pokes out
        rise = min(radius * 0.75, hip_most if normal.z < -0.8 and centre.z < 0.3 else most)
        if abs(normal.z) > 0.8 and centre.z > 0.3:
            # Waist and neck: a short straight wall, so a small tilt shows the same surface, not the dome.
            wall = [bm.verts.new(centre + (v.co - centre) * (0.84 if waist else 0.93) + normal * 0.02) for v in ring]
            for i, v in enumerate(ring):
                j = (i + 1) % len(ring)
                face = bm.faces.new((v, ring[j], wall[j], wall[i]))
                face.smooth = True
                for loop in face.loops:  # one colour: the next vertex may lie on another island of the atlas
                    loop[uv].uv = uvs[v]
                made[i].append(face)
            uvs = {w: uvs[v] for w, v in zip(wall, ring)}
            ring = wall
            centre = centre + normal * 0.02
        joint = elbow is not None and (centre - elbow).length < 0.06
        if joint and ball:
            radius = max(abs(v.co.y - centre.y) for v in ring)
            last = ring
            for turn in ball:
                out, up = math.cos(math.radians(turn)), math.sin(math.radians(turn))
                above = [bm.verts.new(centre + (v.co - centre) * out + normal * radius * up) for v in ring]
                for i in range(len(ring)):
                    j = (i + 1) % len(ring)
                    made[i].append(bm.faces.new((last[i], last[j], above[j], above[i])))
                last = above
            pole = bm.verts.new(centre + normal * radius)
            for i in range(len(ring)):
                made[i].append(bm.faces.new((last[i], last[(i + 1) % len(ring)], pole)))
            for faces, colour in zip(made, beside):
                for f in faces:
                    f.smooth = True
                fur.cover(bm, faces, colour)
            continue
        if joint:
            rise = 0.004  # or its tip would come out of the ball
        flat = rise < 0.035 or plain or joint
        inner = ring if flat else [bm.verts.new(centre + (v.co - centre) * 0.72 + normal * rise * 0.69) for v in ring]
        pole = bm.verts.new(centre + normal * rise)
        for i, v in enumerate(ring):
            j = (i + 1) % len(ring)
            for verts in ((inner[i], inner[j], pole),) if flat else ((v, ring[j], inner[j], inner[i]), (inner[i], inner[j], pole)):
                try:
                    face = bm.faces.new(verts)
                except ValueError:
                    continue
                face.smooth = True
                # One flat fur colour per face: neighbours may sit on different islands of the atlas.
                for corner, loop in enumerate(face.loops):
                    loop[uv].uv = uvs[v] + Vector(((corner & 1) * 0.002, (corner >> 1) * 0.002))
                made[i].append(face)
            edge = bm.edges.get((v, ring[j]))
            if edge is not None and not even:
                edge.smooth = False  # keeps the outer shading free of the hidden dome
        for faces, colour in zip(made, beside):
            fur.cover(bm, faces, colour)
        if head or (abs(normal.z) > 0.8 and centre.z > 0.3):
            for v in bm.verts:
                if v not in known:
                    v[inner_mark] = 1


def islands(bm):
    left, out = set(bm.faces), []
    while left:
        stack, part = [left.pop()], []
        while stack:
            face = stack.pop()
            part.append(face)
            for edge in face.edges:
                for other in edge.link_faces:
                    if other in left:
                        left.discard(other)
                        stack.append(other)
        out.append(part)
    return sorted(out, key=len, reverse=True)


def round_out(bm):
    """Splits every triangle in four; the new points lie on the curve that the normals describe (PN triangles),
    so a coarse ball becomes a round one. The old points, the texture and the bone weights stay."""
    bm.normal_update()
    old = {v: v.normal.copy() for v in bm.verts}
    bmesh.ops.subdivide_edges(bm, edges=list(bm.edges), cuts=1, use_grid_fill=True)
    moves = {}
    for v in bm.verts:
        if v in old:
            continue
        ends = [e.other_vert(v) for e in v.link_edges if e.other_vert(v) in old]
        if len(ends) != 2:
            continue
        a, b = ends
        along = b.co - a.co
        out = -(old[a] * along.dot(old[a]) - old[b] * along.dot(old[b])) / 8
        most = along.length * 0.16
        moves[v] = out if out.length <= most else out.normalized() * most
    for v, move in moves.items():
        v.co += move
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 3])


def colour_only(mat):
    """Drops the normal and roughness pictures: the characters' shader reads the colour alone, and in the
    finer versions the unused ones would only fill the phone's memory."""
    tree = mat.node_tree
    shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    for link in [l for l in tree.links if l.to_node == shader and l.to_socket.name in ("Normal", "Roughness", "Metallic")]:
        tree.links.remove(link)
    shader.inputs["Roughness"].default_value = 0.9
    shader.inputs["Metallic"].default_value = 0.0


def load(path, cfg):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    mesh = max((o for o in bpy.data.objects if o.type == "MESH"), key=lambda o: len(o.data.polygons))
    bones = {b.name: (rig.matrix_world @ b.head_local, rig.matrix_world @ b.tail_local) for b in rig.data.bones}
    world = mesh.matrix_world.copy()
    mesh.modifiers.clear()
    mesh.parent = None
    mesh.matrix_world = Matrix.Identity(4)
    mesh.data.transform(world)
    for other in [o for o in bpy.data.objects if o != mesh]:
        bpy.data.objects.remove(other)
    bpy.context.view_layer.objects.active = mesh
    bm = bmesh.new()
    bm.from_mesh(mesh.data)
    # Clear covers over the painted eyes: the game draws each character with one opaque material.
    covers = [i for i, m in enumerate(mesh.data.materials) if i and not any(n.type == "TEX_IMAGE" for n in m.node_tree.nodes)]
    bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index in covers], context="FACES")
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    for _ in range(cfg["rounding"]):
        round_out(bm)
    count = len(bm.faces)
    bm.to_mesh(mesh.data)
    bm.free()
    if count > cfg["source_tris"]:
        reduce_to(mesh, cfg["source_tris"], cfg["loose_share"])
    if cfg["paint"]:
        for node in mesh.data.materials[0].node_tree.nodes:
            if node.type == "TEX_IMAGE" and any(l.to_socket.name == "Base Color" for l in node.outputs["Color"].links):
                label = node.image.name
                node.image.name += "_old"
                node.image = bpy.data.images.load(cfg["paint"])
                node.image.name = label
    if cfg["tier"]:
        colour_only(mesh.data.materials[0])
    return mesh, bones


def load_segments(path, cfg):
    """Joins the segments into one mesh on one texture. Every vertex keeps its segment as a vertex group."""
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    found = {cfg["segments"][o.name]: o for o in bpy.data.objects if o.type == "MESH" and o.name in cfg["segments"]}
    if len(found) != len(cfg["segments"]):
        raise SystemExit("segments not found: %s" % (set(cfg["segments"].values()) - set(found)))
    ys = [(found["Body"].matrix_world @ v.co).y for v in found["Body"].data.vertices]
    place = Matrix.Rotation(math.pi, 4, "Z") @ Matrix.Scale(cfg["scale"], 4) @ Matrix.Translation((0, -(min(ys) + max(ys)) / 2, 0))
    # The two big textures take the upper half of the atlas, the small ones a quarter of the width each.
    size = cfg["atlas"]
    slots = {"Head": (0, 2, 2), "Body": (2, 2, 2), "Arm_L": (0, 1, 1), "Arm_R": (1, 1, 1), "Foot_L": (2, 1, 1), "Foot_R": (3, 1, 1), "Tail": (0, 0, 1)}
    atlas = np.zeros((size, size, 4), dtype=np.float32)
    atlas[:, :, 3] = 1.0
    shares = {n: cfg["shares"][n.split("_")[0]] for n in found}
    for name, obj in found.items():
        image = next(n.image for n in obj.data.materials[0].node_tree.nodes if n.type == "TEX_IMAGE")
        w, h = image.size
        pixels = np.array(image.pixels[:], dtype=np.float32).reshape(h, w, 4)[:, :, :3]
        col, row, wide = slots[name]
        cell = size // 4 * wide
        world = obj.matrix_world.copy()
        obj.parent = None
        obj.matrix_world = Matrix.Identity(4)
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        bm.transform(place @ world)
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        bmesh.ops.triangulate(bm, faces=bm.faces)
        uv = puv_of(bm)
        fur = Fur(image, bm)
        for ring in loops_of(bm):
            # Where the segments met: closed before the reduction, so these hidden places take few triangles.
            for _ in range(12):  # the segments were torn apart along the triangles
                spot = [(ring[i - 1].co + ring[(i + 1) % len(ring)].co) / 2 for i in range(len(ring))]
                for v, to in zip(ring, spot):
                    v.co = v.co.lerp(to, 0.5)
            pole = bm.verts.new(sum((v.co for v in ring), Vector()) / len(ring))
            if len(ring) > 12 and name == "Body" and pole.co.z > max(v.co.z for v in bm.verts) - 0.12 and abs(pole.co.x) < 0.05:
                pole.co.z += 0.09  # a neck inside the head: no gap when the character looks up
            rim = set(ring)
            spots = []
            for v in ring:
                # The paint along a seam is dark: the colour comes from a few steps further out.
                at, seen = v, set(rim)
                for _ in range(4):
                    steps = [e.other_vert(at) for e in at.link_edges if e.other_vert(at) not in seen]
                    if not steps:
                        break
                    at = max(steps, key=lambda c: min((c.co - o.co).length for o in ring))
                    seen.add(at)
                spots.append(next(l[uv].uv.copy() for l in at.link_loops))
            # One colour for the whole hole, the usual one around it.
            shades = [pixels[int(p.y % 1.0 * h) % h, int(p.x % 1.0 * w) % w] for p in spots]
            usual = np.median(shades, axis=0)
            spot = spots[min(range(len(spots)), key=lambda i: np.linalg.norm(shades[i] - usual))]
            lid = []
            for i, v in enumerate(ring):
                try:
                    lid.append(bm.faces.new((v, ring[(i + 1) % len(ring)], pole)))
                except ValueError:
                    continue
                for l in lid[-1].loops:
                    l[uv].uv = spot
            fur.cover(bm, lid, usual)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(obj.data)
        bm.free()
        fur.finish(obj.data)
        whole = obj.copy()
        whole.data = obj.data.copy()
        bpy.context.scene.collection.objects.link(whole)
        decimate(obj, cfg["source_tris"] * shares[name] / sum(shares.values()) / len(obj.data.polygons))
        baked = repaint(whole, obj, image, cell)
        atlas[row * size // 4:row * size // 4 + cell, col * size // 4:col * size // 4 + cell, :3] = baked
        for spot in obj.data.uv_layers.active.data:
            spot.uv = ((col + spot.uv.x * wide) / 4, (row + spot.uv.y * wide) / 4)
        obj.vertex_groups.new(name=name).add(range(len(obj.data.vertices)), 1.0, "REPLACE")
    label = path.rsplit("/", 1)[-1].removesuffix(".glb") + "_basecolor"
    image = bpy.data.images.new(label, size, size)
    image.pixels = atlas.ravel()
    image.pack()
    mat = bpy.data.materials.new(label.removesuffix("_basecolor"))
    mat.use_nodes = True
    tree = mat.node_tree
    shader = next(n for n in tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Roughness"].default_value = 0.9
    paint = tree.nodes.new("ShaderNodeTexImage")
    paint.image = image
    tree.links.new(paint.outputs["Color"], shader.inputs["Base Color"])
    mesh = found["Body"]
    bpy.ops.object.select_all(action="DESELECT")
    for obj in found.values():
        obj.data.materials.clear()
        obj.data.materials.append(mat)
        obj.select_set(True)
    bpy.context.view_layer.objects.active = mesh
    bpy.ops.object.join()
    for other in [o for o in bpy.data.objects if o != mesh]:
        bpy.data.objects.remove(other)
    return mesh


def repaint(whole, light, image, size):
    """New texture coordinates for the reduced mesh, painted from the full one: a reduction drags the old
    ones across the seams of the texture, which tears eyes and stripes."""
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 1
    bpy.ops.object.select_all(action="DESELECT")
    light.select_set(True)
    bpy.context.view_layer.objects.active = light
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")
    out = bpy.data.images.new("baked", size, size)
    for obj, source in ((whole, image), (light, out)):
        mat = bpy.data.materials.new("paint")
        mat.use_nodes = True
        tree = mat.node_tree
        tree.nodes.clear()
        paint = tree.nodes.new("ShaderNodeTexImage")
        paint.image = source
        tree.nodes.active = paint
        if obj is whole:
            glow, end = tree.nodes.new("ShaderNodeEmission"), tree.nodes.new("ShaderNodeOutputMaterial")
            tree.links.new(paint.outputs["Color"], glow.inputs["Color"])
            tree.links.new(glow.outputs["Emission"], end.inputs["Surface"])
        obj.data.materials.clear()
        obj.data.materials.append(mat)
    whole.select_set(True)
    bpy.ops.object.bake(type="EMIT", use_selected_to_active=True, cage_extrusion=0.03, max_ray_distance=0.08, margin=8)
    bpy.data.objects.remove(whole)
    return np.array(out.pixels[:], dtype=np.float32).reshape(size, size, 4)[:, :, :3]


def segment_arms(bm, inside):
    """Shoulder end, elbow and tip on the axis of each arm segment."""
    arms = {}
    for side, name in ((-1, "Arm_L"), (1, "Arm_R")):
        spots = sorted((v.co.copy() for v in bm.verts if inside(v, name)), key=lambda c: c.x * side)
        near, far = spots[0].x, spots[-1].x
        ends = []
        for low, high in ((0.2, 0.4), (0.7, 0.9)):
            some = [c for c in spots if low <= (c.x - near) / (far - near) <= high]
            ends.append(Vector([(min(c[i] for c in some) + max(c[i] for c in some)) / 2 for i in range(3)]))
        along = (ends[1] - ends[0]) / (ends[1].x - ends[0].x)
        arms[side] = (ends[0] + along * (near - ends[0].x), ends[0] + along * (far - ends[0].x))
    return arms


def reduce_to(obj, target, loose_share):
    """Down to `target` faces. The loose pieces of a face (eyes, nose, stripes) keep `loose_share` of theirs
    and the rest comes off the body; without a share all are treated alike."""
    if loose_share is None:
        return decimate(obj, target / len(obj.data.polygons))
    total = len(obj.data.polygons)
    main, loose = split_loose(obj)
    faces = sum(1 for p in obj.data.polygons if p.vertices[0] in loose)
    decimate(obj, (total - faces * (1.0 - loose_share)) / total, loose)
    main, loose = split_loose(obj)
    decimate(obj, target / len(obj.data.polygons), main)


def split_loose(obj):
    """Vertices of the largest piece, and of all others."""
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    main = {v.index for f in islands(bm)[0] for v in f.verts}
    loose = {v.index for v in bm.verts} - main
    bm.free()
    return main, loose


def decimate(obj, ratio, only=None):
    mod = obj.modifiers.new("less", "DECIMATE")
    mod.ratio = min(1.0, ratio)
    if only is not None:
        group = obj.vertex_groups.new(name="less")
        group.add(list(only), 1.0, "REPLACE")
        mod.vertex_group = group.name
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)


class Fur:
    """Covers new faces (legs, joint balls, cuts) with real fur from a clean spot of the model's own texture."""
    BLOCK = 8

    def __init__(self, image, bm):
        w, h = image.size
        self.w, self.h = w, h
        pixels = np.array(image.pixels[:], dtype=np.float32).reshape(h, w, image.channels)[:, :, :3]
        b = self.BLOCK
        self.blocks = pixels[:h // b * b, :w // b * b].reshape(h // b, b, w // b, b, 3).mean(axis=(1, 3))
        uv = puv_of(bm)
        rates = []
        for f in bm.faces:
            a, c, d = (l[uv].uv for l in f.loops[:3])
            area = abs((c - a).cross(d - a)) / 2
            if f.calc_area() > 1e-6 and area > 1e-9:
                rates.append((math.sqrt(area / f.calc_area()), f.calc_area()))
        rates.sort()
        half, run = sum(r[1] for r in rates) / 2, 0.0
        for rate, area in rates:
            run += area
            if run >= half:
                self.rate = rate  # texture units per metre on most of the body
                break
        self.spots = []

    def shade(self, part, face):
        """Mean colour under a face."""
        uv = puv_of(part)
        at = [l[uv].uv.copy() for l in face.loops]
        mid = sum(at, Vector((0, 0))) / len(at)
        rows, cols = self.blocks.shape[:2]
        found = [self.blocks[int(p.y % 1.0 * rows) % rows, int(p.x % 1.0 * cols) % cols] for p in [mid] + [mid.lerp(q, 0.5) for q in at]]
        return np.mean(found, axis=0)

    def spot(self, colour):
        """(centre u, centre v, half width) of the best clean square of that colour, or None."""
        for known, where in self.spots:
            if np.linalg.norm(known - colour) < 0.07:
                return where
        off = np.linalg.norm(self.blocks - colour, axis=2)
        best = None
        # Large and even first; realistic fur is streaky, so a rougher spot will do after that.
        for size, most, usual in [(n, 0.16, 0.09) for n in (20, 16, 12, 9, 7)] + [(n, 0.26, 0.14) for n in (12, 9, 7, 5, 4, 3)]:
            view = np.lib.stride_tricks.sliding_window_view(off, (size, size))
            worst, mean = view.max(axis=(2, 3)), view.mean(axis=(2, 3))
            score = np.where(worst < most, mean, 9.0)
            y, x = np.unravel_index(score.argmin(), score.shape)
            if score[y, x] < usual:
                b = self.BLOCK
                best = ((x + size / 2) * b / self.w, (y + size / 2) * b / self.h, (size / 2 * b - 2) / self.w)
                break
        self.spots.append((colour, best))
        return best

    def cover(self, part, faces, colour):
        """Marks the faces; finish() lays the fur on once the mesh has its final shape."""
        where = self.spot(colour)
        if where is not None:
            for f in faces:
                f.material_index = 1 + next(i for i, known in enumerate(self.spots) if known[1] is where)

    def finish(self, data):
        bm = bmesh.new()
        bm.from_mesh(data)
        uv = puv_of(bm)
        for f in bm.faces:
            if f.material_index == 0:
                continue
            u, v, half = self.spots[f.material_index - 1][1]
            f.material_index = 0
            f.normal_update()
            n = [abs(c) for c in f.normal]
            a, b = ((1, 2), (0, 2), (0, 1))[n.index(max(n))]
            at = [(l.vert.co[a] * self.rate, l.vert.co[b] * self.rate) for l in f.loops]
            low = [min(p[k] for p in at) for k in (0, 1)]
            wide = [max(p[k] for p in at) - low[k] for k in (0, 1)]
            fit = min(1.0, 2 * half / max(*wide, 1e-6))
            # Every face lies whole inside the clean square, at the scale of the body's own fur.
            room = [2 * half - w * fit for w in wide]
            start = [low[k] % room[k] if room[k] > 1e-6 else 0.0 for k in (0, 1)]
            for l, p in zip(f.loops, at):
                l[uv].uv = (u - half + start[0] + (p[0] - low[0]) * fit, v - half + start[1] + (p[1] - low[1]) * fit)
        bm.to_mesh(data)
        bm.free()


def one_colour(part, fur, height):
    """Faces of a foot above `height` that differ from the foot's own colour get its fur."""
    shade = {f: fur.shade(part, f) for f in part.faces}
    front = [f for f in part.faces if f.calc_center_median().z < height]
    own = min(front, key=lambda f: sum(np.linalg.norm(shade[f] - shade[g]) * g.calc_area() for g in front))
    fur.cover(part, [f for f in part.faces if f.calc_center_median().z > height and np.linalg.norm(shade[f] - shade[own]) > 0.08], shade[own])


def bone(bones, *names):
    return next(bones[n] for n in names if n in bones)


def build(source, target, cfg):
    mesh, bones = (load_segments(source, cfg), {}) if cfg["segments"] else load(source, cfg)
    names = [g.name for g in mesh.vertex_groups]
    arm_names = {-1: ("UpperArm_L", "LowerArm_L", "Hand_L", "Arm_L"), 1: ("UpperArm_R", "LowerArm_R", "Hand_R", "Arm_R")}
    bm = bmesh.new()
    bm.from_mesh(mesh.data)
    deform, uv = bm.verts.layers.deform.verify(), bm.loops.layers.uv.verify()
    mat = mesh.data.materials[0]
    links = [l for l in mat.node_tree.links if l.to_socket.name == "Base Color" and l.from_node.type == "TEX_IMAGE"]
    fur = Fur(links[0].from_node.image if links else next(n.image for n in mat.node_tree.nodes if n.type == "TEX_IMAGE"), bm)

    def weight(v, wanted):
        return sum(w for g, w in v[deform].items() if names[g] in wanted)

    arms = {}
    for side, (start, tip) in segment_arms(bm, lambda v, name: weight(v, (name,)) > 0.5).items() if cfg["segments"] else ():
        arms[side] = (start, start.lerp(tip, cfg["upper_arm"] / (cfg["upper_arm"] + cfg["lower_arm"])), tip)
    for side in () if cfg["segments"] else (-1, 1):
        start, hint = bone(bones, *[n for n in arm_names[side] if n != ("LowerArm_L" if side < 0 else "LowerArm_R")])
        near = [v.co for v in bm.verts if weight(v, arm_names[side]) > 0.5]
        tip = max(near, key=lambda c: (c - start).length)
        along = (tip - start)
        elbow = start + along * cfg["upper_arm"] / (cfg["upper_arm"] + cfg["lower_arm"])
        arms[side] = (start, elbow, tip)

    neck = cfg["neck"] if cfg["neck"] else bone(bones, "Head")[0].z

    def cut(faces, point, normal):
        faces = [f for f in faces if f.is_valid]
        geom = list({v for f in faces for v in f.verts}) + list({e for f in faces for e in f.edges}) + faces
        bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=point, plane_no=normal)

    body = islands(bm)[0]
    tag = bm.faces.layers.int.new("loose")
    for group in [] if cfg["segments"] else islands(bm)[1:]:
        for f in group:
            f[tag] = 1
    planes = {}
    for side, (start, elbow, tip) in arms.items():
        zone = [f for f in bm.faces if not f[tag] and any(weight(v, arm_names[side]) > 0.02 for v in f.verts)]
        first = (tip - start).normalized()
        planes[side] = (start + first * cfg["shoulder"], first, elbow, first)
        cut(zone, planes[side][0], first)
        zone = [f for f in bm.faces if not f[tag] and any(weight(v, arm_names[side]) > 0.02 for v in f.verts)]
        cut(zone, start + first * cfg["arm_from"], first)
        zone = [f for f in bm.faces if not f[tag] and any(weight(v, arm_names[side]) > 0.02 for v in f.verts)]
        cut(zone, planes[side][2], planes[side][3])
    for height in (neck, cfg["waist"], cfg["hip"], cfg["leg_split"] or cfg["hip"]):
        zone = [f for f in bm.faces if not f[tag] and not any(
            weight(v, arm_names[s]) > 0.4 and (v.co - planes[s][0]).dot(planes[s][1]) > 1e-4 for s in arms for v in f.verts)]
        if cfg["segments"]:
            wanted = ("Foot_L", "Foot_R") if height == cfg["hip"] else ("Body",) if height != neck else ()
            zone = [f for f in zone if weight(f.verts[0], wanted) > 0.5]
        cut(zone, Vector((0, 0, height)), Vector((0, 0, 1)))

    slopes = {}
    if cfg["crotch"]:
        x, z = cfg["crotch"]
        for side in arms:
            slopes[side] = (Vector((x * side, 0, z)), Vector((side, 0, -1.2)).normalized())
            cut([f for f in bm.faces if not f[tag] and f.calc_center_median().z < cfg["hip"]], *slopes[side])

    def label(centre, faces):
        verts = {v for f in faces for v in f.verts}
        if cfg["segments"]:
            own = names[max(next(iter(verts))[deform].items(), key=lambda pair: pair[1])[0]]
            if own in ("Head", "Tail"):
                return "Head" if own == "Head" else "Pelvis"
            if own.startswith("Foot"):
                return own if centre.z < cfg["hip"] else "Shank"
            if own == "Body":
                return "Torso" if centre.z > cfg["waist"] else "Pelvis" if centre.z > (cfg["leg_split"] or cfg["hip"]) else "Shank"
        for side in arms:
            if sum(weight(v, arm_names[side]) for v in verts) / len(verts) > 0.2 and (centre - planes[side][0]).dot(planes[side][1]) > 0:
                tail = "_L" if side < 0 else "_R"
                if (centre - arms[side][0]).dot(planes[side][1]) < cfg["arm_from"]:
                    return "Cuff" + tail  # between the body's cut and the arm's
                return ("LowerArm" if (centre - planes[side][2]).dot(planes[side][3]) > 0 else "UpperArm") + tail
        if centre.z > neck:
            return "Head"
        if centre.z < cfg["hip"] and centre.y > cfg["tail_y"]:
            at, out = slopes.get(-1 if centre.x < 0 else 1, (centre, centre))
            if (centre - at).dot(out) < 0:
                return "Shank"
            return "Foot_L" if centre.x < 0 else "Foot_R"
        if cfg["leg_split"] and cfg["hip"] < centre.z < cfg["leg_split"] and centre.y > cfg["tail_y"]:
            return "Shank"  # modelled legs that would hang stiffly from the body; the leg parts replace them
        return "Torso" if centre.z > cfg["waist"] else "Pelvis"

    groups = {}
    for group in islands(bm):
        if group[0][tag]:
            centre = sum((f.calc_center_median() for f in group), Vector()) / len(group)
            groups.setdefault(label(centre, group), []).extend(group)
        else:
            for f in group:
                groups.setdefault(label(f.calc_center_median(), [f]), []).append(f)

    groups.pop("Shank", None)
    for tail in ("_L", "_R"):
        groups.pop("Cuff" + tail, None)
    pieces = {}
    for name, faces in groups.items():
        part = bmesh.new()
        puv = part.loops.layers.uv.new("UVMap")
        part.verts.layers.int.new("inner")
        part.verts.layers.int.new("tail")
        copies = {}
        for f in faces:
            verts = [copies.setdefault(v, None) or copies.__setitem__(v, part.verts.new(v.co)) or copies[v] for v in f.verts]
            try:
                new = part.faces.new(verts)
            except ValueError:
                continue
            new.smooth = True
            if cfg["segments"] and weight(f.verts[0], ("Tail",)) > 0.5:
                for v in new.verts:
                    v[part.verts.layers.int["tail"]] = 1
            for a, b in zip(new.loops, f.loops):
                a[puv].uv = b[uv].uv
        # Crumbs left by the cut (a few faces on the wrong side) would each get their own dome.
        for crumb in islands(part)[1:]:
            if len(crumb) < 6 and any(e.is_boundary for f in crumb for e in f.edges):
                bmesh.ops.delete(part, geom=crumb, context="FACES")
        cap(part, puv, cfg["cap_rise"], cfg["hip_rise"], fur, name == "Head", (base_of(name) == "Foot" and not cfg["segments"]) or (cfg["plain_arms"] and "Arm" in name), name in ("Torso", "Pelvis"),
            planes[-1 if name.endswith("_L") else 1][2] if "Arm" in name else None, cfg["ball"] if base_of(name) == "LowerArm" else (),
            bool(cfg["segments"]) and base_of(name) == "Foot")
        if name == "Torso":
            # The arm holes tear along the coarse faces; smooth the torn edge and its cap into a shoulder.
            for _ in range(cfg["shoulder_smooth"] * cfg["smoothing"]):
                for v, to in [(v, sum((e.other_vert(v).co for e in v.link_edges), Vector()) / len(v.link_edges))
                              for v in part.verts if v.link_edges and cfg["waist"] + 0.02 < v.co.z < neck - 0.01
                              and any((v.co - arms[s][0]).length < 0.2 and v.co.x * s > 0.1 for s in arms)]:
                    v.co = v.co.lerp(to, 0.5)
        pieces[name] = part

    # The short legs of the toys have no geometry of their own: fur capsules from the belly patch.
    pelvis = [f for f in groups.get("Pelvis", []) if f.is_valid]
    for side, tail in ((-1, "_L"), (1, "_R")):
        hip = B((0.3, 0.25, 0.1))  # one side for both: the arms' shade differs from left to right
        patch = min(pelvis, key=lambda f: (f.calc_center_median() - hip).length)
        uv_at = sum((l[uv].uv for l in patch.loops), Vector((0, 0))) / len(patch.loops)
        coat = fur.shade(bm, patch)
        for name, length in (("UpperLeg", 0.05), ("LowerLeg", 0.06)):
            part = bmesh.new()
            puv = part.loops.layers.uv.new("UVMap")
            r = cfg["leg_radius"] * (0.82 if name == "UpperLeg" else 0.96)
            bmesh.ops.create_uvsphere(part, u_segments=cfg["round"], v_segments=cfg["round"] - 2, radius=r)
            place = frame(name, side)
            for v in part.verts:
                v.co.z += math.copysign(length, v.co.z) if abs(v.co.z) > 1e-5 else 0.0
                v.co.z = max(v.co.z, -cfg["leg_low"])  # not into the floor
                v.co = place.translation + v.co
            for f in part.faces:
                f.smooth = True
                for l in f.loops:
                    spot = l.vert.co - place.translation
                    l[puv].uv = uv_at + Vector((spot.x, spot.z)) * 0.08
            fur.cover(part, part.faces, coat)
            pieces[name + tail] = part
    # How much narrower than modelled each arm is at the elbow: sideways, front to back.
    slender = {}
    for side, (start, elbow, tip) in arms.items():
        down = (tip - start).normalized()
        front = B((0, 0, -1))
        front = (front - down * front.dot(down)).normalized()
        across = front.cross(-down).normalized()
        ring = [v.co - elbow for v in pieces["LowerArm" + ("_L" if side < 0 else "_R")].verts if abs((v.co - elbow).dot(down)) < 0.002]
        girth = [cfg["arm_width"] * max(abs(r.dot(way)) for r in ring) for way in (across, front)]
        slender[side] = [min(1.0, cfg["elbow_girth"] / g) * own for g, own in zip(girth, cfg["forearm"])]
    for name, part in pieces.items():
        base, side = name.rsplit("_", 1)[0], (-1 if name.endswith("_L") else 1)
        place = frame(base, side if "_" in name else 0)
        if base in ("UpperArm", "LowerArm"):
            # Both halves keep the modelled arm's own shape, cut at the elbow, where SpazVisual bends them.
            start, _, tip = arms[side]
            down = (tip - start).normalized()
            front = B((0, 0, -1))
            front = (front - down * front.dot(down)).normalized()
            across = front.cross(-down).normalized()  # x of the body frame: y (front) cross z (up the arm)
            stretch = (cfg["upper_arm"] + cfg["lower_arm"]) / (tip - start).length
            rot = place.to_3x3()
            body_x, body_up, body_front = rot @ B((1, 0, 0)), rot @ B((0, 0, 1)), rot @ B((0, 1, 0))
            shoulder = place.translation + body_up * (0.1 if base == "UpperArm" else 0.08 + cfg["upper_arm"])
            w = cfg["arm_width"]
            bend = (arms[side][1] - start).dot(down)
            thin = slender[side]
            for v in part.verts:
                rel = v.co - start
                # The modelled arms widen into a paddle: from the shoulder down they narrow to a round elbow.
                low = rel.dot(down)
                part_way = min(1.0, max(0.0, low / bend))
                part_way = part_way * part_way * (3.0 - 2.0 * part_way)
                wide = rel.dot(across) * w * (1.0 + (thin[0] - 1.0) * part_way)
                deep = rel.dot(front) * w * (1.0 + (thin[1] - 1.0) * part_way)
                if base == "LowerArm" and low < bend:  # the elbow ball stays round
                    low = bend + (low - bend) * thin[1] * w / stretch
                    wide, deep = rel.dot(across) * w * thin[0], rel.dot(front) * w * thin[1]
                # Coarse faces reach from the arm into the back; they are drawn in to the arm's own girth.
                slim = min(1.0, cfg["arm_girth"] / max(math.hypot(wide, deep), 1e-6)) if base == "UpperArm" else 1.0
                v.co = shoulder + body_x * wide * slim - body_up * low * stretch + body_front * deep * slim
        elif base == "Foot":
            if cfg["instep"]:
                one_colour(part, fur, cfg["instep"])
            # As far apart as modelled (the foot bodies are closer together and the feet would merge).
            ys = [v.co.y for v in part.verts]
            shift = place.translation.y - (min(ys) + max(ys)) / 2 + cfg["foot_forward"]
            for v in part.verts:
                v.co = Vector((max(abs(v.co.x) * cfg["body_width"], 0.004) * side, v.co.y + shift, v.co.z))
        neck_to = cfg["neck_to"] or neck
        for v in part.verts:
            if base == "Head":
                v.co = Vector((0, v.co.y * 0.0, neck_to)) + (v.co - Vector((0, 0, neck))) * cfg["head_size"]
            elif base == "Pelvis" and v[part.verts.layers.int["tail"]]:
                v.co.y += (1.0 - cfg["body_width"]) * 0.25  # with the narrower seat, in its own shape
            elif base in ("Torso", "Pelvis"):
                if v.co.z > cfg["waist"]:
                    v.co.z = cfg["waist"] + (v.co.z - cfg["waist"]) * (neck_to - cfg["waist"]) / (neck - cfg["waist"])
                elif base == "Pelvis":
                    # Pulled up to show the legs.
                    top, low = cfg["waist"], cfg["leg_split"] or cfg["hip"]
                    if v.co.z > low:
                        v.co.z = top - (top - v.co.z) * (top - cfg["belly_bottom"]) / (top - low)
                    else:  # a hanging tail
                        v.co.z *= cfg["belly_bottom"] / low
                    if v.co.y > cfg["tail_y"]:  # a round seat instead of a skirt around the legs
                        drop = min(1.0, max(0.0, (cfg["seat"] - v.co.z) / (cfg["seat"] - cfg["belly_bottom"])))
                        v.co.x *= 1.0 - 0.3 * drop * drop
                        v.co.y *= 1.0 - 0.3 * drop * drop
                v.co.x *= cfg["body_width"]
                v.co.y *= cfg["body_width"]
    ahead = skull_fit(pieces["Head"], cfg["head_most"])
    for v in pieces["Torso"].verts:
        v.co.y += ahead * 0.6 * min(1.0, max(0.0, (v.co.z - 0.5) / 0.24))
    for name, part in pieces.items():
        base, side = name.rsplit("_", 1)[0], (-1 if name.endswith("_L") else 1)
        if base in SOLID:
            place = frame(base, side if "_" in name else 0)
            axis, half, radius = SOLID[base]
            hold(part, place.translation, place.to_3x3() @ B(axis), half, radius, loose=base == "Head")
    for part in pieces.values():
        bmesh.ops.triangulate(part, faces=part.faces)
    total = sum(len(p.faces) for p in pieces.values())
    if total > cfg["limit"]:
        # Reduced again after the cut, rims and belly patches would tear: start over from a lighter whole.
        fewer = int(cfg["source_tris"] - max(12, (total - cfg["limit"]) * (0.8 if cfg["tier"] else 0.45)))
        if fewer < 300:
            raise SystemExit("cannot get below %d triangles" % cfg["limit"])
        return build(source, target, dict(cfg, source_tris=fewer))
    print("   source tris", cfg["source_tris"], {n: len(p.faces) for n, p in pieces.items()})
    bpy.data.objects.remove(mesh)
    bm.free()
    for name, part in pieces.items():
        bmesh.ops.recalc_face_normals(part, faces=part.faces)
        data = bpy.data.meshes.new(name)
        data.materials.append(mat)
        part.to_mesh(data)
        part.free()
        obj = bpy.data.objects.new(name, data)
        bpy.context.scene.collection.objects.link(obj)
        fur.finish(data)
        base, side = name.rsplit("_", 1)[0], (-1 if name.endswith("_L") else 1)
        place = frame(base, side if "_" in name else 0)
        data.transform(place.inverted())
        obj.matrix_world = place
    open_edges = {}
    for obj in bpy.context.scene.objects:
        check = bmesh.new()
        check.from_mesh(obj.data)
        n = sum(1 for e in check.edges if e.is_boundary)
        if n:
            open_edges[obj.name] = n
        check.free()
    print("PARTS", target.rsplit("/", 1)[-1], len(pieces), "parts",
          sum(len(o.data.polygons) for o in bpy.context.scene.objects), "tris; open edges", open_edges or "none")
    bpy.ops.export_scene.gltf(filepath=target, export_format="GLB", export_yup=True, export_animations=False,
                              export_tangents=False, export_image_format="JPEG", export_jpeg_quality=90)


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:]
    name = args[1].rsplit("/", 1)[-1].removesuffix(".glb")
    tier = next((t for t in TIERS if name.endswith("_" + t)), None)
    own = json.load(open(args[2])).get(name.removesuffix("_%s" % tier), {}) if len(args) > 2 else {}
    cfg = dict(DEFAULTS)
    cfg.update({key: value for key, value in own.items() if key not in TIERS})
    if tier:
        cfg.update(TIERS[tier], tier=True)
        cfg.update(own.get(tier, {}))
        if cfg["paint"]:  # named from the folder of the settings file
            cfg["paint"] = os.path.join(os.path.dirname(os.path.abspath(args[2])), cfg["paint"])
    build(args[0], args[1], cfg)
