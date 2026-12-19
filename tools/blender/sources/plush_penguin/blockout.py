"""Plush penguin Phase B blockout. Run inside Blender; rebuilds only the objects it made itself.
Units m, Z up, faces -Y, feet on Z=0, height 1.18. Character left (_L) is +X.
Profiles were measured from the two reference pictures. The second picture is taken about 14 degrees
in front of a true side view, so depths are recovered by removing that turn (see depth())."""
import bpy, math, os
import numpy as np
from mathutils import Vector, Matrix, Euler
from mathutils.bvhtree import BVHTree
from mathutils.geometry import delaunay_2d_cdt

ROOT = bpy.path.abspath("//")          # the .blend lives in this folder
S = 1.18 / 1077.0                     # metres per pixel, front picture
S2 = 1.18 / 1080.0                    # metres per pixel, second picture
CX, SX0 = 621, 600                    # pixel column of x = 0 (front) and of y = 0 (second)
Z = lambda py: (1169 - py) * S        # front picture row -> height
TURN = math.radians(14)
TAG = "penguin_blockout"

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
root = coll("PlushPenguin", scene.collection)
REF, MESH, RIG, PHY, PRE = [coll(n, root) for n in ("References", "Mesh", "Rig", "Physics", "Presentation")]
BODY, FACE, BEAK, BELLY, EYES, STITCH = [coll(n, MESH) for n in
    ("Body_Mesh", "Face_Patch", "Beak", "Belly_Patch", "Eyes", "Stitching")]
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
CHAR = material("BLK_Charcoal", srgb("#514D4F"))
CREAM = material("BLK_Cream", srgb("#E4D3B5"))
ORANGE = material("BLK_Orange", srgb("#E6A13B"))
THREAD = material("BLK_Stitch", srgb("#92785C"))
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
torso = stack([(1119, 0, 585, 585), (1114, 130, 490, 680), (1103, 184, 462, 705), (1084, 224, 440, 730), (1062, 250, 420, 754),
    (1040, 270, 402, 775), (1010, 291, 380, 800), (980, 302, 358, 820), (950, 308, 339, 840), (920, 310, 329, 854), (880, 305, 321, 863),
    (840, 295, 317, 869), (790, 279, 318, 870), (740, 260, 327, 863), (690, 243, 341, 848), (640, 229, 359, 829), (590, 218, 381, 807),
    (550, 212, 396, 794), (507, 207, 412, 790), (485, 180, 440, 765), (465, 125, 500, 720), (450, 0, 610, 610)])
v, f = loft(torso, 56, 72, 2.04)
body = add("Blockout_Body", v, f, CHAR, BODY)

# ---------- head ----------
head = stack([(565, 0, 605, 605), (548, 120, 480, 720), (525, 178, 425, 770), (500, 212, 402, 793), (480, 234, 396, 806), (460, 241, 391, 815),
    (440, 246, 388, 823), (410, 252, 390, 831), (380, 253, 396, 834), (350, 254, 402, 837), (320, 250, 407, 834), (290, 242, 411, 828),
    (260, 234, 417, 820), (230, 222, 427, 808), (200, 205, 443, 790), (170, 181, 463, 764), (140, 148, 493, 731), (115, 108, 530, 692),
    (100, 70, 562, 655), (92, 0, 608, 608)])
# PO 2026-12-19: the head read as flat from the side. Deepen it around its own middle, most at eye
# height and not at all at the neck, so the profile becomes round instead of just thicker.
HEAD_DEEPER = .155              # highest at z = .955, fading slowly to the crown and fast to the neck
def deepen(row):
    z, x0, x1, f, b = row; c, h = (f + b) / 2, (b - f) / 2
    h *= 1 + HEAD_DEEPER * math.exp(-((z - .955) / (.30 if z > .955 else .135)) ** 2)
    if z > .955 and x1 > 0:               # above eye height: one clean arc up to the crown
        h = max(h, .264 * math.sqrt(max(0, 1 - ((z - .955) / .225) ** 1.75)))
    return z, x0, x1, c - h, c + h
head = [deepen(r) for r in head]
v, f = loft(head, 34, 56, 2.0)
headob = add("Blockout_Head", v, f, CHAR, BODY, (0, 0.02, 0.73))

# ---------- limbs (mirrored) ----------
def both(name, verts, faces, mat, col, origin):
    add(name + "_L", verts, faces, mat, col, origin)
    add(name + "_R", [(-x, y, z) for x, y, z in verts], [tuple(reversed(q)) for q in faces], mat, col,
        (-origin[0], origin[1], origin[2]))
# row, inner and outer half distance from the centre line (px), half depth (px)
arm = [(918, 374, 374, 0), (910, 343, 399, 40), (894, 322, 413, 66), (870, 301, 425, 86), (840, 283, 430, 97), (800, 264, 429, 104), (760, 252, 418, 106),
       (720, 243, 402, 107), (680, 234, 381, 106), (640, 223, 356, 104), (600, 209, 325, 99), (560, 190, 290, 88), (530, 175, 263, 74),
       (508, 168, 238, 56), (492, 200, 200, 0)]
ARM_Y = -.014
v, f = loft([(Z(y), a * S, b * S, ARM_Y - d * S2, ARM_Y + d * S2) for y, a, b, d in arm], 32, 28, 2.1)
both("Blockout_Flipper", v, f, CHAR, BODY, (.225, ARM_Y, Z(540)))

LEG_X, LEG_Y = 155 * S, -.066
v, f = loft([(0, LEG_X, LEG_X, LEG_Y, LEG_Y)] + [(z, LEG_X - w, LEG_X + w, LEG_Y - d, LEG_Y + d) for z, w, d in
    ((.0015, .088, .114), (.010, .105, .133), (.028, .116, .144), (.052, .118, .146), (.078, .111, .139), (.100, .098, .124), (.120, .076, .098))]
    + [(.134, LEG_X, LEG_X, LEG_Y, LEG_Y)], 20, 36, 2.3)
both("Blockout_Foot", v, f, ORANGE, BODY, (LEG_X, LEG_Y, .10))
v, f = ellipsoid((LEG_X * .95, -.018, .165), (.112, .128, .098), seg=32, rings=16)
both("Blockout_Leg", v, f, CHAR, BODY, (LEG_X, -.018, .165))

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
face_half = [(0, 262), (10, 250), (24, 236), (44, 222), (66, 214), (90, 212), (112, 217), (134, 228), (154, 244), (170, 260), (184, 280), (194, 300),
             (205, 320), (213, 340), (218, 360), (221, 380), (220, 400), (214, 420), (205, 440), (190, 460), (166, 480), (140, 496), (126, 510), (122, 522), (0, 522)]
patch("Blockout_FacePatch", face_half, FACE, (body, headob), .007)
belly_half = [(0, 496), (122, 496), (127, 512), (136, 530), (146, 550), (158, 572), (173, 600), (191, 640), (207, 680), (219, 720), (230, 760), (239, 800),
              (242, 830), (243, 860), (239, 890), (230, 920), (217, 945), (200, 968), (178, 988), (150, 1006), (118, 1022), (85, 1037), (45, 1048), (0, 1052)]
patch("Blockout_BellyPatch", belly_half, BELLY, (body, headob), .007)

# belly seam marks: position only, real stitches come in Phase D
seam = [(0, 551), (45, 555), (85, 570), (120, 593), (150, 628), (175, 675), (197, 725), (210, 780), (216, 835), (213, 890), (200, 935), (178, 972),
        (145, 1002), (100, 1023), (50, 1034), (0, 1037)]
ring = [(x * S, Z(y)) for x, y in seam]; ring = smooth(resample(ring + [(-x, z) for x, z in reversed(ring[1:-1])], .0345), 1)
sv, sf = [], []
for i, p in enumerate(ring):
    t = Vector(ring[(i + 1) % len(ring)]) - Vector(ring[i - 1]); t.normalize()
    h = surface(p[0], p[1], (body, headob)); T = Vector((t.x, 0, t.y)); T = (T - h[1] * T.dot(h[1])).normalized(); B = h[1].cross(T)
    M = Matrix((T, B, h[1])).transposed(); c = h[0] + h[1] * .0075
    a, b = ellipsoid((0, 0, 0), (.0095, .0024, .0022), seg=10, rings=6)
    n0 = len(sv); sv += [c + M @ q for q in a]; sf += [tuple(k + n0 for k in q) for q in b]
add("Blockout_BellySeam", sv, sf, THREAD, STITCH)

# ---------- beak: soft cushion, rounded diamond from the front, shallow groove between the halves ----------
BK = Vector((0, -.243, .868))
def beak_shape(p, n):
    p = Vector((n.x, n.y, n.z))
    r = math.hypot(n.x, n.z)
    if r > 1e-5:
        c, s = abs(n.x) / r, abs(n.z) / r
        k = (c ** 1.48 + s ** 1.48) ** (-1 / 1.48)          # superellipse just above a diamond
        fat = (1 - abs(n.y) ** 2.8) ** (1 / 2.8) / r        # blunt, cushion-like tip instead of an egg
        p.x *= k * fat; p.z *= k * fat
    p = Vector((p.x * .094, p.y * .120, p.z * .061))
    if n.y < 0:
        g = math.exp(-((n.z + .10) / .060) ** 2) * min(1, -n.y * 2.0)
        p.y += .0025 * g                                    # groove
        p.y += .034 * max(0, -n.z - .08) ** 1.2             # lower half sits further back
        p.z += .010 * n.y * n.y                             # tip turns up slightly
    return p
v, f = ellipsoid(BK, (1, 1, 1), (0, 0, 0), 48, 48, beak_shape)
add("Blockout_Beak", v, f, ORANGE, BEAK, BK)

# ---------- googly eyes ----------
def eye(side, look):
    c = Vector((side * .0705, -.217, .957)); rot = (-8, 0, side * 24)
    R = Euler([math.radians(a) for a in rot]).to_matrix(); n = "L" if side > 0 else "R"
    v, f = ellipsoid(c, (.0655, .038, .0655), rot, 32, 12)
    add("Blockout_EyeBase_" + n, v, f, EYEW, EYES, c)
    pc = c + R @ Vector((look[0], -.0365, look[1]))
    v, f = ellipsoid(pc, (.0400, .012, .0385), rot, 28, 10)
    add("Blockout_Pupil_" + n, v, f, PUPIL, EYES, pc)
    v, f = ellipsoid(c, (.0690, .065, .0690), rot, 32, 16)
    add("Blockout_EyeDome_" + n, v, f, DOME, EYES, c)
eye(1, (-.004, -.016)); eye(-1, (.010, -.021))

# ---------- references (empties: never rendered or exported as meshes) ----------
def ref(name, file, size, loc, rot):
    im = bpy.data.images.load(ROOT + "references/" + file, check_existing=True)
    if not im.packed_file: im.pack()
    e = bpy.data.objects.new(name, None); e[TAG] = 1
    e.empty_display_type = 'IMAGE'; e.data = im; e.empty_display_size = size
    e.location = loc; e.rotation_euler = rot; e.hide_render = True
    REF.objects.link(e)
ref("Reference_Front", "reference_front.webp", 1254 * S, ((627 - CX) * S, 1.2, (1169 - 627) * S), (math.pi / 2, 0, 0))
ref("Reference_Oblique", "reference_oblique.webp", 1312 * S2, (-1.2, (599.5 - SX0) * S2, (1223 - 656) * S2), (math.pi / 2, 0, math.pi / 2))

# ---------- presentation ----------
light_col, = [coll("Lighting", PRE)]
def cam(name, yaw, dist=5.0, lens=110, height=.60, aim=.59):
    """yaw 0 = front, 90 = the penguin's left side (+X)."""
    d = bpy.data.cameras.new(name); o = bpy.data.objects.new(name, d); o[TAG] = 1
    a = math.radians(yaw); o.location = (dist * math.sin(a), -dist * math.cos(a), height)
    o.rotation_euler = (Vector((0, 0, aim)) - o.location).to_track_quat('-Z', 'Y').to_euler()
    d.lens = lens; PRE.objects.link(o); return o
cam("Camera_Front", 0); cam("Camera_Side", 90); cam("Camera_Back", 180); cam("Camera_ThreeQuarter", 40, height=1.2)
cam("Camera_MatchFront", -3); cam("Camera_MatchOblique", 76, height=.65)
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
