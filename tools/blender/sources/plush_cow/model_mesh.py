"""Phase C: the low-poly game mesh. One continuous skin (head, torso, arms, legs, feet) built ring by ring so every
joint has clean edge loops, plus horns, ears, muzzle, tail and googly eyes. Built as a half and mirrored.
Belly fabric, nostrils, ear lining and stitches are painted in model_build.py. Run inside Blender with plush_cow.blend open, after blockout.py."""
import bpy, bmesh, math
import numpy as np
from mathutils import Vector, Euler
from mathutils.bvhtree import BVHTree

S = 1.18 / 1074.0
S2 = S * .970
CX, SX0, TURN = 597, 580, math.radians(15)
Z = lambda py: (1195 - py) * S
X = lambda px: (px - CX) * S

# ---------- measured profile of torso + head: z, half width, front y, back y ----------
PROFILE = [
    (.125, .256, -.180, .172), (.200, .295, -.239, .229), (.310, .313, -.287, .281), (.430, .296, -.300, .293), (.510, .272, -.288, .283),
    (.575, .248, -.260, .262), (.632, .228, -.219, .236), (.704, .214, -.178, .200),       # shoulder rows
    (.726, .211, -.178, .186),                                                             # neck fold
    (.756, .228, -.187, .193), (.820, .243, -.187, .223), (.915, .235, -.189, .236), (1.010, .206, -.180, .210), (1.085, .161, -.132, .155),
    (1.130, .101, -.074, .088)]
FAT = 1.020                      # a 20-sided ring is inscribed in the real outline; this makes up for it
NC = 11                          # verts in half a ring, front (x = 0) to back (x = 0)
ANG = [math.radians(-90 + 18 * c) for c in range(NC)]

bm = bmesh.new()
PART = bm.faces.layers.int.new("part")     # 0 body, 1 muzzle, 2 tail tuft, 3 eye base, 4 pupil, 5 dome, 6 ear, 7 tail stem, 8 horn
ISLE = bm.faces.layers.int.new("isle")     # UV islands; a seam goes wherever this changes
def V(p): return bm.verts.new(p)
def F(vs, part, isle):
    f = bm.faces.new(vs); f[PART] = part; f[ISLE] = isle; f.smooth = True; return f

rows = [[(0.052 * math.cos(a), (-.110 if math.sin(a) < 0 else .092) * abs(math.sin(a)) - .004, .074) for a in ANG],
        [(0.190 * math.cos(a), (-.146 if math.sin(a) < 0 else .125) * abs(math.sin(a)) - .004, .093) for a in ANG]]
for z, w, f, b in PROFILE:
    m, d = (f + b) / 2, (b - f) / 2
    rows.append([(w * FAT * math.cos(a), m + d * FAT * math.sin(a), z) for a in ANG])
R = len(rows)
ARM_ROW = 7                       # first row of the 2 x 2 opening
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
NECK = 10
def body_isle(r, c): return (0 if r < NECK else 2) + (0 if c < 5 else 1)
for r in range(R - 1):
    for c in range(NC - 1):
        if (r, c) not in skip_f: F((G[r, c], G[r, c + 1], G[r + 1, c + 1], G[r + 1, c]), 0, body_isle(r, c))
bot, top = V((0, -.004, .070)), V((0, .003, 1.1500))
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
ARM_Y = -.002
ARM = [((252, 574), (184, 627), .099), ((285, 610), (184, 668), .116), ((314, 651), (191, 712), .127), ((341, 697), (203, 756), .134),
       ((363, 745), (218, 798), .136), ((377, 793), (235, 842), .131), ((380, 848), (253, 886), .111), ((363, 898), (285, 917), .068)]
rings = []
for (ox, oy), (ix, iy), d in ARM:
    o, i = Vector((ox * S, ARM_Y, Z(oy))), Vector((ix * S, ARM_Y, Z(iy)))
    m, h = (o + i) / 2, (o - i) / 2
    rings.append([m + h * math.cos(math.radians(45 * k)) + Vector((0, d * 1.03 * math.sin(math.radians(45 * k)), 0)) for k in range(8)])
tube(opening(ARM_ROW, ARM_C), rings, (320 * S, ARM_Y, Z(927)), lambda i, k: 4 if k >= 4 else 14)      # front and back half of the sleeve

# leg: 12-sided, opening under the torso. The first ring is the fold where the body meets the foot
LX, LY = 133.5 * S, -.033
hole = [G[2, 5], G[2, 6], G[2, 7], G[1, 7], G[0, 7], G[0, 6], G[0, 5], G[0, 4], G[0, 3], G[1, 3], G[2, 3], G[2, 4]]
rings = []
for zc, tilt, w, f, b in ((.114, .010, .098, -.110, .112), (.090, .004, .119, -.134, .134), (.047, 0, .125, -.146, .145), (.014, 0, .112, -.132, .131), (.0, 0, .086, -.104, .104)):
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
def muzzle_shape(p, n):           # wide cushion, fuller below than above
    e = 2.15 if n.z > 0 else 2.15 + .5 * min(1, -n.z * 2); q = (abs(n.x) ** e + abs(n.y) ** e + abs(n.z) ** e) ** (-1 / e)
    return Vector((p.x * q, p.y * q, p.z * q))
MUZ = Vector((0, -.226, Z(420)))
cap(MUZ, (.1745, .112, .1050), (0, 0, 0), 16, (30, 60, 90, 130), 1, 9, muzzle_shape)
for f in bm.faces:
    if f[PART] == 1 and f.calc_center_median().y > MUZ.y: f[ISLE] = 21          # the rim by the head gets its own island, or the front would be squeezed
NX, NZ, NA, NB, NT = 84 * S, Z(417), 19 * S, 27 * S, math.radians(12)      # nostrils, painted in model_build.py

# horn: each row is one cross-section, the same table as blockout.py. Inner edge and outer edge as half distance and row
# (front picture), centre y and depth radius in metres (second picture). The root is open inside the head
HORN = [(126, 206, 125, 266, -.052, .042), (150, 197, 147, 284, -.046, .066), (212, 211, 208, 316, -.002, .072), (246, 206, 290, 339, .062, .074),
        (254, 188, 362, 290, .098, .068), (246, 166, 366, 209, .106, .057), (236, 149, 331, 150, .099, .041), (230, 133, 282, 123, .088, .021)]
prev = None
for i, (a, b, c, d, y, w) in enumerate(HORN):
    I, O = Vector((a * S, y, Z(b))), Vector((c * S, y, Z(d))); mid = lambda q: Vector(((q[0] + q[2]) / 2 * S, q[4], Z((q[1] + q[3]) / 2)))
    t = mid(HORN[min(i + 1, 7)]) - mid(HORN[max(i - 1, 0)]); A = (O - I) / 2; B = t.cross(A).normalized() * w * 1.05
    cur = [V((I + O) / 2 + A * 1.045 * math.cos(math.radians(45 * k)) + B * math.sin(math.radians(45 * k))) for k in range(8)]
    if prev: [F((prev[k], prev[(k + 1) % 8], cur[(k + 1) % 8], cur[k]), 8, 10 if k < 4 else 19) for k in range(8)]
    prev = cur
ht = V((237 * S, .081, Z(120)))
for k in range(8): F((prev[k], prev[(k + 1) % 8], ht), 8, 10 if k < 4 else 19)

# ear: closed leaf with a fold between the brown upper part and the light lining
EA, EB = Vector((.195, -.035, Z(379))), Vector((.378, .121, Z(427)))
EL = EB - EA; ELN = EL.normalized(); EW = (Vector((0, 0, 1)) - ELN * ELN.z).normalized(); EN = ELN.cross(EW)
if EN.y > 0: EN = -EN
FOLD = [(0, .012), (.12, .012), (.42, .017), (.72, .016), (.93, .006), (1, 0)]        # height of the fold line along the ear
fold_at = lambda t: np.interp(t, [q[0] for q in FOLD], [q[1] for q in FOLD])
er = []
for t, w, h in ((.12, .050, .022), (.42, .066, .031), (.72, .066, .030), (.93, .040, .019)):
    c = EA + EL * t; f_ = float(fold_at(t))
    er.append([V(c + EW * a + EN * b) for a, b in ((w * 1.05, 0), (f_, h * .55), (-w * .62, h * .62), (-w * 1.05, 0), (-w * .45, -h), (w * .45, -h))])
eb, et = V(EA), V(EB); ear_isle = lambda k: 16 if k < 3 else 17        # 16 = front, 17 = back
for k in range(6):
    j = (k + 1) % 6
    F((eb, er[0][j], er[0][k]), 6, ear_isle(k)); F((et, er[-1][k], er[-1][j]), 6, ear_isle(k))
    for a, b in zip(er, er[1:]): F((a[k], a[j], b[j], b[k]), 6, ear_isle(k))
EAR_RIM = [er[0][0].co[:]] + [a[0].co[:] for a in er[1:]] + [et.co[:]] + [a[3].co[:] for a in er[::-1]]

# tail: thin stem and a drop-shaped tuft. Built as a half like everything on the middle line. column, row, radius in the second picture
def back(u, r): return Vector((0, (u - SX0) * S2 / math.cos(TURN), Z(150 + (r - 135) * .970 + 33)))
def half_tube(rows, part, isle, ends):
    cs = [back(u, r) for u, r, _ in rows]; prev = None
    for i, (c, (_, _, q)) in enumerate(zip(cs, rows)):
        t = (cs[min(i + 1, len(cs) - 1)] - cs[max(i - 1, 0)]).normalized(); up = Vector((1, 0, 0)).cross(t); q = q * S2 * 1.05
        cur = [V((0.0 if k in (0, 4) else q * math.sin(math.radians(45 * k)), *(c + up * q * math.cos(math.radians(45 * k))).yz)) for k in range(5)]
        if prev: [F((prev[k], prev[k + 1], cur[k + 1], cur[k]), part, isle) for k in range(4)]
        elif ends: p0 = V(back(*ends[0])); [F((p0, cur[k + 1], cur[k]), part, isle) for k in range(4)]
        prev = cur
    if ends: p1 = V(back(*ends[1])); [F((prev[k], prev[k + 1], p1), part, isle) for k in range(4)]
half_tube([(800, 973, 22), (840, 958, 17), (884, 922, 14)], 7, 18, None)
half_tube([(876, 924, 30), (899, 904, 45), (924, 880, 31)], 2, 20, ((864, 934), (946, 855)))

EYE, EROT = (.0574, -.170, Z(287)), (-8, 0, 20)
M = Euler([math.radians(a) for a in EROT]).to_matrix()
cap(EYE, (.0578, .028, .0585), EROT, 12, (52, 92), 3, 11)
cap(EYE, (.0605, .066, .0620), EROT, 12, (32, 62, 94), 5, 12)
PUPIL_L, PUPIL_R = (-.0185, -.0155), (.0180, -.0165)        # offsets on the eye disc, not quite symmetric
bm.normal_update()

PN = 12
def pupil(side):
    """Returned separately because the two pupils differ."""
    b = bmesh.new(); pl = b.faces.layers.int.new("part"); il = b.faces.layers.int.new("isle"); uv = b.loops.layers.uv.new("UVMap")
    rot = Euler([math.radians(a) for a in (EROT[0], 0, side * EROT[2])]).to_matrix()
    off = PUPIL_L if side > 0 else PUPIL_R
    c = Vector((side * EYE[0], EYE[1], EYE[2])) + rot @ Vector((off[0], -.0225, off[1]))
    P = lambda t, k: c + rot @ Vector((.0298 * math.sin(t) * math.cos(k * 2 * math.pi / PN), -.014 * math.cos(t), .0298 * math.sin(t) * math.sin(k * 2 * math.pi / PN)))
    pole = b.verts.new(P(0, 0)); r1 = [b.verts.new(P(math.radians(50), k)) for k in range(PN)]; r2 = [b.verts.new(P(math.radians(92), k)) for k in range(PN)]
    for k in range(PN):
        j = (k + 1) % PN
        for q in ((pole, r1[k], r1[j]), (r1[k], r2[k], r2[j], r1[j])):
            f = b.faces.new(q); f[pl] = 4; f.smooth = True
    b.normal_update(); return b
