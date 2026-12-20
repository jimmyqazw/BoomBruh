"""Plush water buffalo Phase B blockout. Run inside Blender with plush_cow.blend open; rebuilds only the objects it made itself.
Units m, Z up, faces -Y, feet on Z=0, height 1.18 to the horn tops. Character left (_L) is +X.
Profiles were measured from the two reference pictures. The second picture is taken about 15 degrees
in front of a true side view and slightly from above, so depths are recovered by removing that turn (see depth())."""
import bpy, math, os
import numpy as np
from mathutils import Vector, Matrix, Euler
from mathutils.bvhtree import BVHTree
from mathutils.geometry import delaunay_2d_cdt

ROOT = bpy.path.abspath("//")          # the .blend lives in this folder
S = 1.18 / 1074.0                     # metres per pixel, front picture
S2 = S * .970                         # metres per pixel, second picture
CX, SX0 = 597, 580                    # pixel column of x = 0 (front) and of y = 0 (second)
Z = lambda py: (1195 - py) * S        # front picture row -> height
ROW = lambda r2: 150 + (r2 - 135) * .970   # second picture row -> front picture row
TURN = math.radians(15)
TAG = "cow_blockout"

def depth(left, right, half_w):
    """Front and back y of a cross-section from its left/right pixels in the second picture."""
    h = (right - left) / 2 * S2; c = ((left + right) / 2 - SX0) * S2 / math.cos(TURN)
    d = math.sqrt(max(h * h - (half_w * math.sin(TURN)) ** 2, 1e-6)) / math.cos(TURN)
    return c - d, c + d

# ---------- scene structure ----------
def coll(name, parent):
    c = bpy.data.collections.get(name) or bpy.data.collections.new(name)
    if c.name not in parent.children: parent.children.link(c)
    return c
scene = bpy.context.scene
scene.unit_settings.system = 'METRIC'; scene.unit_settings.scale_length = 1.0
root = coll("PlushWaterBuffalo", scene.collection)
REF, MESH, RIG, PHY, PRE = [coll(n, root) for n in ("References", "Mesh", "Rig", "Physics", "Presentation")]
BODY, HORN, EAR, MUZZLE, NOSE, BELLY, TAIL, EYES, STITCH = [coll(n, MESH) for n in
    ("Body_Mesh", "Horns", "Ears", "Muzzle", "Nostrils", "Belly_Patch", "Tail", "Eyes", "Stitching")]
for o in [o for o in bpy.data.objects if o.get(TAG)]:
    bpy.data.objects.remove(o, do_unlink=True)
for d in (bpy.data.meshes, bpy.data.cameras, bpy.data.lights):
    for m in [m for m in d if m.users == 0]: d.remove(m)

def srgb(h):
    c = [int(h[i:i+2], 16) / 255 for i in (1, 3, 5)]
    return tuple(x / 12.92 if x <= .04045 else ((x + .055) / 1.055) ** 2.4 for x in c)
def material(name, rgb, rough=0.9, alpha=1.0):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*rgb, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Alpha"].default_value = alpha
    m.diffuse_color = (*rgb, alpha)
    return m
BROWN = material("BLK_WarmBrown", srgb("#A8754D"))
CARAMEL = material("BLK_LightCaramel", srgb("#E0AC73"))
MUZ = material("BLK_Muzzle", srgb("#DDA66D"))
EARIN = material("BLK_EarInner", srgb("#D5A06A"))
CREAM = material("BLK_HornCream", srgb("#F0CB95"))
DARK = material("BLK_TailTuft", srgb("#654632"))
NOSTRIL = material("BLK_Nostril", srgb("#68432C"))
THREAD = material("BLK_Stitch", srgb("#92613F"))
EYEW = material("BLK_EyeBase", srgb("#E8E2DC"), 0.35)
PUPIL = material("BLK_Pupil", srgb("#242222"), 0.15)
DOME = material("BLK_ClearPlastic", (.40, .40, .42), 0.05, 0.06)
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
    prof = np.array([[cubic(t[:, 0], q, z) for q in (cx, cy, rx2, ry2)] for z in zs])
    for _ in range(rings // 5):           # iron out curvature jumps between measured rows
        prof[2:-2] = (prof[1:-3] + 2 * prof[2:-2] + prof[3:-1]) / 4
    for z, (x0, y0, a2, b2) in zip(zs, prof):
        rx, ry = math.sqrt(max(a2, 1e-8)), math.sqrt(max(b2, 1e-8))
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

# ---------- torso: front row, half width, left/right pixel in the second picture ----------
def stack(rows):
    out = []
    for py, w, l, r in rows:
        f, b = depth(l, r, w * S) if w else (((l + r) / 2 - SX0) * S2,) * 2
        out.append((Z(py), -w * S, w * S, f, b))
    return out
torso = stack([(1130, 0, 590, 590), (1126, 90, 510, 670), (1116, 160, 465, 705), (1102, 204, 436, 726), (1086, 228, 416, 727), (1067, 242, 400, 745), (1047, 254, 378, 770),
    (1028, 264, 362, 785), (1009, 272, 348, 805), (989, 278, 337, 817), (970, 282, 328, 828), (931, 287, 311, 843), (892, 287, 302, 852),
    (853, 282, 297, 857), (814, 274, 296, 858), (776, 263, 298, 854), (737, 250, 306, 848), (698, 236, 319, 838), (659, 220, 343, 819),
    (620, 206, 376, 799), (582, 196, 408, 781), (562, 192, 419, 770), (545, 188, 420, 762), (520, 165, 430, 740), (495, 115, 480, 690), (480, 0, 585, 585)])
v, f = loft(torso, 56, 72, 2.05)
body = add("Blockout_Body", v, f, BROWN, BODY)

# ---------- head: wide rounded square from the front, full at the back ----------
head = stack([(584, 0, 580, 580), (570, 120, 470, 690), (552, 165, 420, 725), (536, 192, 405, 750), (518, 204, 399, 760), (500, 213, 399, 766), (480, 220, 401, 780), (450, 225, 403, 794),
    (420, 224, 403, 802), (380, 217, 401, 806), (340, 207, 399, 803), (300, 195, 400, 789), (268, 183, 409, 776), (240, 170, 428, 756), (214, 153, 448, 733), (194, 133, 470, 710),
    (176, 107, 498, 680), (162, 77, 524, 648), (154, 45, 550, 615), (150, 0, 580, 580)])
v, f = loft(head, 36, 60, 2.15)
headob = add("Blockout_Head", v, f, BROWN, BODY, (0, 0.0, Z(540)))

# ---------- limbs (mirrored) ----------
def both(name, verts, faces, mat, col, origin):
    add(name + "_L", verts, faces, mat, col, origin)
    add(name + "_R", [(-x, y, z) for x, y, z in verts], [tuple(reversed(q)) for q in faces], mat, col,
        (-origin[0], origin[1], origin[2]))
# row, inner and outer half distance from the centre line (px), half depth (px)
arm = [(927, 313, 313, 0), (918, 285, 343, 54), (900, 264, 361, 82), (880, 254, 372, 99), (860, 246, 377, 111), (820, 234, 379, 123), (780, 220, 374, 129), (740, 207, 360, 130),
       (700, 194, 341, 128), (660, 183, 319, 122), (620, 174, 291, 111), (600, 169, 274, 103), (580, 164, 254, 90), (565, 162, 237, 74), (550, 166, 222, 52), (540, 170, 209, 30), (533, 189, 189, 0)]
ARM_Y = -.002
v, f = loft([(Z(y), a * S, b * S, ARM_Y - d * S2, ARM_Y + d * S2) for y, a, b, d in arm], 32, 28, 2.1)
both("Blockout_Arm", v, f, BROWN, BODY, (.235, ARM_Y, Z(590)))

LEG_X, LEG_Y = 133.5 * S, -.033
v, f = loft([(0, LEG_X, LEG_X, LEG_Y, LEG_Y)] + [(z, LEG_X - w, LEG_X + w, LEG_Y - d, LEG_Y + d) for z, w, d in
    ((.0015, .078, .094), (.010, .098, .117), (.026, .114, .134), (.046, .121, .141), (.066, .1205, .139), (.088, .117, .132), (.106, .105, .117), (.119, .076, .084))]
    + [(.127, LEG_X, LEG_X, LEG_Y, LEG_Y)], 22, 36, 2.4)
both("Blockout_Foot", v, f, BROWN, BODY, (LEG_X, LEG_Y, .10))
v, f = ellipsoid((LEG_X, -.006, .135), (.103, .118, .080), seg=32, rings=16)
both("Blockout_Leg", v, f, BROWN, BODY, (LEG_X, .004, .15))

# ---------- tube with changing thickness (tail) ----------
def tube(P, RAD, seg=24, per=6, cap=7, relax=6, flat=1.0):
    """Smooth tube through the points P with radius RAD; round caps; the cross-section frame is carried along without twist.
    flat scales the second cross-section axis."""
    P = [Vector(p) for p in P]; t = np.arange(len(P)); u = np.linspace(0, len(P) - 1, (len(P) - 1) * per + 1)
    C = np.stack([cubic(t, [p[i] for p in P], u) for i in range(3)], 1); r = cubic(t, RAD, u)
    for _ in range(relax):
        C[1:-1] = (C[:-2] + 2 * C[1:-1] + C[2:]) / 4; r[1:-1] = (r[:-2] + 2 * r[1:-1] + r[2:]) / 4
    T = np.gradient(C, axis=0); T /= np.linalg.norm(T, axis=1)[:, None]
    rows = []
    for k in range(cap, 0, -1): a = math.pi / 2 * k / (cap + 1); rows.append((C[0] - T[0] * r[0] * math.sin(a), T[0], r[0] * math.cos(a)))
    rows += list(zip(C, T, r))
    for k in range(1, cap + 1): a = math.pi / 2 * k / (cap + 1); rows.append((C[-1] + T[-1] * r[-1] * math.sin(a), T[-1], r[-1] * math.cos(a)))
    vs, fs = [], []; T0 = Vector(rows[0][1]); A = T0.cross(Vector((0, 0, 1)))
    A = A.normalized() if A.length > .1 else Vector((1, 0, 0))
    for c, tt, q in rows:
        tt = Vector(tt); A = (A - tt * A.dot(tt)).normalized(); B = tt.cross(A)
        vs += [Vector(c) + (A * math.cos(w) * flat + B * math.sin(w)) * q for w in np.linspace(0, 2 * math.pi, seg, endpoint=False)]
    n = len(rows); vs += [Vector(C[0] - T[0] * r[0]), Vector(C[-1] + T[-1] * r[-1])]
    for k in range(seg):
        j = (k + 1) % seg; fs += [(len(vs) - 2, j, k), (len(vs) - 1, (n - 1) * seg + k, (n - 1) * seg + j)]
        fs += [(i * seg + k, i * seg + j, (i + 1) * seg + j, (i + 1) * seg + k) for i in range(n - 1)]
    return vs, fs

# ---------- horns: each row is one cross-section ----------
# inner (concave) edge and outer edge as half distance, row (front picture); centre y and depth radius in metres (second picture)
horn = [(124, 228, 124, 244, -.056, .012), (127, 209, 126, 263, -.055, .040), (136, 199, 133, 275, -.052, .058), (155, 198, 150, 285, -.044, .066), (185, 205, 180, 299, -.028, .069), (214, 213, 211, 315, -.002, .070), (235, 213, 248, 331, .032, .071),
        (247, 206, 294, 337, .064, .071), (253, 195, 344, 314, .088, .068), (253, 182, 370, 265, .101, .063), (248, 170, 370, 221, .105, .057), (242, 159, 356, 183, .104, .049),
        (235, 149, 331, 152, .099, .040), (231, 140, 303, 133, .093, .030), (230, 133, 272, 123, .086, .019), (233, 127, 250, 121, .082, .008)]
def horn_mesh(per=5, seg=36):
    h = np.array(horn, float); t = np.arange(len(h)); u = np.linspace(0, len(h) - 1, (len(h) - 1) * per + 1)
    q = np.stack([cubic(t, h[:, i], u) for i in range(6)], 1)
    for _ in range(4): q[1:-1] = (q[:-2] + 2 * q[1:-1] + q[2:]) / 4
    I = np.stack([q[:, 0] * S, q[:, 4], Z(q[:, 1])], 1); O = np.stack([q[:, 2] * S, q[:, 4], Z(q[:, 3])], 1)
    C = (I + O) / 2; T = np.gradient(C, axis=0); vs, fs = [], []
    for c, o, tt, d in zip(C, O, T, q[:, 5]):
        A = Vector(o - c); B = Vector(tt).cross(A).normalized() * d
        vs += [Vector(c) + A * math.cos(w) + B * math.sin(w) for w in np.linspace(0, 2 * math.pi, seg, endpoint=False)]
    n = len(C); vs += [Vector(C[0]), Vector(C[-1]) + Vector(T[-1]).normalized() * .004]
    for k in range(seg):
        m = (k + 1) % seg; fs += [(len(vs) - 2, m, k), (len(vs) - 1, (n - 1) * seg + k, (n - 1) * seg + m)]
        fs += [(a * seg + k, a * seg + m, (a + 1) * seg + m, (a + 1) * seg + k) for a in range(n - 1)]
    return vs, fs
v, f = horn_mesh()
both("Blockout_Horn", v, f, CREAM, HORN, (150 * S, -.025, Z(243)))

# ---------- ears: leaf with a fold; upper front and the back are brown, the lower front is light ----------
def ear():
    a, b = Vector((.195, -.035, Z(379))), Vector((.376, .120, Z(426)))
    L = b - a; Ln = L.normalized(); W = (Vector((0, 0, 1)) - Ln * Ln.z).normalized(); N = Ln.cross(W)
    if N.y > 0: N = -N
    ts = .5 - .5 * np.cos(np.linspace(0, math.pi, 26)[1:-1])
    wid = lambda t: .068 * math.sqrt(max(0, cubic([0, .08, .35, .6, .8, .92, 1], [.40, .50, .80, 1.0, .78, .37, 0], t)))
    seg = 40; fold = math.radians(14); vs = []
    phis = [fold - 2 * math.pi * k / seg for k in range(seg)]
    for t in ts:
        w = float(wid(t)); c = a + L * t + W * .004 * math.sin(math.pi * t)
        for p in phis:
            d = (p + math.pi) % (2 * math.pi) - math.pi; h = .030 * min(1, w / .045)
            if math.cos(p) > 0:
                h *= 1.0 if d > fold else 1 - .38 * min(1, (w / .055) ** 2)                       # light lining lies lower than the brown edge
                h *= 1 - .45 * min(1, (w / .055) ** 3) * math.exp(-((d - fold) / .16) ** 2)     # groove along the fold
            vs.append(c + W * w * math.sin(p) + N * h * math.cos(p))
    n = len(ts); vs += [a, b]; fs, mats = [], []
    for k in range(seg):
        j = (k + 1) % seg; m = 1 if (k + .5) * 360 / seg < 108 else 0
        for i in range(n - 1): fs.append((i * seg + k, i * seg + j, (i + 1) * seg + j, (i + 1) * seg + k)); mats.append(m)
        fs.append((n * seg, j, k)); mats.append(m); fs.append((n * seg + 1, (n - 1) * seg + k, (n - 1) * seg + j)); mats.append(m)
    q = fs[0]; nr = (vs[q[1]] - vs[q[0]]).cross(vs[q[2]] - vs[q[0]])
    if nr.dot(vs[q[0]] - (a + L * ts[0])) < 0: fs = [tuple(reversed(q)) for q in fs]
    return vs, fs, mats, a
v, f, mi, o = ear()
both("Blockout_Ear", v, f, BROWN, EAR, o)
for n in "LR":
    me = bpy.data.objects["Blockout_Ear_" + n].data; me.materials.append(EARIN); me.polygons.foreach_set("material_index", mi)

# ---------- tail: thin stem and a drop-shaped tuft; column, row (second picture), radius px ----------
def back(pts): return [(0, (u - SX0) * S2 / math.cos(TURN), Z(ROW(r) + 33)) for u, r, _ in pts], [q * S2 for *_, q in pts]
stem = [(785, 975, 22), (815, 970, 19), (840, 959, 16), (862, 943, 15), (880, 926, 14)]
_s = .5 - .5 * np.cos(np.linspace(0, math.pi, 22)[1:-1])     # drop: fullest just below the middle, rounded tip
tuft = [(866 + 78 * q + 8 * math.sin(math.pi * q), 936 - 80 * q + 6 * math.sin(math.pi * q), 44 * math.sin(math.pi * q ** .85) ** .68) for q in _s]
v, f = tube(*back(stem), seg=20, relax=3); add("Blockout_TailStem", v, f, BROWN, TAIL, back(stem)[0][1])
v, f = tube(*back(tuft), seg=28, per=1, cap=0, relax=0); add("Blockout_TailTuft", v, f, DARK, TAIL, back(tuft)[0][0])

# ---------- belly fabric: outline from the front picture, wrapped on the surface below ----------
bvhs = [BVHTree.FromObject(o, bpy.context.evaluated_depsgraph_get()) for o in (body, headob)]
bpy.context.view_layer.update()
def surface(x, z, trees):
    best = None
    for o, t in zip((body, headob), bvhs):
        if o not in trees: continue
        p = o.matrix_world.translation; hit = t.ray_cast(Vector((x, -1, z)) - p, Vector((0, 1, 0)))
        if hit[0] and (best is None or hit[0].y + p.y < best[0].y): best = (hit[0] + p, hit[1])
    return best
def resample(poly, step):
    p = np.array(poly, float); q = np.vstack([p, p[:1]]); s = np.r_[0, np.cumsum(np.hypot(*np.diff(q, axis=0).T))]
    n = int(s[-1] / step); t = np.linspace(0, s[-1], n, endpoint=False)
    return [(np.interp(u, s, q[:, 0]), np.interp(u, s, q[:, 1])) for u in t]
def smooth(poly, rounds=3):
    p = np.array(poly)
    for _ in range(rounds): p = (np.roll(p, 1, 0) + 2 * p + np.roll(p, -1, 0)) / 4
    return p
def patch(name, half, col, trees, lift, step=.010):
    """half: outline of the +X half in pixels (distance from the middle, row), from top middle to bottom middle."""
    pts = [(x * S, Z(y)) for x, y in half]; poly = pts + [(-x, z) for x, z in reversed(pts) if x > 1e-6]
    edge = smooth(resample(poly, step), 4); n = len(edge)
    inner = []
    for z in np.arange(edge[:, 1].min(), edge[:, 1].max(), step):
        for x in np.arange(-.30, .301, step): inner.append((x, z))
    def inside(p):
        c = False
        for i in range(n):
            a, b = edge[i], edge[i - 1]
            if (a[1] > p[1]) != (b[1] > p[1]) and p[0] < (b[0] - a[0]) * (p[1] - a[1]) / (b[1] - a[1]) + a[0]: c = not c
        return c
    inner = [p for p in inner if np.min(np.hypot(edge[:, 0] - p[0], edge[:, 1] - p[1])) > step * .6 and inside(p)]
    co, _, fc, *_ = delaunay_2d_cdt([Vector(p) for p in edge] + [Vector(p) for p in inner], [], [list(range(n))], 1, 1e-6)
    assert len(co) == n + len(inner)
    out, back = [], []
    for i, p in enumerate(co):
        h = surface(p.x, p.y, trees); assert h, (name, p)
        d = min(np.min(np.hypot(edge[:, 0] - p.x, edge[:, 1] - p.y)) / .014, 1)
        out.append(h[0] + h[1] * lift * (.35 + .65 * math.sqrt(d * (2 - d))))
        if i < n: back.append(h[0] - h[1] * .006)
    faces = []
    for t in fc:
        a, b, c = (out[i] for i in t); faces.append(tuple(t) if (b - a).cross(c - a).y < 0 else tuple(reversed(t)))
    area = sum(edge[i-1][0] * edge[i][1] - edge[i][0] * edge[i-1][1] for i in range(n))
    for i in range(n):
        j = (i + 1) % n; q = (j, i, len(out) + i, len(out) + j); faces.append(q if area > 0 else tuple(reversed(q)))
    return add(name, out + back, faces, CARAMEL, col)
belly_half = [(0, 564), (32, 567), (62, 579), (92, 600), (114, 620), (131, 640), (154, 680), (174, 720), (187, 760), (197, 800), (202, 840), (203, 880), (199, 920), (189, 960),
              (173, 1000), (147, 1040), (126, 1062), (98, 1085), (60, 1107), (28, 1117), (0, 1119)]
patch("Blockout_BellyPatch", belly_half, BELLY, (body,), .007)
# belly seam marks: position only, real stitches come in Phase D
_p = np.array(belly_half, float); _full = np.vstack([_p, (_p * (-1, 1))[::-1][1:-1]])
_t = np.roll(_full, -1, 0) - np.roll(_full, 1, 0); _t /= np.linalg.norm(_t, axis=1)[:, None]
ring = smooth(resample([(x * S, Z(y)) for x, y in _full + 14 * np.stack([-_t[:, 1], _t[:, 0]], 1)], .0345), 1)
sv, sf = [], []
for i, p in enumerate(ring):
    t = Vector(ring[(i + 1) % len(ring)]) - Vector(ring[i - 1]); t.normalize()
    h = surface(p[0], p[1], (body, headob)); T = Vector((t.x, 0, t.y)); T = (T - h[1] * T.dot(h[1])).normalized(); B = h[1].cross(T)
    M = Matrix((T, B, h[1])).transposed(); c = h[0] + h[1] * .0075
    a, b = ellipsoid((0, 0, 0), (.0095, .0024, .0022), seg=10, rings=6)
    n0 = len(sv); sv += [c + M @ q for q in a]; sf += [tuple(k + n0 for k in q) for q in b]
add("Blockout_BellySeam", sv, sf, THREAD, STITCH)

# ---------- muzzle: one thick cushion with two shallow nostril hollows ----------
mz = [(326, 0, 373), (329, 45, 345), (334, 70, 330), (342, 93, 314), (361, 127, 289), (381, 144, 275), (401, 153, 268), (425, 157, 266), (447, 155, 269), (465, 149, 276), (482, 137, 287),
      (498, 115, 306), (508, 85, 328), (513, 50, 350), (515, 0, 373)][::-1]
v, f = loft(stack([(y, w, l, 746 - l) for y, w, l in mz]), 60, 112, 2.35)
NX, NZ, NA, NB, NT = 84 * S, Z(417), 19 * S, 27 * S, math.radians(12)
def nostril_q(x, z):
    dx, dz = abs(x) - NX, z - NZ; c, s = math.cos(NT), math.sin(NT)
    return math.hypot((dx * c - dz * s) / NA, (dx * s + dz * c) / NB)
def dented(p):
    q = nostril_q(p.x, p.z)
    if p.y > -.22 or q > 1.5: return p
    t = max(0, min(1, (1.5 - q) / 1.05)); return p + Vector((0, .020 * t * t * (3 - 2 * t), 0))
v = [Vector(p) for p in v]; flat_muzzle = BVHTree.FromPolygons(v, f)
muzzle = add("Blockout_Muzzle", [dented(p) for p in v], f, MUZ, MUZZLE, (0, -.17, Z(420)))
for s in (1, -1):                         # dark lining of the hollow
    nv, nf = [], []; R, K = 8, 28; c, sn = math.cos(NT), math.sin(NT)
    for i in range(R + 1):
        for k in range(K):
            a = 2 * math.pi * k / K; q = i / R * .98; lx, lz = NA * q * math.cos(a), NB * q * math.sin(a)
            x, z = NX + lx * c + lz * sn, NZ - lx * sn + lz * c
            h = flat_muzzle.ray_cast(Vector((x, -1, z)), Vector((0, 1, 0)))[0]; p = dented(h) + Vector((0, -.0022 if i < R else .0015, 0))
            nv.append((s * p.x, p.y, p.z))
    for i in range(R):
        for k in range(K): nf.append((i * K + k, i * K + (k + 1) % K, (i + 1) * K + (k + 1) % K, (i + 1) * K + k))
    if s > 0: nf = [tuple(reversed(q)) for q in nf]
    add("Blockout_Nostril_" + ("L" if s > 0 else "R"), nv, nf, NOSTRIL, NOSE, (s * NX, -.30, NZ))

# ---------- googly eyes ----------
def eye(side, look):
    c = Vector((side * .0572, -.172, Z(287))); rot = (-8, 0, side * 24)
    R = Euler([math.radians(a) for a in rot]).to_matrix(); n = "L" if side > 0 else "R"
    v, f = ellipsoid(c, (.0560, .040, .0570), rot, 32, 12)
    add("Blockout_EyeBase_" + n, v, f, EYEW, EYES, c)
    pc = c + R @ Vector((look[0], -.0365, look[1]))
    v, f = ellipsoid(pc, (.0305, .012, .0300), rot, 28, 10)
    add("Blockout_Pupil_" + n, v, f, PUPIL, EYES, pc)
    v, f = ellipsoid(c, (.0585, .060, .0595), rot, 32, 16)
    add("Blockout_EyeDome_" + n, v, f, DOME, EYES, c)
eye(1, (-.0235, -.0165)); eye(-1, (.0225, -.0175))

# ---------- references (empties: never rendered or exported as meshes) ----------
def ref(name, file, size, loc, rot):
    im = bpy.data.images.load(ROOT + "references/" + file, check_existing=True)
    if not im.packed_file: im.pack()
    e = bpy.data.objects.new(name, None); e[TAG] = 1
    e.empty_display_type = 'IMAGE'; e.data = im; e.empty_display_size = size
    e.location = loc; e.rotation_euler = rot; e.hide_render = True
    REF.objects.link(e)
ref("Reference_Front", "reference_front.webp", 1312 * S, ((599.5 - CX) * S, 1.2, (1195 - 656) * S), (math.pi / 2, 0, 0))
ref("Reference_Oblique", "reference_oblique.webp", 1312 * S2, (-1.2, (599.5 - SX0) * S2, (1212 - 656) * S2), (math.pi / 2, 0, math.pi / 2))

# ---------- presentation ----------
light_col, = [coll("Lighting", PRE)]
def cam(name, yaw, dist=12.0, lens=264, height=.60, aim=.59):
    """yaw 0 = front, 90 = the buffalo's left side (+X)."""
    d = bpy.data.cameras.new(name); o = bpy.data.objects.new(name, d); o[TAG] = 1
    a = math.radians(yaw); o.location = (dist * math.sin(a), -dist * math.cos(a), height)
    o.rotation_euler = (Vector((0, 0, aim)) - o.location).to_track_quat('-Z', 'Y').to_euler()
    d.lens = lens; PRE.objects.link(o); return o
cam("Camera_Front", 0); cam("Camera_Side", 90); cam("Camera_Back", 180); cam("Camera_ThreeQuarter", 40, height=2.1)
cam("Camera_MatchFront", 0); cam("Camera_MatchOblique", 75, height=1.9)
def area(name, loc, size, power):
    l = bpy.data.lights.new(name, 'AREA'); l.size = size; l.energy = power
    o = bpy.data.objects.new(name, l); o[TAG] = 1; o.location = loc
    o.rotation_euler = (Vector((0, 0, .6)) - o.location).to_track_quat('-Z', 'Y').to_euler()
    light_col.objects.link(o)
area("Light_Key", (-1.8, -2.6, 2.6), 1.6, 85); area("Light_Fill", (2.6, -1.4, 1.6), 2.5, 48); area("Light_Back", (.6, 2.8, 2.4), 2.0, 45)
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
