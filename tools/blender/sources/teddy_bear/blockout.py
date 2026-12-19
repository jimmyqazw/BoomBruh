"""Teddy bear Phase B blockout. Run inside Blender; rebuilds only the objects it made itself.
Units m, Z up, faces -Y, feet on Z=0, height 1.18 (ears included). Character left (_L) is +X.
Profiles were measured from the silhouettes of the two reference pictures."""
import bpy, math, os
import numpy as np
from mathutils import Vector, Matrix, Euler
from mathutils.bvhtree import BVHTree

ROOT = bpy.path.abspath("//")          # the .blend lives in this folder
S = 1.18 / 1141.0                     # metres per pixel of the front picture
Z = lambda py: (1186 - py) * S        # front picture row -> height
TAG = "teddy_blockout"

# ---------- scene structure ----------
def coll(name, parent):
    c = bpy.data.collections.get(name) or bpy.data.collections.new(name)
    if c.name not in parent.children: parent.children.link(c)
    return c
scene = bpy.context.scene
scene.unit_settings.system = 'METRIC'; scene.unit_settings.scale_length = 1.0
root = coll("TeddyBear", scene.collection)
REF, MESH, RIG, PHY, PRE = [coll(n, root) for n in ("References", "Mesh", "Rig", "Physics", "Presentation")]
BODY, MUZ, NOSE, BELLY, EYES, STITCH = [coll(n, MESH) for n in
    ("Body_Mesh", "Muzzle", "Nose", "Belly_Patch", "Eyes", "Stitching")]
for o in [o for o in bpy.data.objects if o.get(TAG)]:
    bpy.data.objects.remove(o, do_unlink=True)
for m in [m for m in bpy.data.meshes if m.users == 0 and m.get(TAG)]:
    bpy.data.meshes.remove(m)

def material(name, rgb, rough=0.9, alpha=1.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Alpha"].default_value = alpha
    m.diffuse_color = (*rgb, alpha)
    return m
BROWN = material("BLK_Brown", (0.235, 0.085, 0.035))
TAN = material("BLK_LightBrown", (0.66, 0.36, 0.14))
DARK = material("BLK_DarkBrown", (0.045, 0.018, 0.012))
EYEW = material("BLK_EyeBase", (0.72, 0.68, 0.65), 0.35)
PUPIL = material("BLK_Pupil", (0.006, 0.006, 0.007), 0.15)
DOME = material("BLK_ClearPlastic", (.25, .25, .25), 0.05, 0.07)
DOME.surface_render_method = 'BLENDED'

def add(name, verts, faces, mat, col, origin=(0, 0, 0)):
    me = bpy.data.meshes.new(name); me[TAG] = 1
    o0 = Vector(origin)
    me.from_pydata([Vector(v) - o0 for v in verts], [], faces); me.validate(); me.update()
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    me.materials.append(mat)
    o = bpy.data.objects.new(name, me); o[TAG] = 1; o.location = o0
    col.objects.link(o)
    return o

def cubic(xs, ys, x):
    """Monotone cubic through the table, so a profile never overshoots the measured points."""
    xs, ys = np.asarray(xs, float), np.asarray(ys, float)
    h = np.diff(xs); d = np.diff(ys) / h
    m = np.zeros(len(xs)); m[0], m[-1] = d[0], d[-1]
    for i in range(1, len(xs) - 1):
        m[i] = 0 if d[i-1] * d[i] <= 0 else 2 * d[i-1] * d[i] / (d[i-1] + d[i])
    i = np.clip(np.searchsorted(xs, x) - 1, 0, len(h) - 1)
    t = (x - xs[i]) / h[i]
    return ((2*t**3 - 3*t**2 + 1) * ys[i] + (t**3 - 2*t**2 + t) * h[i] * m[i]
            + (-2*t**3 + 3*t**2) * ys[i+1] + (t**3 - t**2) * h[i] * m[i+1])

def loft(table, rings, seg, power=2.0):
    """table rows: z, x_min, x_max, y_front, y_back (bottom to top). First/last row are the poles.
    Widths are interpolated as squares near the poles, which gives rounded ends instead of cones."""
    t = np.asarray(table, float)
    z0, z1 = t[0, 0], t[-1, 0]
    u = 0.5 - 0.5 * np.cos(np.linspace(0, math.pi, rings + 2))[1:-1]
    zs = z0 + (z1 - z0) * u
    cx, cy = (t[:, 1] + t[:, 2]) / 2, (t[:, 3] + t[:, 4]) / 2
    rx2, ry2 = ((t[:, 2] - t[:, 1]) / 2) ** 2, ((t[:, 4] - t[:, 3]) / 2) ** 2
    verts = [(cx[0], cy[0], z0)]
    for z in zs:
        x0, y0 = cubic(t[:, 0], cx, z), cubic(t[:, 0], cy, z)
        rx, ry = math.sqrt(max(cubic(t[:, 0], rx2, z), 1e-8)), math.sqrt(max(cubic(t[:, 0], ry2, z), 1e-8))
        for k in range(seg):
            a = 2 * math.pi * k / seg; c, s = math.cos(a), math.sin(a)
            verts.append((x0 + rx * math.copysign(abs(c) ** (2 / power), c),
                          y0 + ry * math.copysign(abs(s) ** (2 / power), s), z))
    verts.append((cx[-1], cy[-1], z1))
    n = len(verts) - 1; faces = []
    for k in range(seg):
        k2 = (k + 1) % seg
        faces.append((0, 1 + k2, 1 + k))
        for r in range(rings - 1):
            a, b = 1 + r * seg, 1 + (r + 1) * seg
            faces.append((a + k, a + k2, b + k2, b + k))
        a = 1 + (rings - 1) * seg
        faces.append((a + k, a + k2, n))
    return verts, faces

def ellipsoid(center, radii, rot=(0, 0, 0), seg=24, rings=14, shape=None):
    R = Euler([math.radians(a) for a in rot]).to_matrix(); c = Vector(center)
    verts, faces = loft([(-1, 0, 0, 0, 0), (-.6, -.8, .8, -.8, .8), (0, -1, 1, -1, 1), (.6, -.8, .8, -.8, .8), (1, 0, 0, 0, 0)], rings, seg)
    out = []
    for x, y, z in verts:
        n = Vector((x, y, z)).normalized()
        p = Vector((n.x * radii[0], n.y * radii[1], n.z * radii[2]))
        if shape: p = shape(p, n)
        out.append(c + R @ p)
    return out, faces

# ---------- torso ----------
tw = [(1125, 0), (1112, 150), (1090, 215), (1064, 248), (1034, 267), (1000, 281), (945, 292), (900, 287), (840, 272),
      (780, 254), (720, 243), (660, 231), (600, 221), (540, 215), (490, 219), (450, 190), (410, 0)]
td = [(0.06, 0, 0), (.075, -.120, .105), (.10, -.150, .132), (.126, -.176, .158), (.157, -.203, .188), (.19, -.230, .220), (.25, -.262, .256), (.30, -.276, .270),
      (.36, -.282, .274), (.42, -.280, .268), (.48, -.270, .254), (.54, -.248, .238), (.60, -.219, .222),
      (.66, -.192, .211), (.72, -.183, .212), (.765, -.16, .19), (.81, 0.01, 0.01)]
dz = [d[0] for d in td]
torso = []
for py, hw in tw:
    z = Z(py)
    f, b = np.interp(z, dz, [d[1] for d in td]), np.interp(z, dz, [d[2] for d in td])
    if hw == 0: f = b = 0.0
    torso.append((z, -hw * S, hw * S, f, b))
v, f = loft(torso, 56, 72, 2.04)
body = add("Blockout_Body", v, f, BROWN, BODY)

# ---------- head ----------
hw = [(560, 0), (530, 190), (494, 216), (464, 229), (434, 241), (404, 248), (374, 248), (344, 244), (314, 234), (284, 219),
      (254, 201), (224, 181), (194, 157), (164, 136), (134, 104), (117, 66), (108, 0)]
hd = [(.64, 0, 0), (.68, -.16, .175), (.715, -.180, .205), (.75, -.186, .226), (.80, -.194, .245), (.86, -.190, .252), (.92, -.176, .245), (.97, -.150, .226),
      (1.02, -.118, .190), (1.05, -.094, .166), (1.08, -.066, .132), (1.104, -.028, .086), (1.115, .02, .02)]
dz = [d[0] for d in hd]
head = []
for py, w in hw:
    z = Z(py)
    a, b = np.interp(z, dz, [d[1] for d in hd]), np.interp(z, dz, [d[2] for d in hd])
    if w == 0: a = b = 0.02
    head.append((z, -w * S, w * S, a, b))
v, f = loft(head, 26, 40, 2.08)
add("Blockout_Head", v, f, BROWN, BODY, (0, 0.02, 0.70))

# ---------- limbs (mirrored) ----------
def both(name, verts, faces, mat, col, origin):
    add(name + "_L", verts, faces, mat, col, origin)
    add(name + "_R", [(-x, y, z) for x, y, z in verts], [tuple(reversed(q)) for q in faces], mat, col,
        (-origin[0], origin[1], origin[2]))

ARM_Y = 0.014
arm = [(929, 944, 944, 0), (922, 917, 972, .040), (909, 899, 994, .066), (882, 882, 1014, .087), (852, 874, 1026, .097), (818, 869, 1028, .103),
       (784, 863, 1026, .105), (734, 852, 1011, .104), (684, 838, 988, .101), (644, 824, 963, .097), (604, 806, 935, .090),
       (564, 785, 904, .080), (530, 764, 877, .068), (505, 764, 850, .050), (486, 800, 800, 0)]
cx = 617
v, f = loft([(Z(y), (a - cx) * S, (b - cx) * S, ARM_Y - d, ARM_Y + d) for y, a, b, d in arm], 24, 24, 2.15)
both("Blockout_Arm", v, f, BROWN, BODY, (0.205, ARM_Y, 0.66))

LEG_X, LEG_Y = 0.154, -0.032
leg = [(0.0, 0, 0, 0), (.0015, .088, -.105, .100), (.010, .105, -.126, .118), (.030, .115, -.134, .128), (.055, .1165, -.135, .129), (.080, .113, -.133, .127),
       (.105, .108, -.122, .124), (.135, .103, -.115, .120), (.17, .085, -.10, .10), (.20, 0, 0, 0)]
v, f = loft([(z, LEG_X - w, LEG_X + w, LEG_Y + a, LEG_Y + b) for z, w, a, b in leg], 18, 28, 2.35)
both("Blockout_Leg", v, f, BROWN, BODY, (LEG_X, LEG_Y, 0.13))

def ear_shape(p, n):
    if n.y < 0:                       # shallow dish with a rounded rim on the front face
        r = math.hypot(n.x, n.z)
        p.y += 0.034 * max(0.0, 1 - (r / 0.78) ** 2)
    return p
v, f = ellipsoid((.203, .066, 1.0675), (.109, .074, .1125), (-4, 0, 14), 28, 18, ear_shape)
both("Blockout_Ear", v, f, BROWN, BODY, (.15, .062, 1.0))

# ---------- face ----------
def muzzle_shape(p, n):
    if n.z < 0: p.x *= 1 + 0.05 * -n.z
    if n.y < 0: p.z -= 0.010 * (1 - abs(n.z)) * (-n.y)      # fuller below, like the picture
    return p
v, f = ellipsoid((0, -.196, .825), (.110, .092, .082), (4, 0, 0), 32, 18, muzzle_shape)
add("Blockout_Muzzle", v, f, TAN, MUZ, (0, -.196, .825))
def nose_shape(p, n):
    p.x *= 1 + 0.16 * n.z             # wider on top: soft upside-down triangle
    return p
v, f = ellipsoid((0, -.266, .858), (.049, .038, .041), (-16, 0, 0), 24, 14, nose_shape)
add("Blockout_Nose", v, f, DARK, NOSE, (0, -.266, .858))

def eye(side, look):
    c = Vector((side * .0655, -.156, .948)); rot = (-12, 0, side * 14)
    R = Euler([math.radians(a) for a in rot]).to_matrix(); n = "L" if side > 0 else "R"
    v, f = ellipsoid(c, (.0605, .030, .0605), rot, 28, 12)
    add("Blockout_EyeBase_" + n, v, f, EYEW, EYES, c)
    pc = c + R @ Vector((look[0], -.031, look[1]))
    v, f = ellipsoid(pc, (.037, .012, .033), rot, 24, 10)
    add("Blockout_Pupil_" + n, v, f, PUPIL, EYES, pc)
    v, f = ellipsoid(c, (.0645, .056, .0645), rot, 28, 14)
    add("Blockout_EyeDome_" + n, v, f, DOME, EYES, c)
eye(1, (.004, -.015)); eye(-1, (.005, -.020))

# ---------- belly patch: an egg-shaped sheet wrapped on the torso ----------
bvh = BVHTree.FromObject(body, bpy.context.evaluated_depsgraph_get())
top, bot, mid = Z(572), Z(1067), Z(835)
N, M = 16, 72
rows = []
def on_torso(x, z, off):
    hit = bvh.ray_cast(Vector((x, -1, z)), Vector((0, 1, 0)))
    return hit[0] + hit[1] * off if hit[0] else None
front, back = [], []
for r in range(N + 1):
    k = r / N
    for j in range(M if r else 1):
        a = 2 * math.pi * j / M
        zr = (top - mid) if math.sin(a) > 0 else (mid - bot)
        x, z = .221 * k * math.cos(a), mid + zr * k * math.sin(a)
        lift = .008 - .0045 * max(0, (k - .80) / .20) ** 2.5
        front.append(on_torso(x, z, lift)); back.append(on_torso(x, z, -.004))
idx = lambda r, j: 0 if r == 0 else 1 + (r - 1) * M + j % M
faces = []
for j in range(M):
    faces.append((0, idx(1, j), idx(1, j + 1)))
    for r in range(1, N): faces.append((idx(r, j), idx(r + 1, j), idx(r + 1, j + 1), idx(r, j + 1)))
assert all(p is not None for p in front)
nf = len(front); verts = front + [back[idx(N, j)] for j in range(M)]
for j in range(M): faces.append((idx(N, j), nf + j, nf + (j + 1) % M, idx(N, j + 1)))
add("Blockout_BellyPatch", verts, faces, TAN, BELLY)

# ---------- references (empties: never rendered or exported as meshes) ----------
def ref(name, file, size, loc, rot):
    im = bpy.data.images.load(ROOT + "references/" + file, check_existing=True)
    if not im.packed_file: im.pack()
    e = bpy.data.objects.new(name, None); e[TAG] = 1
    e.empty_display_type = 'IMAGE'; e.data = im; e.empty_display_size = size
    e.location = loc; e.rotation_euler = rot; e.hide_render = True
    REF.objects.link(e)
ref("Reference_Front", "reference_front.webp", 1254 * S, ((627 - 617) * S, 1.2, (1186 - 627) * S), (math.pi / 2, 0, 0))
ref("Reference_Oblique", "reference_oblique.webp", 1312 * .00104, (-1.2, (600 - 588) * .00104, (1225 - 656) * .00104), (math.pi / 2, 0, math.pi / 2))

# ---------- presentation ----------
light_col, = [coll("Lighting", PRE)]
def cam(name, yaw, dist=5.0, lens=110, height=.60, aim=.59):
    """yaw 0 = front, 90 = the bear's left side (+X)."""
    d = bpy.data.cameras.new(name); o = bpy.data.objects.new(name, d); o[TAG] = 1
    a = math.radians(yaw); o.location = (dist * math.sin(a), -dist * math.cos(a), height)
    o.rotation_euler = (Vector((0, 0, aim)) - o.location).to_track_quat('-Z', 'Y').to_euler()
    d.lens = lens; PRE.objects.link(o); return o
cam("Camera_Front", 0); cam("Camera_Side", 90); cam("Camera_Back", 180); cam("Camera_ThreeQuarter", 40, height=1.2)
cam("Camera_MatchFront", -4); cam("Camera_MatchOblique", 73, height=.75)
def area(name, loc, size, power):
    l = bpy.data.lights.new(name, 'AREA'); l.size = size; l.energy = power
    o = bpy.data.objects.new(name, l); o[TAG] = 1; o.location = loc
    o.rotation_euler = (Vector((0, 0, .6)) - o.location).to_track_quat('-Z', 'Y').to_euler()
    light_col.objects.link(o)
area("Light_Key", (-1.8, -2.6, 2.6), 1.6, 85); area("Light_Fill", (2.6, -1.4, 1.6), 2.5, 18); area("Light_Back", (.6, 2.8, 2.4), 2.0, 45)
g = 6.0
add("Ground", [(-g, -g, 0), (g, -g, 0), (g, g, 0), (-g, g, 0)], [(0, 1, 2, 3)], material("BLK_Ground", (.9, .9, .9)), PRE)
w = scene.world or bpy.data.worlds.new("World"); scene.world = w; w.use_nodes = True
bg = next(n for n in w.node_tree.nodes if n.type == "BACKGROUND")
bg.inputs[0].default_value = (1, 1, 1, 1)
lp = next((n for n in w.node_tree.nodes if n.type == "LIGHT_PATH"), None) or w.node_tree.nodes.new("ShaderNodeLightPath")
mr = next((n for n in w.node_tree.nodes if n.type == "MAP_RANGE"), None) or w.node_tree.nodes.new("ShaderNodeMapRange")
mr.inputs["To Min"].default_value, mr.inputs["To Max"].default_value = .28, 1.0   # dim fill light, white backdrop
w.node_tree.links.new(lp.outputs["Is Camera Ray"], mr.inputs["Value"])
w.node_tree.links.new(mr.outputs["Result"], bg.inputs[1])
bpy.data.objects["Ground"].hide_render = True
scene.view_settings.view_transform = 'Standard'
scene.camera = bpy.data.objects["Camera_Front"]
bpy.context.view_layer.update()
parts = [o for o in MESH.all_objects]
co = np.array([o.matrix_world @ v.co for o in parts for v in o.data.vertices])
print("parts", len(parts), "bbox", co.min(0).round(3), co.max(0).round(3), "tris", sum(len(p.vertices) - 2 for o in parts for p in o.data.polygons))
