"""Cuts a skinned character .glb into the 13 rigid parts of docs/BLENDER_PIPELINE.md section 2.

blender -b --factory-startup --python ragdoll_parts.py -- in.glb out.glb [settings.json]

Each part is one closed mesh whose origin and axes are those of its rigid body in SpazBody, so the
game can draw it straight on that body. Joints get domes on both sides that sit inside each other.
Coordinates below are Godot's (x right, y up, -z front); B() converts to Blender.
"""
import json
import math
import sys

import bmesh
import bpy
from mathutils import Matrix, Vector

# Standing pose of the bodies, measured in game: origin and z axis; x stays sideways.
POSE = {
    "Head": ((0, 0.95, 0), (0, 0, 1)), "Torso": ((0, 0.497, 0), (0, 0, 1)),
    "Pelvis": ((0, 0.374, 0.004), (0, 0.583, 0.811)),
    "UpperArm": ((0.161, 0.504, 0.03), (0, 0.951, -0.308)), "LowerArm": ((0.153, 0.385, -0.013), (0, 0.582, 0.813)),
    "UpperLeg": ((0.095, 0.28, 0.0), (0, 1, 0)), "LowerLeg": ((0.088, 0.125, 0.0), (0, 1, 0)),
    "Foot": ((0.085, 0.085, -0.08), (0, 1, 0)),
}
DEFAULTS = {
    "neck": None, "waist": 0.36, "hip": 0.12, "shoulder": 0.02, "arm_out": 0.13, "arm_width": 0.9, "body_width": 0.86,
    # Height of the neck and size of the head after the cut; None keeps the model's own.
    "neck_to": None, "head_size": 1.0, "cap_rise": 0.09, "hip_rise": 0.035,
    "upper_arm": 0.17, "lower_arm": 0.22, "foot_forward": 0.0, "source_tris": 2000, "leg_radius": 0.085, "limit": 2950, "tail_y": -9.0,
    "shoulder_ball": 0.075, "elbow_ball": 0.06,
}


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


def cap(bm, uv, most, hip_most):
    """Closes every hole with a dome that bulges away from the mesh."""
    for ring in loops_of(bm):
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
        if normal.z < -0.8 and centre.z < 0.2:  # under the belly: fur, not the belly patch or the seam
            uvs = dict.fromkeys(ring, uvs[max(ring, key=lambda v: abs(v.co.x) - v.co.y)])
        rise = min(radius * 0.75, hip_most if normal.z < -0.8 and centre.z < 0.2 else most)
        if abs(normal.z) > 0.8 and centre.z > 0.2:
            # Waist and neck: a short straight wall, so a small tilt shows the same surface, not the dome.
            wall = [bm.verts.new(centre + (v.co - centre) * 0.985 + normal * 0.02) for v in ring]
            for i, v in enumerate(ring):
                j = (i + 1) % len(ring)
                face = bm.faces.new((v, ring[j], wall[j], wall[i]))
                face.smooth = True
                for loop in face.loops:  # one colour: the next vertex may lie on another island of the atlas
                    loop[uv].uv = uvs[v]
            uvs = {w: uvs[v] for w, v in zip(wall, ring)}
            ring = wall
            centre = centre + normal * 0.02
        inner = [bm.verts.new(centre + (v.co - centre) * 0.72 + normal * rise * 0.69) for v in ring]
        pole = bm.verts.new(centre + normal * rise)
        for i, v in enumerate(ring):
            j = (i + 1) % len(ring)
            for verts in ((v, ring[j], inner[j], inner[i]), (inner[i], inner[j], pole)):
                try:
                    face = bm.faces.new(verts)
                except ValueError:
                    continue
                face.smooth = True
                # One flat fur colour per face: neighbours may sit on different islands of the atlas.
                for corner, loop in enumerate(face.loops):
                    loop[uv].uv = uvs[v] + Vector(((corner & 1) * 0.002, (corner >> 1) * 0.002))
            edge = bm.edges.get((v, ring[j]))
            if edge is not None:
                edge.smooth = False  # keeps the outer shading free of the hidden dome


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
    count = len(bm.faces)
    bm.to_mesh(mesh.data)
    bm.free()
    if count > cfg["source_tris"]:
        reduce_to(mesh, cfg["source_tris"] / count)
    return mesh, bones


def reduce_to(obj, ratio):
    mod = obj.modifiers.new("less", "DECIMATE")
    mod.ratio = ratio
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=mod.name)


def bone(bones, *names):
    return next(bones[n] for n in names if n in bones)


def build(source, target, cfg):
    mesh, bones = load(source, cfg)
    names = [g.name for g in mesh.vertex_groups]
    arm_names = {-1: ("UpperArm_L", "LowerArm_L", "Hand_L"), 1: ("UpperArm_R", "LowerArm_R", "Hand_R")}
    bm = bmesh.new()
    bm.from_mesh(mesh.data)
    deform, uv = bm.verts.layers.deform.verify(), bm.loops.layers.uv.verify()
    mat = mesh.data.materials[0]

    def weight(v, wanted):
        return sum(w for g, w in v[deform].items() if names[g] in wanted)

    arms = {}
    for side in (-1, 1):
        start, hint = bone(bones, *[n for n in arm_names[side] if n != ("LowerArm_L" if side < 0 else "LowerArm_R")])
        near = [v.co for v in bm.verts if weight(v, arm_names[side]) > 0.5]
        tip = max(near, key=lambda c: (c - start).length)
        along = (tip - start)
        if arm_names[side][1] in bones:
            elbow = bones[arm_names[side][1]][0]
        else:
            elbow = start + along * 0.48
        arms[side] = (start, elbow, tip)

    head_bone = bone(bones, "Head")[0]
    neck = cfg["neck"] if cfg["neck"] else head_bone.z

    def cut(faces, point, normal):
        faces = [f for f in faces if f.is_valid]
        geom = list({v for f in faces for v in f.verts}) + list({e for f in faces for e in f.edges}) + faces
        bmesh.ops.bisect_plane(bm, geom=geom, dist=1e-5, plane_co=point, plane_no=normal)

    body = islands(bm)[0]
    tag = bm.faces.layers.int.new("loose")
    for group in islands(bm)[1:]:
        for f in group:
            f[tag] = 1
    planes = {}
    for side, (start, elbow, tip) in arms.items():
        zone = [f for f in bm.faces if not f[tag] and any(weight(v, arm_names[side]) > 0.02 for v in f.verts)]
        first = (elbow - start).normalized()
        planes[side] = (start + first * cfg["shoulder"], first, elbow, (tip - start).normalized())
        cut(zone, planes[side][0], planes[side][1])
        zone = [f for f in bm.faces if not f[tag] and any(weight(v, arm_names[side]) > 0.02 for v in f.verts)]
        cut(zone, planes[side][2], planes[side][3])
    for height in (neck, cfg["waist"], cfg["hip"]):
        zone = [f for f in bm.faces if not f[tag] and not any(
            weight(v, arm_names[s]) > 0.4 and (v.co - planes[s][0]).dot(planes[s][1]) > 1e-4 for s in arms for v in f.verts)]
        cut(zone, Vector((0, 0, height)), Vector((0, 0, 1)))

    def label(centre, faces):
        verts = {v for f in faces for v in f.verts}
        for side in arms:
            if sum(weight(v, arm_names[side]) for v in verts) / len(verts) > 0.2 and (centre - planes[side][0]).dot(planes[side][1]) > 0:
                tail = "_L" if side < 0 else "_R"
                return ("LowerArm" if (centre - planes[side][2]).dot(planes[side][3]) > 0 else "UpperArm") + tail
        if centre.z > neck:
            return "Head"
        if centre.z < cfg["hip"] and centre.y > cfg["tail_y"]:
            return "Foot_L" if centre.x < 0 else "Foot_R"
        return "Torso" if centre.z > cfg["waist"] else "Pelvis"

    groups = {}
    for group in islands(bm):
        if group[0][tag]:
            centre = sum((f.calc_center_median() for f in group), Vector()) / len(group)
            groups.setdefault(label(centre, group), []).extend(group)
        else:
            for f in group:
                groups.setdefault(label(f.calc_center_median(), [f]), []).append(f)

    pieces = {}
    for name, faces in groups.items():
        part = bmesh.new()
        puv = part.loops.layers.uv.new("UVMap")
        copies = {}
        for f in faces:
            verts = [copies.setdefault(v, None) or copies.__setitem__(v, part.verts.new(v.co)) or copies[v] for v in f.verts]
            try:
                new = part.faces.new(verts)
            except ValueError:
                continue
            new.smooth = True
            for a, b in zip(new.loops, f.loops):
                a[puv].uv = b[uv].uv
        # Crumbs left by the cut (a few faces on the wrong side) would each get their own dome.
        for crumb in islands(part)[1:]:
            if len(crumb) < 6 and any(e.is_boundary for f in crumb for e in f.edges):
                bmesh.ops.delete(part, geom=crumb, context="FACES")
        cap(part, puv, cfg["cap_rise"], cfg["hip_rise"])
        pieces[name] = part

    # The short legs of the toys have no geometry of their own: fur capsules from the belly patch.
    pelvis = [f for f in groups.get("Pelvis", []) if f.is_valid]
    for side, tail in ((-1, "_L"), (1, "_R")):
        hip = B((0.3 * side, 0.25, 0.1))
        patch = min(pelvis, key=lambda f: (f.calc_center_median() - hip).length)
        uv_at = sum((l[uv].uv for l in patch.loops), Vector((0, 0))) / len(patch.loops)
        for name, length in (("UpperLeg", 0.17), ("LowerLeg", 0.19)):
            part = bmesh.new()
            puv = part.loops.layers.uv.new("UVMap")
            r = cfg["leg_radius"] * (1.0 if name == "UpperLeg" else 0.88)
            bmesh.ops.create_uvsphere(part, u_segments=8, v_segments=5, radius=r)
            place = frame(name, side)
            for v in part.verts:
                v.co.z *= (length * 0.5 + r * 0.4) / r
                v.co = place.translation + v.co
            for f in part.faces:
                f.smooth = True
                for l in f.loops:
                    spot = l.vert.co - place.translation
                    l[puv].uv = uv_at + Vector((spot.x, spot.z)) * 0.08
            pieces[name + tail] = part

    for name, part in pieces.items():
        base, side = name.rsplit("_", 1)[0], (-1 if name.endswith("_L") else 1)
        place = frame(base, side if "_" in name else 0)
        if base in ("UpperArm", "LowerArm"):
            start, elbow, tip = arms[side]
            a, b = (start, elbow) if base == "UpperArm" else (elbow, tip)
            length = cfg["upper_arm"] if base == "UpperArm" else cfg["lower_arm"]
            down = (b - a).normalized()
            front = B((0, 0, -1))
            front = (front - down * front.dot(down)).normalized()
            across = front.cross(-down).normalized()  # x of the body frame: y (front) cross z (up the arm)
            stretch = length / (b - a).length
            rot = place.to_3x3()
            body_x, body_up, body_front = rot @ B((1, 0, 0)), rot @ B((0, 0, 1)), rot @ B((0, 1, 0))
            joint = place.translation + rot @ B((-0.02 * side if base == "UpperArm" else 0.0, 0, 0.1 if base == "UpperArm" else 0.08))
            joint += Vector((cfg["arm_out"] * side, 0, 0))
            w = cfg["arm_width"]
            for v in part.verts:
                rel = v.co - a
                v.co = joint + body_x * rel.dot(across) * w - body_up * rel.dot(down) * stretch + body_front * rel.dot(front) * w
            # A ball that stays inside the neighbour at any angle: at the body's real shoulder, and at the elbow.
            patch = min(part.faces, key=lambda f: ((f.calc_center_median() - joint).length, f.index))
            flat = sum((l[puv_of(part)].uv for l in patch.loops), Vector((0, 0))) / len(patch.loops)
            balls = [(cfg["elbow_ball"], 0.0, joint)]
            if base == "UpperArm":
                balls = [(cfg["shoulder_ball"], cfg["arm_out"], joint)]
            for r, reach, at in balls:
                known = set(part.verts)
                bmesh.ops.create_uvsphere(part, u_segments=8, v_segments=5, radius=r)
                for v in [v for v in part.verts if v not in known]:
                    for l in v.link_loops:
                        l[puv_of(part)].uv = flat + Vector((v.co.x, v.co.y)) * 0.05
                    v.co.x *= (r + reach * 0.5) / r
                    v.co += at - Vector((reach * 0.5 * side, 0, 0))
                    for f in v.link_faces:
                        f.smooth = True
        elif base == "Foot":
            xs = [v.co.x for v in part.verts]
            ys = [v.co.y for v in part.verts]
            shift = place.translation - Vector(((min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2, 0))
            for v in part.verts:
                v.co += Vector((shift.x, shift.y + cfg["foot_forward"], 0))
        neck_to = cfg["neck_to"] or neck
        for v in part.verts:
            if base == "Head":
                v.co = Vector((0, v.co.y * 0.0, neck_to)) + (v.co - Vector((0, 0, neck))) * cfg["head_size"]
            elif base in ("Torso", "Pelvis"):
                if v.co.z > cfg["waist"]:
                    v.co.z = cfg["waist"] + (v.co.z - cfg["waist"]) * (neck_to - cfg["waist"]) / (neck - cfg["waist"])
                v.co.x *= cfg["body_width"]
                v.co.y *= cfg["body_width"]
    for part in pieces.values():
        bmesh.ops.triangulate(part, faces=part.faces)
    total = {n: len(p.faces) for n, p in pieces.items()}
    ratio = min(1.0, cfg["limit"] / sum(total.values()))
    bpy.data.objects.remove(mesh)
    bm.free()
    for name, part in pieces.items():
        bmesh.ops.recalc_face_normals(part, faces=part.faces)
        data = bpy.data.meshes.new(name)
        part.to_mesh(data)
        part.free()
        data.materials.append(mat)
        obj = bpy.data.objects.new(name, data)
        bpy.context.scene.collection.objects.link(obj)
        if ratio < 1.0 and len(data.polygons) > 90:
            reduce_to(obj, ratio * 0.97)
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
    cfg = dict(DEFAULTS)
    if len(args) > 2:
        cfg.update(json.load(open(args[2])).get(args[1].rsplit("/", 1)[-1].removesuffix(".glb"), {}))
    build(args[0], args[1], cfg)
