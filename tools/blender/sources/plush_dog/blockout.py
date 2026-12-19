"""Plush dog Phase B blockout. Run inside Blender with plush_dog.blend open; rebuilds only the objects it made itself.
Units m, Z up, faces -Y, feet on Z=0, height 1.18. Character left (_L) is +X.
Profiles were measured from the two reference pictures. The second picture is taken about 15 degrees
in front of a true side view and slightly from above, so depths are recovered by removing that turn (see depth())."""
import bpy, math, os
import numpy as np
from mathutils import Vector, Matrix, Euler
from mathutils.bvhtree import BVHTree
from mathutils.geometry import delaunay_2d_cdt

ROOT = bpy.path.abspath("//")          # the .blend lives in this folder
S = 1.18 / 1051.0                     # metres per pixel, front picture
S2 = 1.18 / 1075.0                    # metres per pixel, second picture
CX, SX0 = 596, 583                    # pixel column of x = 0 (front) and of y = 0 (second)
Z = lambda py: (1192 - py) * S        # front picture row -> height
ROW = lambda r2: 141 + (r2 - 146) * .978   # second picture row -> front picture row
TURN = math.radians(15)
TAG = "dog_blockout"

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
root = coll("PlushDog", scene.collection)
REF, MESH, RIG, PHY, PRE = [coll(n, root) for n in ("References", "Mesh", "Rig", "Physics", "Presentation")]
BODY, EAR, MUZZLE, NOSE, BELLY, TAIL, ACC, EYES, STITCH = [coll(n, MESH) for n in
    ("Body_Mesh", "Ears", "Muzzle", "Nose", "Belly_Patch", "Tail", "Accessories", "Eyes", "Stitching")]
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
CARAMEL = material("BLK_Caramel", srgb("#D99B60"))
CREAM = material("BLK_Cream", srgb("#F0D2A8"))
BROWN = material("BLK_DarkBrown", srgb("#70503B"))
RED = material("BLK_Red", srgb("#A9362B"))
GOLD = material("BLK_Gold", srgb("#D99B3D"), 0.45)
THREAD = material("BLK_Stitch", srgb("#8F6238"))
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
torso = stack([(1134, 0, 600, 600), (1128, 100, 500, 695), (1117, 172, 462, 708), (1102, 211, 434, 728), (1086, 228, 415, 745), (1070, 238, 400, 762),
    (1050, 248, 384, 781), (1030, 257, 367, 798), (1010, 265, 353, 813), (990, 271, 340, 826), (970, 275, 330, 836), (950, 278, 321, 843), (920, 279, 317, 848),
    (885, 277, 309, 852), (850, 271, 307, 852), (800, 260, 309, 850), (750, 247, 317, 845), (700, 233, 335, 833), (650, 217, 364, 814),
    (600, 200, 394, 785), (560, 181, 420, 750), (535, 172, 426, 728), (510, 150, 446, 710), (490, 110, 490, 680), (475, 0, 585, 585)])
v, f = loft(torso, 56, 72, 2.05)
body = add("Blockout_Body", v, f, CARAMEL, BODY)

# ---------- head: rounded square from the front, deep from the side ----------
head = stack([(590, 0, 585, 585), (572, 130, 460, 710), (552, 163, 428, 724), (530, 172, 420, 736), (505, 187, 409, 764), (480, 198, 406, 792), (450, 201, 408, 802),
    (400, 201, 412, 811), (350, 197, 417, 813), (300, 190, 424, 808), (260, 180, 432, 799), (230, 168, 443, 786), (210, 156, 456, 771), (190, 140, 475, 751),
    (170, 116, 503, 724), (152, 80, 544, 686), (141, 0, 612, 612)])
v, f = loft(head, 34, 56, 2.15)
headob = add("Blockout_Head", v, f, CARAMEL, BODY, (0, 0.0, Z(540)))

# ---------- limbs and ears (mirrored) ----------
def both(name, verts, faces, mat, col, origin):
    add(name + "_L", verts, faces, mat, col, origin)
    add(name + "_R", [(-x, y, z) for x, y, z in verts], [tuple(reversed(q)) for q in faces], mat, col,
        (-origin[0], origin[1], origin[2]))
# row, inner and outer half distance from the centre line (px), half depth (px)
arm = [(921, 308, 308, 0), (912, 279, 333, 52), (892, 256, 353, 80), (868, 246, 363, 97), (835, 235, 368, 108), (800, 221, 364, 113), (760, 207, 354, 115),
       (726, 197, 340, 112), (690, 185, 323, 109), (650, 172, 299, 103), (610, 160, 270, 93), (590, 153, 254, 85), (570, 146, 235, 72),
       (553, 143, 214, 50), (541, 178, 178, 0)]
ARM_Y = .022
v, f = loft([(Z(y), a * S, b * S, ARM_Y - d * S2, ARM_Y + d * S2) for y, a, b, d in arm], 32, 28, 2.1)
both("Blockout_Arm", v, f, CARAMEL, BODY, (.225, ARM_Y, Z(585)))

# ear: row, inner and outer half distance (px, front picture), left and right pixel (second picture)
ear = [(516, 250, 250, 728, 728), (508, 222, 276, 672, 786), (492, 200, 294, 643, 816), (470, 184, 306, 621, 840), (445, 176, 313, 609, 854), (415, 170, 314, 604, 863),
       (385, 165, 307, 606, 860), (350, 159, 292, 613, 849), (310, 153, 267, 626, 829), (275, 148, 246, 635, 809), (245, 143, 226, 639, 791),
       (222, 138, 206, 643, 775), (206, 134, 186, 655, 757), (192, 150, 150, 702, 702)]
def ear_row(py, a, b, l, r):
    shift = (a + b) / 2 * S * math.sin(TURN); y = lambda u: ((u - SX0) * S2 - shift) / math.cos(TURN)
    return Z(py), a * S, b * S, y(l), y(r)
v, f = loft([ear_row(*r) for r in ear], 30, 32, 2.0)
both("Blockout_Ear", v, f, CARAMEL, EAR, (.170, .06, Z(225)))

LEG_X, LEG_Y = 131 * S, -.050
v, f = loft([(0, LEG_X, LEG_X, LEG_Y, LEG_Y)] + [(z, LEG_X - w, LEG_X + w, LEG_Y - d, LEG_Y + d) for z, w, d in
    ((.0015, .078, .106), (.010, .097, .127), (.026, .115, .145), (.046, .122, .152), (.066, .120, .149), (.086, .111, .138), (.102, .094, .118), (.114, .065, .084))]
    + [(.122, LEG_X, LEG_X, LEG_Y, LEG_Y)], 22, 36, 2.3)
both("Blockout_Foot", v, f, CARAMEL, BODY, (LEG_X, LEG_Y, .10))
v, f = ellipsoid((LEG_X, -.008, .135), (.109, .122, .080), seg=32, rings=16)
both("Blockout_Leg", v, f, CARAMEL, BODY, (LEG_X, .004, .15))

# ---------- tail: short thick tube that curls up; centre line and radius read from the second picture ----------
path = [(765, 960, 54), (815, 982, 50), (856, 975, 47), (886, 943, 43), (902, 908, 39), (906, 880, 35)]
P = [Vector((0, (u - SX0) * S2 / math.cos(TURN), Z(ROW(r)))) for u, r, _ in path]; RAD = [q * S2 for *_, q in path]
def tube(P, RAD, seg=24, per=6, cap=7):
    t = np.arange(len(P)); u = np.linspace(0, len(P) - 1, (len(P) - 1) * per + 1)
    C = np.stack([cubic(t, [p[i] for p in P], u) for i in range(3)], 1); r = cubic(t, RAD, u)
    for _ in range(6): C[1:-1] = (C[:-2] + 2 * C[1:-1] + C[2:]) / 4
    T = np.gradient(C, axis=0); T /= np.linalg.norm(T, axis=1)[:, None]
    rows = []
    for k in range(cap, 0, -1): a = math.pi / 2 * k / (cap + 1); rows.append((C[0] - T[0] * r[0] * math.sin(a), T[0], r[0] * math.cos(a)))
    rows += list(zip(C, T, r))
    for k in range(1, cap + 1): a = math.pi / 2 * k / (cap + 1); rows.append((C[-1] + T[-1] * r[-1] * math.sin(a), T[-1], r[-1] * math.cos(a)))
    vs, fs = [], []
    for c, tt, q in rows:
        A = Vector((1, 0, 0)); B = Vector(tt).cross(A)
        vs += [Vector(c) + (A * math.cos(w) + B * math.sin(w)) * q for w in np.linspace(0, 2 * math.pi, seg, endpoint=False)]
    n = len(rows); vs += [Vector(C[0] - T[0] * r[0]), Vector(C[-1] + T[-1] * r[-1])]
    for k in range(seg):
        j = (k + 1) % seg; fs += [(len(vs) - 2, j, k), (len(vs) - 1, (n - 1) * seg + k, (n - 1) * seg + j)]
        fs += [(i * seg + k, i * seg + j, (i + 1) * seg + j, (i + 1) * seg + k) for i in range(n - 1)]
    return vs, fs
v, f = tube(P, RAD)
add("Blockout_Tail", v, f, CARAMEL, TAIL, P[1])

# ---------- cream fabric: outline from the front picture, wrapped on the surface below ----------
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
    return add(name, out + back, faces, CREAM, col)
belly_half = [(0, 566), (30, 568), (60, 581), (96, 608), (136, 650), (166, 700), (186, 760), (199, 820), (203, 865), (199, 920), (186, 975), (161, 1027), (116, 1074),
              (60, 1105), (0, 1115)]
patch("Blockout_BellyPatch", belly_half, BELLY, (body, headob), .007)
# belly seam marks: position only, real stitches come in Phase D
seam = [(0, 580), (50, 590), (88, 622), (124, 662), (152, 708), (171, 763), (183, 822), (187, 865), (183, 916), (171, 968), (147, 1016), (106, 1060),
        (56, 1089), (0, 1099)]
ring = [(x * S, Z(y)) for x, y in seam]; ring = smooth(resample(ring + [(-x, z) for x, z in reversed(ring[1:-1])], .0345), 1)
sv, sf = [], []
for i, p in enumerate(ring):
    t = Vector(ring[(i + 1) % len(ring)]) - Vector(ring[i - 1]); t.normalize()
    h = surface(p[0], p[1], (body, headob)); T = Vector((t.x, 0, t.y)); T = (T - h[1] * T.dot(h[1])).normalized(); B = h[1].cross(T)
    M = Matrix((T, B, h[1])).transposed(); c = h[0] + h[1] * .0075
    a, b = ellipsoid((0, 0, 0), (.0095, .0024, .0022), seg=10, rings=6)
    n0 = len(sv); sv += [c + M @ q for q in a]; sf += [tuple(k + n0 for k in q) for q in b]
add("Blockout_BellySeam", sv, sf, THREAD, STITCH)

# ---------- muzzle: two cushions and a bridge blended into one skin, with a shallow centre groove ----------
MZ = Vector((0, -.175, Z(420)))
BLOBS = [((s * .038, -.030, -.010), (.096, .108, .092)) for s in (-1, 1)] + [((0, -.016, .026), (.100, .102, .076))]
def field(p):
    e = 0
    for c, r in BLOBS:
        q = math.sqrt(sum(((p[i] - c[i]) / r[i]) ** 2 for i in range(3))); e += math.exp(-9 * (q - 1))
    return e
def muzzle_shape(p, n):
    lo, hi = 0, .3
    for _ in range(26):
        m = (lo + hi) / 2; lo, hi = (m, hi) if field(n * m) > 1 else (lo, m)
    q = n * lo
    if n.y < .2 and q.z < .045:
        q *= 1 - .05 * math.exp(-(q.x / .010) ** 2) * min(1, (.045 - q.z) / .03)
    return q
v, f = ellipsoid(MZ, (1, 1, 1), (0, 0, 0), 64, 44, muzzle_shape)
muzzle = add("Blockout_Muzzle", v, f, CREAM, MUZZLE, MZ)

# ---------- nose: rounded upside-down triangle ----------
NS = Vector((0, -.276, Z(375)))
def nose_shape(p, n):
    fat = (abs(n.x) ** 2.4 + abs(n.y) ** 2.4 + abs(n.z) ** 2.4) ** (-1 / 2.4); q = n * fat
    return Vector((q.x * .0535 * (1 + .20 * q.z), q.y * .043, q.z * .047 + .004 * q.x ** 2))
v, f = ellipsoid(NS, (1, 1, 1), (8, 0, 0), 32, 22, nose_shape)
add("Blockout_Nose", v, f, BROWN, NOSE, NS)

# ---------- collar: band wrapped on the neck, lower in front than at the back ----------
trees = list(zip((body, headob), bvhs))
def around(a, z):
    d = Vector((math.cos(a), math.sin(a), 0)); best = 0
    for o, t in trees:
        p = o.matrix_world.translation; h = t.ray_cast(d * .6 + Vector((0, 0, z)) - p, -d)
        if h[0]: best = max(best, (h[0] + p - Vector((0, 0, z))).dot(d))
    return best
CN = 96; ANG = [2 * math.pi * k / CN for k in range(CN)]
def collar_z(a): return Z(534) + .0165 * math.sin(a) - .0015
SEC = [(-.0195, .000), (-.0205, .004), (-.0185, .0078), (-.009, .0090), (.009, .0090), (.0185, .0078), (.0205, .004), (.0195, .000), (.015, -.010), (-.015, -.010)]
rad = np.array([max(around(a, collar_z(a) + h) for h in (-.018, 0, .018)) for a in ANG])
for _ in range(4): rad = np.maximum(rad, (np.roll(rad, 1) + rad + np.roll(rad, -1)) / 3)
v = [(math.cos(a) * (r + o), math.sin(a) * (r + o), collar_z(a) + h) for a, r in zip(ANG, rad) for h, o in SEC]
m = len(SEC)
f = [(i * m + k, ((i + 1) % CN) * m + k, ((i + 1) % CN) * m + (k + 1) % m, i * m + (k + 1) % m) for i in range(CN) for k in range(m)]
add("Blockout_Collar", v, f, RED, ACC, (0, 0, Z(534)))
front_r = float(rad[CN * 3 // 4])

# ---------- round tag: lathe with a raised rim, a dish and a low centre boss ----------
prof = [(0, .0150), (.010, .0145), (.019, .0125), (.0245, .0085), (.029, .0080), (.034, .0100), (.0385, .0155), (.044, .0180), (.0495, .0155), (.0530, .0085), (.0535, .0020), (.050, -.0040), (0, -.0040)]
# hang it on the collar and let the lower edge rest on the belly
top_y, low = -(front_r + .009), surface(0, Z(622), (body, headob))[0]
lean = math.atan2(top_y - (low.y - .007), Z(552) - low.z)
TR = Euler((math.radians(90) - lean, 0, 0)).to_matrix(); TS = 40
mid = top_y + (low.y - .007 - top_y) * (Z(552) - Z(580)) / (Z(552) - low.z)
TC = Vector((0, mid + .001, Z(580)))
v = [TC + TR @ Vector((r * math.cos(a), r * math.sin(a), h)) for r, h in prof[1:-1] for a in np.linspace(0, 2 * math.pi, TS, endpoint=False)]
n = len(prof) - 2; v += [TC + TR @ Vector((0, 0, prof[0][1])), TC + TR @ Vector((0, 0, prof[-1][1]))]; f = []
for k in range(TS):
    j = (k + 1) % TS; f += [(n * TS, k, j), (n * TS + 1, (n - 1) * TS + j, (n - 1) * TS + k)]
    f += [(i * TS + k, (i + 1) * TS + k, (i + 1) * TS + j, i * TS + j) for i in range(n - 1)]
add("Blockout_CollarTag", v, f, GOLD, ACC, TC)

# ---------- googly eyes ----------
def eye(side, look):
    c = Vector((side * .0590, -.166, Z(282))); rot = (-8, 0, side * 24)
    R = Euler([math.radians(a) for a in rot]).to_matrix(); n = "L" if side > 0 else "R"
    v, f = ellipsoid(c, (.0560, .038, .0575), rot, 32, 12)
    add("Blockout_EyeBase_" + n, v, f, EYEW, EYES, c)
    pc = c + R @ Vector((look[0], -.0345, look[1]))
    v, f = ellipsoid(pc, (.0345, .012, .0325), rot, 28, 10)
    add("Blockout_Pupil_" + n, v, f, PUPIL, EYES, pc)
    v, f = ellipsoid(c, (.0590, .060, .0605), rot, 32, 16)
    add("Blockout_EyeDome_" + n, v, f, DOME, EYES, c)
eye(1, (-.0235, -.0195)); eye(-1, (.022, -.018))

# ---------- references (empties: never rendered or exported as meshes) ----------
def ref(name, file, size, loc, rot):
    im = bpy.data.images.load(ROOT + "references/" + file, check_existing=True)
    if not im.packed_file: im.pack()
    e = bpy.data.objects.new(name, None); e[TAG] = 1
    e.empty_display_type = 'IMAGE'; e.data = im; e.empty_display_size = size
    e.location = loc; e.rotation_euler = rot; e.hide_render = True
    REF.objects.link(e)
ref("Reference_Front", "reference_front.webp", 1312 * S, ((599.5 - CX) * S, 1.2, (1192 - 656) * S), (math.pi / 2, 0, 0))
ref("Reference_Oblique", "reference_oblique.webp", 1312 * S2, (-1.2, (599.5 - SX0) * S2, (1221 - 656) * S2), (math.pi / 2, 0, math.pi / 2))

# ---------- presentation ----------
light_col, = [coll("Lighting", PRE)]
def cam(name, yaw, dist=12.0, lens=264, height=.60, aim=.59):
    """yaw 0 = front, 90 = the dog's left side (+X)."""
    d = bpy.data.cameras.new(name); o = bpy.data.objects.new(name, d); o[TAG] = 1
    a = math.radians(yaw); o.location = (dist * math.sin(a), -dist * math.cos(a), height)
    o.rotation_euler = (Vector((0, 0, aim)) - o.location).to_track_quat('-Z', 'Y').to_euler()
    d.lens = lens; PRE.objects.link(o); return o
cam("Camera_Front", 0); cam("Camera_Side", 90); cam("Camera_Back", 180); cam("Camera_ThreeQuarter", 40, height=2.1)
cam("Camera_MatchFront", 0); cam("Camera_MatchOblique", 75, height=1.6)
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
