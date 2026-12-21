"""Game version of the PO's bear (tripo_source.glb): one closed low-poly skin, baked 1024 atlas, the plush
characters' eight bones, A-pose rest and one collision proxy per bone.
    Blender -b --factory-startup --python-exit-code 1 --python tools/blender/sources/teddy_bear/tripo_build.py [-- PREVIEW_DIR]
Writes assets/models/characters/teddy_bear/teddy_bear.glb, teddy_bear_colliders.json and teddy_bear_tripo.blend next to this file.
The source is in T-pose with the front on Blender -Y and a 65-bone Mixamo rig, which is not used."""
import bpy, bmesh, json, math, os, sys
import numpy as np
from mathutils import Vector, Matrix, Quaternion
from mathutils.bvhtree import BVHTree
HERE = os.path.dirname(os.path.abspath(__file__)); REPO = os.path.abspath(os.path.join(HERE, "../../../.."))
sys.path.insert(0, os.path.join(REPO, "tools/blender")); import kit_utils as kit
DST = os.path.join(REPO, "assets/models/characters", "teddy_bear"); NAME = "teddy_bear"
SHOTS = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else ""
HEIGHT, TRIS, TEX = 1.18, 2950, 1024
# TIER=medium or high writes only sources/skinned/teddy_bear_<tier>.glb, the start of the finer quality versions.
TIER = os.environ.get("TIER", "")
if TIER: TRIS, TEX = {"medium": (7000, 1024), "high": (14000, 2048)}[TIER]
DROP = math.radians(35)                             # the T-pose arms come down this much for the rest pose
PART = {0: "torso", 1: "head", 2: "arm", 3: "arm", 4: "leg", 5: "leg"}
def only(*obs):
    bpy.ops.object.select_all(action='DESELECT')
    for o in obs: o.select_set(True)
    bpy.context.view_layer.objects.active = obs[-1]
def tris(o): return sum(len(p.vertices) - 2 for p in o.data.polygons)

# ---------- source: scale to game height, stand on the floor centre ----------
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(HERE, "tripo_source.glb"))
parts = sorted((o for o in bpy.data.objects if o.name.startswith("tripo_part_")), key=lambda o: o.name); assert len(parts) == 6
for o in parts:
    m = o.matrix_world.copy(); o.parent = None; o.matrix_world = m; o.modifiers.clear(); o.vertex_groups.clear()
for o in [o for o in bpy.data.objects if o not in parts]: bpy.data.objects.remove(o, do_unlink=True)
only(*parts); bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
P = np.array([v.co[:] for o in parts for v in o.data.vertices]); lo_, hi_ = P.min(0), P.max(0); k = HEIGHT / (hi_[2] - lo_[2]); mid = (lo_ + hi_) / 2
for o in parts: o.data.transform(Matrix.Scale(k, 4) @ Matrix.Translation((-mid[0], -mid[1], -lo_[2])))
trees = [BVHTree.FromPolygons([v.co[:] for v in o.data.vertices], [p.vertices[:] for p in o.data.polygons]) for o in parts]
only(*parts); bpy.ops.object.join(); high = bpy.context.view_layer.objects.active; high.name = "Source_High"
print("source tris", tris(high))

# ---------- one closed skin ----------
low = high.copy(); low.data = high.data.copy(); low.name = low.data.name = NAME; bpy.context.scene.collection.objects.link(low); low.data.materials.clear()
only(low); md = low.modifiers.new("r", 'REMESH'); md.mode = 'VOXEL'; md.voxel_size = .004; bpy.ops.object.modifier_apply(modifier="r")
bm = bmesh.new(); bm.from_mesh(low.data); seen, groups = set(), []
for v in bm.verts:
    if v in seen: continue
    g, st = [], [v]; seen.add(v)
    while st:
        a = st.pop(); g.append(a)
        for e in a.link_edges:
            b = e.other_vert(a)
            if b not in seen: seen.add(b); st.append(b)
    groups.append(g)
groups.sort(key=len); print("shells", [len(g) for g in groups])
for g in groups[:-1]: bmesh.ops.delete(bm, geom=g, context='VERTS')          # inner walls where the parts overlapped
bm.to_mesh(low.data); bm.free()
# the face, ears and claws keep more triangles than the plain fur
vg = low.vertex_groups.new(name="keep")
for v in low.data.vertices:
    x, y, z = v.co; w = .85 if (z > .78 and y < -.10) or abs(x) > .46 or (z < .09 and y < -.09) else .55 if z > 1.0 else .25
    vg.add([v.index], w, 'REPLACE')
def decimate(goal, group=""):
    md = low.modifiers.new("d", 'DECIMATE'); md.ratio = goal / tris(low); md.use_collapse_triangulate = True
    if group: md.vertex_group = group; md.vertex_group_factor = 1.0; md.invert_vertex_group = True     # weight 1 would lock the area
    bpy.ops.object.modifier_apply(modifier="d"); print("decimated", tris(low), flush=True)
decimate(max(7000, TRIS * 1.3), "keep")
for goal in (TRIS, TRIS - 40, TRIS - 120, TRIS - 300):
    if tris(low) > TRIS: decimate(goal)
assert tris(low) <= TRIS, tris(low)
low.vertex_groups.clear()
bm = bmesh.new(); bm.from_mesh(low.data); bmesh.ops.triangulate(bm, faces=bm.faces); print("open edges", sum(not e.is_manifold for e in bm.edges)); bm.to_mesh(low.data); bm.free()
for p in low.data.polygons: p.use_smooth = True

# ---------- atlas ----------
while low.data.uv_layers: low.data.uv_layers.remove(low.data.uv_layers[0])
low.data.uv_layers.new(name="UVMap"); only(low); bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=.006); bpy.ops.object.mode_set(mode='OBJECT')
mat = bpy.data.materials.new(NAME); mat.use_nodes = True; low.data.materials.append(mat); nt = mat.node_tree
bsdf = next(n for n in nt.nodes if n.type == 'BSDF_PRINCIPLED'); bsdf.inputs["Roughness"].default_value = .9; bsdf.inputs["Metallic"].default_value = 0
sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.device = 'CPU'; sc.cycles.samples = 32
bk = sc.render.bake; bk.use_selected_to_active = True; bk.cage_extrusion = .02; bk.max_ray_distance = .06; bk.margin = 24
node = {}
for key, kind in (("basecolor", 'DIFFUSE'), ("normal", 'NORMAL')):
    im = bpy.data.images.new(f"{NAME}_{key}", TEX, TEX, alpha=False)
    if kind == 'NORMAL': im.colorspace_settings.name = "Non-Color"
    n = node[key] = nt.nodes.new("ShaderNodeTexImage"); n.image = im; nt.nodes.active = n; only(high, low)
    bpy.ops.object.bake(type=kind, **({"pass_filter": {'COLOR'}} if kind == 'DIFFUSE' else {})); im.pack(); print("baked", key)
nt.nodes.active = node["basecolor"]                 # the viewport's texture mode shows the active image
nm = nt.nodes.new("ShaderNodeNormalMap"); nt.links.new(node["basecolor"].outputs[0], bsdf.inputs["Base Color"])
nt.links.new(node["normal"].outputs[0], nm.inputs["Color"]); nt.links.new(nm.outputs[0], bsdf.inputs["Normal"])

# ---------- joints (T-pose), same names and parents as the other plush characters ----------
SH, EL, TIP = Vector((.205, .053, .632)), Vector((.350, .053, .626)), Vector((.525, .053, .622)); HIP = Vector((.143, .005, .138))     # as low as the other plush characters: the gait turns the leg by atan(stride / hip height)
BONES = {"Body": (Vector((0, .025, .13)), Vector((0, .025, .62)), None), "Head": (Vector((0, .035, .735)), Vector((0, .035, 1.08)), "Body")}
for s, n in ((1, "L"), (-1, "R")):
    f = lambda v, s=s: Vector((s * v.x, v.y, v.z))
    BONES["UpperArm_" + n] = (f(SH), f(EL), "Body"); BONES["LowerArm_" + n] = (f(EL), f(TIP), "UpperArm_" + n); BONES["Leg_" + n] = (f(HIP), Vector((s * HIP.x, HIP.y, 0)), "Body")
NAMES = list(BONES); B = {n: i for i, n in enumerate(NAMES)}
ELBOW_REST = math.radians(17)                       # forearm hangs bent at rest like plush_dog / plush_cow (about 17 degrees)
def to_rest(n):
    if "Arm_" not in n: return Matrix.Identity(4)
    s = 1 if n.endswith("L") else -1; c = Vector((s * SH.x, SH.y, SH.z)); M = Matrix.Translation(c) @ Matrix.Rotation(s * DROP, 4, 'Y') @ Matrix.Translation(-c)
    if n.startswith("LowerArm"):
        e = Vector((s * EL.x, EL.y, EL.z)); M = M @ Matrix.Translation(e) @ Matrix.Rotation(s * ELBOW_REST, 4, 'Y') @ Matrix.Translation(-e)   # bend in the T-pose, then drop
    return M

# ---------- weights: the part a vertex came from, blended at the joints ----------
ss = lambda a, b, v: (lambda t: t * t * (3 - 2 * t))(min(1, max(0, (v - a) / (b - a))))
me = low.data; co = np.array([v.co[:] for v in me.vertices]); W = np.zeros((len(co), 8)); soft = np.zeros(len(co), bool)
for i, p in enumerate(co):
    part = PART[min(range(6), key=lambda t: trees[t].find_nearest(Vector(p))[3])]; n = "L" if p[0] > 0 else "R"; x = abs(p[0])
    if part == "arm":
        a = ss(.165, .265, x); e = ss(EL.x - .05, EL.x + .05, x); W[i, B["Body"]] = 1 - a; W[i, B["UpperArm_" + n]] = a * (1 - e); W[i, B["LowerArm_" + n]] = a * e
    elif part == "leg": a = 1 - ss(.060, .200, p[2]); W[i, B["Body"]] = 1 - a; W[i, B["Leg_" + n]] = a
    else:
        h = ss(.685, .785, p[2])
        if part == "head": h = max(h, ss(.16, .20, -p[1]))       # the chin and muzzle hang below the neck but follow the head
        W[i, B["Head"]] = h; W[i, B["Body"]] = 1 - h
    soft[i] = p[2] < .80 and x < .30 and p[2] > .06 and not (part == "head" and p[1] < -.15)
nb = [[] for _ in co]
for e in me.edges: a, b = e.vertices; nb[a].append(b); nb[b].append(a)
for _ in range(3): avg = np.array([W[n].mean(0) for n in nb]); W = np.where(soft[:, None], W * .5 + avg * .5, W)
W[W < .02] = 0
for r in W: r[np.argsort(r)[:-4]] = 0; r /= r.sum()
M4 = np.array([np.array(to_rest(n)) for n in NAMES]); rest = np.einsum('vb,bij,vj->vi', W, M4, np.c_[co, np.ones(len(co))])[:, :3]
me.vertices.foreach_set("co", rest.astype(np.float32).ravel()); me.update()
print("weights: verts", len(W), "max bones", (W > 0).sum(1).max(), "sum error", abs(W.sum(1) - 1).max(), {n: round(float(W[:, i].sum())) for n, i in B.items()})

# ---------- armature: Y along the bone, Z to the front ----------
ad = bpy.data.armatures.new(NAME + "_rig"); arm = bpy.data.objects.new(NAME + "_rig", ad); sc.collection.objects.link(arm); only(arm); bpy.ops.object.mode_set(mode='EDIT')
for n, (h, t, p) in BONES.items():
    m = to_rest(n); b = ad.edit_bones.new(n); b.head, b.tail = m @ h, m @ t; b.align_roll(Vector((0, -1, 0))); b.parent = ad.edit_bones[p] if p else None; b.use_connect = n.startswith("LowerArm")
bpy.ops.object.mode_set(mode='OBJECT'); arm.show_in_front = True
for n in NAMES:
    g = low.vertex_groups.new(name=n)
    for i in np.where(W[:, B[n]] > 0)[0]: g.add([int(i)], float(W[i, B[n]]), 'REPLACE')
low.modifiers.new("Armature", 'ARMATURE').object = arm; low.parent = arm; bpy.data.objects.remove(high, do_unlink=True)

# ---------- collision proxies, measured on the rest pose ----------
C4 = Matrix(((-1, 0, 0, 0), (0, 0, 1, 0), (0, 1, 0, 0), (0, 0, 0, 1)))       # blender -> godot after the half turn
rnd = lambda v: [round(float(x), 5) + 0.0 for x in v]
own = lambda n: rest[W[:, B[n]] > .6]
out = dict(note="Generated by tools/blender/sources/teddy_bear/tripo_build.py. Model space, metres, rest A-pose, front -Z. Capsules run along local Y.",
           a_pose_degrees=round(math.degrees(DROP)), bones={}, colliders={})
for n, (h, t, p) in BONES.items(): out["bones"][n] = dict(parent=p or "", head=rnd(C4 @ (to_rest(n) @ h)), tail=rnd(C4 @ (to_rest(n) @ t)))
def record(n, shape, M, **dims):
    g = C4 @ M; q = (ad.bones[n].matrix_local.inverted() @ M); r = q.to_quaternion()
    out["colliders"][n] = dict(shape=shape, origin=rnd(g.translation), basis_x=rnd(g.col[0][:3]), basis_y=rnd(g.col[1][:3]), basis_z=rnd(g.col[2][:3]),
                               bone_local=dict(origin=rnd(q.translation), rotation_xyzw=rnd((r.x, r.y, r.z, r.w))), **dims)
torso = own("Body"); cen = Vector((0, .02, .42)); pts = []
for z in (.190, .270, .350, .440, .540, .670):
    q = torso[abs(torso[:, 2] - z) < .045]; w = np.percentile(abs(q[:, 0]), 92) * (.84 if z > .5 else .95); f_, b_ = np.percentile(q[:, 1], 4), np.percentile(q[:, 1], 96)
    pts += [(w * math.cos(a), (f_ + b_) / 2 + (b_ - f_) / 2 * .96 * math.sin(a), z) for a in np.linspace(0, 2 * math.pi, 10, endpoint=False)]
record("Body", "convex", Matrix.Translation(cen), points=[rnd(Vector(p) - cen) for p in pts])
record("Head", "sphere", Matrix.Translation((0, 0, .925)), radius=.222)
for n in ("L", "R"):
    for bone, r, a, z in (("UpperArm_", .080, .020, .060), ("LowerArm_", .084, -.030, .0)):
        eb = ad.bones[bone + n]; h = eb.length + z - a; record(bone + n, "capsule", eb.matrix_local @ Matrix.Translation((0, a + h / 2, 0)), radius=r, height=round(h, 5))
    q = own("Leg_" + n); q = q[q[:, 2] < .16]; a, b = np.percentile(q, 3, axis=0), np.percentile(q, 97, axis=0); a[2], b[2] = 0, .16
    record("Leg_" + n, "box", Matrix.Translation(Vector((a + b) / 2)), size=rnd(b - a))
print("colliders", {n: (c["shape"], c.get("size") or (c.get("radius"), c.get("height"))) for n, c in out["colliders"].items()})
if not TIER: bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "teddy_bear_tripo.blend"))

# ---------- preview ----------
if SHOTS:
    sc.render.engine = 'BLENDER_WORKBENCH'; sh = sc.display.shading; sh.light = 'STUDIO'; sh.color_type = 'TEXTURE'; sh.show_cavity = False; sh.show_specular_highlight = False
    sc.render.resolution_x = sc.render.resolution_y = R = 440; sc.render.image_settings.file_format = 'PNG'; arm.hide_render = True; sc.view_settings.view_transform = 'Standard'
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); sc.collection.objects.link(cam); sc.camera = cam; cam.data.type = 'ORTHO'; cam.data.ortho_scale = 1.4
    Rx = lambda d: Matrix.Rotation(math.radians(d), 4, 'X'); Ry = lambda d: Matrix.Rotation(math.radians(d), 4, 'Y'); Rz = lambda d: Matrix.Rotation(math.radians(d), 4, 'Z')
    def turn(n, M):
        pb = arm.pose.bones[n]; q = pb.bone.matrix_local.to_3x3(); pb.rotation_mode = 'QUATERNION'; pb.rotation_quaternion = (q.inverted() @ M.to_3x3() @ q).to_quaternion()
    def elbow(n, d): pb = arm.pose.bones["LowerArm_" + n]; pb.rotation_mode = 'QUATERNION'; pb.rotation_quaternion = Quaternion((1, 0, 0), math.radians(d))
    hang = {"UpperArm_L": Ry(22), "UpperArm_R": Ry(-22)}
    poses = [({}, 0, 0), (hang, 0, 0), (hang, 90, 0), (hang, 180, 0), (hang, 35, 0), ({**hang, "Head": Rz(40)}, 0, 0), ({"UpperArm_L": Ry(-100), "UpperArm_R": Ry(100)}, 0, 15),
             ({"UpperArm_L": Rx(-75), "UpperArm_R": Rx(30), "Leg_L": Rx(-35), "Leg_R": Rx(35)}, 40, 80), ({**hang, "Leg_L": Rx(-37), "Leg_R": Rx(37)}, 90, 60), ({**hang, "Head": Rx(30)}, 40, 90)]
    tiles = []
    for pose, ang, bend in poses:
        for pb in arm.pose.bones: pb.matrix_basis = Matrix.Identity(4)
        for n, M in pose.items(): turn(n, M)
        for n in "LR": elbow(n, bend)
        a = math.radians(ang); d = Vector((math.sin(a), -math.cos(a), .15)).normalized(); cam.location = Vector((0, 0, .59)) + d * 5; cam.rotation_euler = d.to_track_quat('Z', 'Y').to_euler()
        sc.render.filepath = os.path.join(SHOTS, "t.png"); bpy.ops.render.render(write_still=True); im = bpy.data.images.load(sc.render.filepath, check_existing=False)
        x = np.empty(R * R * 4, np.float32); im.pixels.foreach_get(x); x = x.reshape(R, R, 4); x[..., :3] = x[..., :3] * x[..., 3:] + .75 * (1 - x[..., 3:]); x[..., 3] = 1; tiles.append(x); bpy.data.images.remove(im)
    g = np.concatenate([np.concatenate(tiles[5:], 1), np.concatenate(tiles[:5], 1)], 0); im = bpy.data.images.new("sheet", g.shape[1], g.shape[0]); im.pixels.foreach_set(g.ravel()); im.filepath_raw = os.path.join(SHOTS, "sheet_tripo.png"); im.file_format = 'PNG'; im.save(); bpy.data.images.remove(im)
    for pb in arm.pose.bones: pb.matrix_basis = Matrix.Identity(4)
    arm.hide_render = False

# ---------- export, front on Godot -Z ----------
for o in (arm, low): o.parent = None; o.matrix_world = Matrix.Rotation(math.pi, 4, 'Z') @ o.matrix_world
bpy.context.view_layer.update(); kit.apply_transforms([arm, low]); low.parent = arm
if TIER:
    bpy.ops.export_scene.gltf(filepath=os.path.join(REPO, "tools/blender/sources/skinned", f"{NAME}_{TIER}.glb"), export_format="GLB", export_yup=True,
                              export_animations=False, export_image_format="JPEG", export_jpeg_quality=92)
    print("TIER", TIER, tris(low)); sys.exit(0)
kit.export_glb(os.path.join(DST, NAME + ".glb"))
h = arm.matrix_world @ ad.bones["Body"].head_local; shift = Vector((h.x, h.z, -h.y)) - Vector(out["bones"]["Body"]["head"])
for b in out["bones"].values():
    for key in ("head", "tail"): b[key] = rnd(Vector(b[key]) + shift)
for c in out["colliders"].values(): c["origin"] = rnd(Vector(c["origin"]) + shift)
for n, b in out["bones"].items(): h = arm.matrix_world @ ad.bones[n].head_local; assert (Vector((h.x, h.z, -h.y)) - Vector(b["head"])).length < 1e-4, n
with open(os.path.join(DST, NAME + "_colliders.json"), "w") as f: json.dump(out, f, indent=1)
print("EXPORT shift", rnd(shift), "bytes", os.path.getsize(os.path.join(DST, NAME + ".glb")))
