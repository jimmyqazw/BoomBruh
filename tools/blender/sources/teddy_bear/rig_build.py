"""Phase E + F: eight bones, skin weights, A-pose rest, natural display pose, eight collision proxies.
Run after model_build.py. Safe to run again: the unposed coordinates are kept in an attribute."""
import bpy, bmesh, math, json
import numpy as np
from mathutils import Vector, Matrix, Quaternion
from mathutils.kdtree import KDTree
ROOT = bpy.path.abspath("//")
exec(open(ROOT + "model_mesh.py").read())          # for the vertex regions (bm, G, openings) and the profile
A_POSE = math.radians(22)                          # the arms swing out this much for the rest pose
RTAG = "teddy_rig"
for o in [o for o in bpy.data.objects if o.get(RTAG)]: bpy.data.objects.remove(o, do_unlink=True)
for a in [a for a in bpy.data.armatures if a.users == 0]: bpy.data.armatures.remove(a)

# ---------- joints in the modelled (natural) pose, left side (+X) ----------
SHOULDER, ELBOW, TIP = Vector((.224, .022, .632)), Vector((.314, .022, .458)), Vector((X(487), .022, Z(572)))
HIP = Vector((.180, -.004, .165))
NECK = Vector((0, .016, .722))
BONES = {"Body": (Vector((0, .0, .170)), Vector((0, .0, .60)), None), "Head": (NECK, Vector((0, .016, 1.08)), "Body")}
for s, n in ((1, "L"), (-1, "R")):
    mir = lambda v, s=s: Vector((s * v.x, v.y, v.z))
    BONES["UpperArm_" + n] = (mir(SHOULDER), mir(ELBOW), "Body"); BONES["LowerArm_" + n] = (mir(ELBOW), mir(TIP), "UpperArm_" + n)
    BONES["Leg_" + n] = (mir(HIP), Vector((s * HIP.x, HIP.y, 0)), "Body")
NAMES = list(BONES)
def swing(side): return Matrix.Translation((side * SHOULDER.x, SHOULDER.y, SHOULDER.z)) @ Matrix.Rotation(-side * A_POSE, 4, 'Y') @ Matrix.Translation((-side * SHOULDER.x, -SHOULDER.y, -SHOULDER.z))
def to_rest(name): return swing(1 if name.endswith("L") else -1) if "Arm_" in name else Matrix.Identity(4)

# ---------- weights ----------
ss = lambda a, b, v: (lambda t: t * t * (3 - 2 * t))(min(1, max(0, (v - a) / (b - a))))
arm_hole, leg_hole = set(opening(ARM_ROW, ARM_C)), set(hole)
kind = {}
for v in bm.verts:
    isles = {f[ISLE] for f in v.link_faces}; parts = {f[PART] for f in v.link_faces}
    if parts != {0}: continue
    kind[v] = "armhole" if v in arm_hole else "leghole" if v in leg_hole else "arm" if isles <= {4, 14} else "leg" if isles <= {7, 8} else "body"
tree_ = KDTree(len(kind)); klist = list(kind.items())
for i, (v, _) in enumerate(klist): tree_.insert(v.co, i)
tree_.balance()
body = bpy.data.objects["Body_Mesh"]; me = body.data
if "natural" in me.attributes: nat = np.array([a.vector[:] for a in me.attributes["natural"].data])
else:
    nat = np.array([v.co[:] for v in me.vertices]); at = me.attributes.new("natural", 'FLOAT_VECTOR', 'POINT')
    for d, p in zip(at.data, nat): d.vector = p
axis = (TIP - ELBOW).normalized() + (ELBOW - SHOULDER).normalized(); axis.normalize()
W = np.zeros((len(nat), 8)); B = {n: i for i, n in enumerate(NAMES)}; free = np.zeros(len(nat), bool)
for i, p in enumerate(nat):
    q = Vector((abs(p[0]), p[1], p[2])); _, j, d = tree_.find(q); assert d < 1e-4, (i, d)
    k, side = klist[j][1], "L" if p[0] > 0 else "R"
    h = ss(.685, .775, p[2]); W[i, B["Head"]] = h; W[i, B["Body"]] = 1 - h
    arm = {"arm": 1.0, "armhole": .42}.get(k, 0.0); leg = {"leg": 1.0, "leghole": .45}.get(k, 0.0)
    if arm:
        e = ss(-.062, .062, (q - ELBOW).dot(axis)); W[i] *= 1 - arm
        W[i, B["UpperArm_" + side]] += arm * (1 - e); W[i, B["LowerArm_" + side]] += arm * e
    if leg: W[i] *= 1 - leg; W[i, B["Leg_" + side]] += leg
    free[i] = k != "body" or p[2] < .31 or (abs(p[0]) > .12 and .50 < p[2] < .78)
nb = [[] for _ in nat]
for e in me.edges: a, b = e.vertices; nb[a].append(b); nb[b].append(a)
for _ in range(2):                                  # let the limb weights fade into the body over two loops
    avg = np.array([W[n].mean(0) for n in nb]); W = np.where(free[:, None], W * .62 + avg * .38, W)
W[W < .015] = 0
for r in W:
    r[np.argsort(r)[:-4]] = 0; r /= r.sum()
W = (W + 0.0)
order = [B[n[:-1] + ("R" if n.endswith("_L") else "L")] if n[-2:] in ("_L", "_R") else B[n] for n in NAMES]
mk = KDTree(len(nat)); [mk.insert(p, i) for i, p in enumerate(nat)]; mk.balance()
mirror_of = [mk.find(Vector((-p[0], p[1], p[2])))[1] for p in nat]
W = (W + W[mirror_of][:, order]) / 2                # exactly the same on both sides
hom = np.c_[nat, np.ones(len(nat))]
M4 = np.array([np.array(to_rest(n)) for n in NAMES])
rest = np.einsum('vb,bij,vj->vi', W, M4, hom)[:, :3]
me.vertices.foreach_set("co", rest.astype(np.float32).ravel()); me.update()

# ---------- armature: Y along the bone, Z to the front, so X is the same hinge axis on both sides ----------
RIG = bpy.data.collections["Rig"]
ad = bpy.data.armatures.new("Character_Armature"); arm_o = bpy.data.objects.new("Character_Armature", ad); arm_o[RTAG] = 1; RIG.objects.link(arm_o)
bpy.ops.object.select_all(action='DESELECT'); bpy.context.view_layer.objects.active = arm_o; arm_o.select_set(True)
bpy.ops.object.mode_set(mode='EDIT')
for n, (h, t, p) in BONES.items():
    m = to_rest(n); b = ad.edit_bones.new(n); b.head, b.tail = m @ h, m @ t
    b.align_roll(Vector((0, -1, 0))); b.parent = ad.edit_bones[p] if p else None; b.use_connect = n.startswith("LowerArm"); b.use_deform = True
bpy.ops.object.mode_set(mode='OBJECT')
ad.display_type = 'OCTAHEDRAL'; arm_o.show_in_front = True
def bind(o, weights):
    o.vertex_groups.clear()
    for m in [m for m in o.modifiers if m.type == 'ARMATURE']: o.modifiers.remove(m)
    for n in NAMES:
        g = o.vertex_groups.new(name=n); col = weights[:, B[n]]
        for i in np.where(col > 0)[0]: g.add([int(i)], float(col[i]), 'REPLACE')
    md = o.modifiers.new("Armature", 'ARMATURE'); md.object = arm_o; o.parent = arm_o
skin = [o for o in bpy.data.collections["Mesh"].all_objects if o.type == 'MESH']
for o in skin:
    if o is body: bind(o, W)
    elif o.name == "Claws":                          # rigid: each claw follows its own paw or foot
        pts = np.array([v.co[:] for v in o.data.vertices]); w = np.zeros((len(pts), 8))
        for i, p in enumerate(pts): w[i, B[("Leg_" if p[2] < .20 else "LowerArm_") + ("L" if p[0] > 0 else "R")]] = 1
        o.data.vertices.foreach_set("co", np.einsum('vb,bij,vj->vi', w, M4, np.c_[pts, np.ones(len(pts))])[:, :3].astype(np.float32).ravel()); o.data.update(); bind(o, w)
    else: w = np.zeros((len(o.data.vertices), 8)); w[:, B["Head"]] = 1; bind(o, w)

# ---------- natural standing pose, as an action on top of the untouched rest pose ----------
def world_pose(name, M):                            # rotate a bone by a world-space matrix about its own head
    pb = arm_o.pose.bones[name]; rest_m = pb.bone.matrix_local.to_3x3()
    pb.rotation_mode = 'QUATERNION'; pb.rotation_quaternion = (rest_m.inverted() @ M.to_3x3() @ rest_m).to_quaternion()
def clear_pose():
    for pb in arm_o.pose.bones: pb.rotation_mode = 'QUATERNION'; pb.rotation_quaternion = (1, 0, 0, 0); pb.location = (0, 0, 0)
def stand():
    clear_pose(); world_pose("UpperArm_L", Matrix.Rotation(A_POSE, 4, 'Y')); world_pose("UpperArm_R", Matrix.Rotation(-A_POSE, 4, 'Y'))
old = bpy.data.actions.get("Stand_Display")
if old: bpy.data.actions.remove(old)
stand()
for pb in arm_o.pose.bones: pb.keyframe_insert("rotation_quaternion", frame=1)
arm_o.animation_data.action.name = "Stand_Display"; arm_o.animation_data.action.use_fake_user = True
bpy.context.scene.frame_set(1)

# ---------- Phase F: one convex proxy per bone, placed on the rest pose ----------
PHYS = bpy.data.collections["Physics"]
pm = bpy.data.materials.get("PHY_Proxy") or bpy.data.materials.new("PHY_Proxy"); pm.diffuse_color = (.1, .8, .35, .35)
def capsule(r, h, seg=12, rings=4):                 # along Y, like the bones
    v, f = [], []; c = h / 2 - r
    prof = [(r * math.sin(a), -c - r * math.cos(a)) for a in np.linspace(0, math.pi / 2, rings + 1)[1:]] + [(r * math.cos(a), c + r * math.sin(a)) for a in np.linspace(0, math.pi / 2, rings + 1)[:-1]]
    v.append((0, -h / 2, 0))
    for q, y in prof: v += [(q * math.cos(2 * math.pi * k / seg), y, q * math.sin(2 * math.pi * k / seg)) for k in range(seg)]
    v.append((0, h / 2, 0)); n = len(prof)
    for k in range(seg):
        j = (k + 1) % seg; f.append((0, 1 + k, 1 + j)); f.append((len(v) - 1, 1 + (n - 1) * seg + j, 1 + (n - 1) * seg + k))
        for i in range(n - 1): f.append((1 + i * seg + k, 1 + (i + 1) * seg + k, 1 + (i + 1) * seg + j, 1 + i * seg + j))
    return v, f
SPEC = {}
def proxy(bone, shape, M, verts, faces, **dims):
    m = bpy.data.meshes.new("Collider_" + bone); m.from_pydata(verts, [], faces); m.materials.append(pm)
    b = bmesh.new(); b.from_mesh(m); bmesh.ops.recalc_face_normals(b, faces=b.faces); b.to_mesh(m); b.free()
    o = bpy.data.objects.new("Collider_" + bone, m); o[RTAG] = 1; PHYS.objects.link(o)
    pb = arm_o.data.bones[bone]
    o.parent = arm_o; o.parent_type = 'BONE'; o.parent_bone = bone
    # bone parenting hangs children on the tail; undo that so the proxy sits at M in the rest pose
    tail = arm_o.matrix_world @ pb.matrix_local @ Matrix.Translation((0, pb.length, 0))
    o.matrix_parent_inverse = Matrix.Identity(4); o.matrix_basis = tail.inverted() @ M
    o.hide_render = True; o.display_type = 'WIRE'; o.show_in_front = True
    local = pb.matrix_local.inverted() @ M
    o["bone"] = bone; o["shape"] = shape
    for k, v in dims.items(): o[k] = v
    SPEC[bone] = dict(shape=shape, M=M.copy(), local=local, **dims)
# body: hull of the pear profile, belly included, trimmed below the head and above the soles
pts = []
for z in (.165, .210, .300, .440, .580, .672):
    t = np.array(PROFILE); w, f_, b_ = (np.interp(z, t[:, 0], t[:, i]) for i in (1, 2, 3)); k = .80 if z < .17 else .97
    w *= .86 if z > .56 else 1                      # room for the upper arms
    pts += [(w * k * math.cos(a), (f_ + b_) / 2 + (b_ - f_) / 2 * k * math.sin(a), z) for a in np.linspace(0, 2 * math.pi, 10, endpoint=False)]
cen = Vector((0, 0, .39)); b = bmesh.new(); [b.verts.new(Vector(p) - cen) for p in pts]
res = bmesh.ops.convex_hull(b, input=b.verts); bmesh.ops.delete(b, geom=[g for g in res["geom_interior"] if isinstance(g, bmesh.types.BMVert)], context='VERTS')
b.verts.index_update(); hv = [v.co[:] for v in b.verts]; hf = [[v.index for v in f.verts] for f in b.faces]; b.free()
proxy("Body", "convex", Matrix.Translation(cen), hv, hf, points=len(hv))
s_ = bmesh.new(); bmesh.ops.create_uvsphere(s_, u_segments=16, v_segments=10, radius=.222); s_.verts.index_update()
proxy("Head", "sphere", Matrix.Translation((0, .032, .925)), [v.co[:] for v in s_.verts], [[v.index for v in f.verts] for f in s_.faces], radius=.222); s_.free()
for s, n in ((1, "L"), (-1, "R")):
    for bone, r, a, z in (("UpperArm_", .080, .030, .075), ("LowerArm_", .086, -.030, -.004)):
        eb = arm_o.data.bones[bone + n]; h = eb.length + z - a                # from a past the joint to z past the tip
        M = eb.matrix_local @ Matrix.Translation((0, a + h / 2, 0)); proxy(bone + n, "capsule", M, *capsule(r, h), radius=r, height=h)
    size = Vector((.226, .268, .156)); x, y, z = size / 2
    vs = [(i * x, j * y, k * z) for i in (-1, 1) for j in (-1, 1) for k in (-1, 1)]
    proxy("Leg_" + n, "box", Matrix.Translation((s * .180, -.012, .078)), vs, [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)], size=list(size))
bm.free()
bpy.context.view_layer.update()

# ---------- record for the game: Godot axes, character facing -Z (the model is turned 180 degrees on export) ----------
C4 = Matrix(((-1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))       # blender -> godot after the half turn
def rnd(v): return [round(float(x), 5) + 0.0 for x in v]
def godot(M): g = C4 @ M; return dict(origin=rnd(g.translation), basis_x=rnd(g.col[0][:3]), basis_y=rnd(g.col[1][:3]), basis_z=rnd(g.col[2][:3]))
out = dict(note="Generated by tools/blender/sources/teddy_bear/rig_build.py. Model space, metres, rest A-pose, front -Z. Capsules run along local Y.",
           a_pose_degrees=22, bones={}, colliders={})
for n, (h, t, p) in BONES.items():
    m = to_rest(n); out["bones"][n] = dict(parent=p or "", head=rnd(C4 @ (m @ h)), tail=rnd(C4 @ (m @ t)))
for n, d in SPEC.items():
    e = dict(shape=d["shape"], **godot(d["M"])); e["bone_local"] = dict(origin=rnd(d["local"].translation), rotation_xyzw=rnd([*d["local"].to_quaternion()[1:], d["local"].to_quaternion()[0]]))
    for k in ("radius", "height"):
        if k in d: e[k] = round(d[k], 5)
    if d["shape"] == "box": e["size"] = rnd(d["size"])
    if d["shape"] == "convex": e["points"] = [rnd(v.co) for v in bpy.data.objects["Collider_Body"].data.vertices]
    out["colliders"][n] = e
bpy.context.scene["teddy_colliders"] = json.dumps(out)
# ---------- report ----------
cnt = (W > 0).sum(1); print("weights: verts", len(W), "max bones", cnt.max(), "sum error", abs(W.sum(1) - 1).max(), "unweighted", (cnt == 0).sum())
print("bones", len(ad.bones), [(b.name, b.parent.name if b.parent else None) for b in ad.bones])
for n in ("UpperArm", "LowerArm", "Leg"):
    l, r = (ad.bones[n + x].matrix_local for x in ("_L", "_R")); print(n, "hinge X  L", rnd(l.col[0][:3]), "R", rnd(r.col[0][:3]))
