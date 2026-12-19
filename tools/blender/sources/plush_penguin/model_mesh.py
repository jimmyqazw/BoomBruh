"""Phase C: the low-poly game mesh. One continuous skin (head, torso, flippers, legs, feet) built ring by ring so
every joint has clean edge loops, plus beak and googly eyes. Built as a half and mirrored. The fabric zones and
stitches are painted in model_build.py. Run inside Blender with plush_penguin.blend open, after blockout.py."""
import bpy, bmesh, math
import numpy as np
from mathutils import Vector, Euler
from mathutils.bvhtree import BVHTree

S = 1.18 / 1077.0
Z = lambda py: (1169 - py) * S
X = lambda px: (px - 621) * S

# ---------- measured profile of torso + head: z, half width, front y, back y ----------
PROFILE = [
    (.135, .290, -.207, .180), (.195, .324, -.251, .227), (.265, .335, -.287, .266), (.345, .325, -.304, .287),
    (.425, .302, -.304, .290), (.500, .276, -.290, .278),
    (.575, .254, -.265, .252), (.640, .243, -.239, .227), (.700, .254, -.212, .207),       # shoulder rows
    (.728, .236, -.196, .196),                                                             # neck crease
    (.750, .252, -.223, .223), (.800, .268, -.237, .251), (.860, .276, -.242, .274), (.920, .273, -.242, .284),
    (.980, .260, -.236, .279), (1.040, .236, -.217, .255), (1.090, .202, -.186, .218), (1.135, .154, -.139, .165),
    (1.165, .092, -.078, .098)]
FAT = 1.012                      # a 20-sided ring is inscribed in the real outline; this makes up for it
NC = 11                          # verts in half a ring, front (x = 0) to back (x = 0)
ANG = [math.radians(-90 + 18 * c) for c in range(NC)]

bm = bmesh.new()
PART = bm.faces.layers.int.new("part")     # 0 body, 1 beak, 3 eye base, 4 pupil, 5 dome
ISLE = bm.faces.layers.int.new("isle")     # UV islands; a seam goes wherever this changes
def V(p): return bm.verts.new(p)
def F(vs, part, isle):
    f = bm.faces.new(vs); f[PART] = part; f[ISLE] = isle; f.smooth = True; return f

rows = [[(0.052 * math.cos(a), (-.112 if math.sin(a) < 0 else .092) * abs(math.sin(a)) - .015, .064) for a in ANG],
        [(0.190 * math.cos(a), (-.150 if math.sin(a) < 0 else .125) * abs(math.sin(a)) - .014, .088) for a in ANG]]
for z, w, f, b in PROFILE:
    m, d = (f + b) / 2, (b - f) / 2
    rows.append([(w * FAT * math.cos(a), m + d * FAT * math.sin(a), z) for a in ANG])
R = len(rows)
ARM_ROW = 8                       # first row of the 2 x 2 opening
ARM_C, LEG_C = (4, 5, 6), (3, 4, 5, 6, 7)
skip_v = {(ARM_ROW + 1, 5), (1, 4), (1, 5), (1, 6)}
skip_f = {(r, c) for r in (ARM_ROW, ARM_ROW + 1) for c in (4, 5)} \
       | {(r, c) for r in (0, 1) for c in (3, 4, 5, 6)}
G = {}
for r in range(R):
    for c in range(NC):
        if (r, c) in skip_v: continue
        x, y, z = rows[r][c]
        G[r, c] = V((0.0 if c in (0, NC - 1) else x, y, z))
NECK = 11
def body_isle(r, c): return (0 if r < NECK else 2) + (0 if c < 5 else 1)
for r in range(R - 1):
    for c in range(NC - 1):
        if (r, c) not in skip_f: F((G[r, c], G[r, c + 1], G[r + 1, c + 1], G[r + 1, c]), 0, body_isle(r, c))
bot, top = V((0, -.015, .060)), V((0, .010, 1.1795))
for c in range(NC - 1):
    F((bot, G[0, c + 1], G[0, c]), 0, body_isle(0, c)); F((top, G[R - 1, c], G[R - 1, c + 1]), 0, body_isle(R - 1, c))

def opening(r, cs):               # ring order: top, top-back, back, bottom-back, bottom, bottom-front, front, top-front
    a, m, b = cs
    return [G[r + 2, m], G[r + 2, b], G[r + 1, b], G[r, b], G[r, m], G[r, a], G[r + 1, a], G[r + 2, a]]
CUTS = []                         # edges to open when unwrapping the arm and leg tubes
def tube(hole, rings, tip, isle_of, flip=False, cut=None):
    prev = hole; n = len(hole)
    for i, pts in enumerate(rings):
        cur = [V(p) for p in pts]
        for k in range(n):
            q = (prev[k], cur[k], cur[(k + 1) % n], prev[(k + 1) % n])
            F(q[::-1] if flip else q, 0, isle_of(i, k))
        if cut is not None: CUTS.append((prev[cut], cur[cut]))
        prev = cur
    t = V(tip)

    for k in range(n):
        q = (prev[k], t, prev[(k + 1) % n]); F(q[::-1] if flip else q, 0, isle_of(len(rings), k))

# arm: outer and inner outline points read from the front picture, half depth from the oblique one
ARM_Y = -.014
ARM = [((880, 550), (826, 610), .086), ((912, 575), (836, 652), .100), ((943, 600), (848, 702), .108), ((973, 640), (859, 746), .114),
       ((1000, 684), (869, 786), .116), ((1027, 736), (884, 828), .115), ((1045, 794), (908, 866), .108), ((1046, 854), (942, 898), .089), ((1026, 898), (972, 912), .054)]
rings = []
for (ox, oy), (ix, iy), d in ARM:
    o, i = Vector((X(ox), ARM_Y, Z(oy))), Vector((X(ix), ARM_Y, Z(iy)))
    m, h = (o + i) / 2, (o - i) / 2
    rings.append([m + h * math.cos(math.radians(45 * k)) + Vector((0, d * 1.03 * math.sin(math.radians(45 * k)), 0)) for k in range(8)])
tube(opening(ARM_ROW, ARM_C), rings, (X(997), ARM_Y, Z(920)), lambda i, k: 4 if k >= 4 else 14)      # front and back half of the sleeve

# leg: 12-sided, opening under the torso. The first ring is the line where charcoal meets the orange foot
LX, LY = 155 * S, -.066
hole = [G[2, 5], G[2, 6], G[2, 7], G[1, 7], G[0, 7], G[0, 6], G[0, 5], G[0, 4], G[0, 3], G[1, 3], G[2, 3], G[2, 4]]
rings = []
for zc, tilt, w, f, b in ((.112, .014, .096, -.122, .120), (.084, .008, .112, -.142, .138), (.046, 0, .119, -.149, .146), (.014, 0, .111, -.140, .137), (.0, 0, .092, -.118, .114)):
    ring = []
    for k in range(12):
        a = math.radians(30 * k); ca, sa = math.cos(a), math.sin(a)
        sq = (abs(ca) ** 2.3 + abs(sa) ** 2.3) ** (-1 / 2.3)            # a little boxier than an ellipse
        ring.append((LX + w * ca * sq, LY + (b if sa > 0 else -f) * sa * sq, zc + tilt * ca))
    rings.append(ring)
tube(hole, rings, (LX, LY, 0), lambda i, k: 8 if i == len(rings) else 15 if i == 0 else 7, cut=6)

# relax only the verts around the openings, so the limbs flow into the body
bm.verts.ensure_lookup_table()
loose = set(opening(ARM_ROW, ARM_C) + hole)
for _ in range(3):
    new = {v: sum((e.other_vert(v).co for e in v.link_edges), Vector()) / len(v.link_edges) for v in loose}
    for v, p in new.items(): v.co = v.co.lerp(p, .4)

# ---------- face parts: caps with the pole in front and an open back hidden inside the head ----------
def cap(center, radii, rot, seg, angles, part, isle, shape=None):
    M = Euler([math.radians(a) for a in rot]).to_matrix(); c = Vector(center)
    def P(a, k):
        t = math.radians(a); q = 2 * math.pi * k / seg
        n = Vector((math.sin(t) * math.cos(q), -math.cos(t), math.sin(t) * math.sin(q)))
        p = Vector((n.x * radii[0], n.y * radii[1], n.z * radii[2]))
        if shape: p = shape(p, n)
        return c + M @ p
    pole = V(P(0, 0)); prev = None
    for a in angles:
        cur = [V(P(a, k)) for k in range(seg)]
        for k in range(seg):
            j = (k + 1) % seg
            F((pole, cur[k], cur[j]) if prev is None else (prev[k], cur[k], cur[j], prev[j]), part, isle)
        prev = cur
def beak_shape(p, n):             # rounded diamond from the front, blunt cushion from the side
    r = math.hypot(n.x, n.z); q = Vector((n.x, n.y, n.z))
    if r > 1e-5:
        c, s = abs(n.x) / r, abs(n.z) / r
        k = (c ** 1.62 + s ** 1.62) ** (-1 / 1.62) * max(0, 1 - abs(n.y) ** 2.6) ** (1 / 2.6) / r
        q.x *= k; q.z *= k
    q = Vector((q.x * .096, q.y * .118, q.z * .066))
    if n.y < 0:
        q.y += .030 * max(0, -n.z - .08) ** 1.2             # the lower half sits further back
        q.z += .010 * n.y * n.y                             # the tip turns up slightly
    return q
BEAK = (0, -.243, .866)
cap(BEAK, (1, 1, 1), (0, 0, 0), 16, (20, 42, 66, 90, 112), 1, 9, beak_shape)

EYE, EROT = (.0705, -.224, .957), (-8, 0, 24)
M = Euler([math.radians(a) for a in EROT]).to_matrix()
cap(EYE, (.0665, .024, .0665), EROT, 16, (55, 90), 3, 11)
cap(Vector(EYE) + M @ Vector((0, -.004, 0)), (.0700, .064, .0700), EROT, 16, (32, 62, 92), 5, 12)
PUPIL_L, PUPIL_R = (-.004, -.017), (.008, -.022)            # offsets on the eye disc, not quite symmetric
bm.normal_update()

PN = 14
def pupil(side):
    """Returned separately because the two pupils differ."""
    b = bmesh.new(); pl = b.faces.layers.int.new("part"); il = b.faces.layers.int.new("isle"); uv = b.loops.layers.uv.new("UVMap")
    rot = Euler([math.radians(a) for a in (EROT[0], 0, side * EROT[2])]).to_matrix()
    off = PUPIL_L if side > 0 else PUPIL_R
    c = Vector((side * EYE[0], EYE[1], EYE[2])) + rot @ Vector((off[0], -.021, off[1]))
    P = lambda t, k: c + rot @ Vector((.0395 * math.sin(t) * math.cos(k * 2 * math.pi / PN), -.016 * math.cos(t), .0365 * math.sin(t) * math.sin(k * 2 * math.pi / PN)))
    pole = b.verts.new(P(0, 0)); r1 = [b.verts.new(P(math.radians(50), k)) for k in range(PN)]; r2 = [b.verts.new(P(math.radians(92), k)) for k in range(PN)]
    for k in range(PN):
        j = (k + 1) % PN
        for q in ((pole, r1[k], r1[j]), (r1[k], r2[k], r2[j], r1[j])):
            f = b.faces.new(q); f[pl] = 4; f.smooth = True
    b.normal_update(); return b
