"""Phase C: the low-poly game mesh. One continuous skin (head, torso, arms, legs, feet) built ring by ring so every
joint has clean edge loops, plus ears, muzzle, nose, tail, collar, tag and googly eyes. Built as a half and mirrored.
Belly fabric and stitches are painted in model_build.py. Run inside Blender with plush_dog.blend open, after blockout.py."""
import bpy, bmesh, math
import numpy as np
from mathutils import Vector, Euler
from mathutils.bvhtree import BVHTree

S = 1.18 / 1051.0
S2 = 1.18 / 1075.0
CX, SX0, TURN = 596, 583, math.radians(15)
Z = lambda py: (1192 - py) * S
X = lambda px: (px - CX) * S

# ---------- measured profile of torso + head: z, half width, front y, back y ----------
PROFILE = [
    (.125, .262, -.185, .181), (.200, .294, -.246, .245), (.310, .310, -.291, .288), (.430, .294, -.299, .292), (.510, .274, -.285, .284),
    (.575, .255, -.259, .266), (.632, .236, -.228, .240), (.706, .220, -.186, .192),       # shoulder rows
    (.722, .197, -.176, .175),                                                             # neck, under the collar
    (.770, .208, -.187, .198), (.870, .226, -.188, .246), (.970, .218, -.178, .251), (1.060, .196, -.159, .231), (1.130, .152, -.112, .181),
    (1.165, .098, -.054, .123)]
FAT = 1.020                      # a 20-sided ring is inscribed in the real outline; this makes up for it
NC = 11                          # verts in half a ring, front (x = 0) to back (x = 0)
ANG = [math.radians(-90 + 18 * c) for c in range(NC)]

bm = bmesh.new()
PART = bm.faces.layers.int.new("part")     # 0 body, 1 muzzle, 2 nose, 3 eye base, 4 pupil, 5 dome, 6 ear, 7 tail, 8 collar, 9 tag
ISLE = bm.faces.layers.int.new("isle")     # UV islands; a seam goes wherever this changes
def V(p): return bm.verts.new(p)
def F(vs, part, isle):
    f = bm.faces.new(vs); f[PART] = part; f[ISLE] = isle; f.smooth = True; return f

rows = [[(0.052 * math.cos(a), (-.110 if math.sin(a) < 0 else .092) * abs(math.sin(a)) - .010, .068) for a in ANG],
        [(0.190 * math.cos(a), (-.146 if math.sin(a) < 0 else .125) * abs(math.sin(a)) - .010, .088) for a in ANG]]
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
bot, top = V((0, -.010, .064)), V((0, .032, 1.1795))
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
ARM_Y = .022
ARM = [((245, 581), (186, 626), .092), ((281, 616), (180, 670), .108), ((307, 662), (190, 716), .118), ((330, 704), (203, 758), .124),
       ((350, 748), (218, 798), .126), ((363, 795), (236, 842), .120), ((367, 846), (252, 884), .100), ((350, 893), (280, 912), .062)]
rings = []
for (ox, oy), (ix, iy), d in ARM:
    o, i = Vector((ox * S, ARM_Y, Z(oy))), Vector((ix * S, ARM_Y, Z(iy)))
    m, h = (o + i) / 2, (o - i) / 2
    rings.append([m + h * math.cos(math.radians(45 * k)) + Vector((0, d * 1.03 * math.sin(math.radians(45 * k)), 0)) for k in range(8)])
tube(opening(ARM_ROW, ARM_C), rings, (312 * S, ARM_Y, Z(921)), lambda i, k: 4 if k >= 4 else 14)      # front and back half of the sleeve

# leg: 12-sided, opening under the torso. The first ring is the fold where the body meets the foot
LX, LY = 131 * S, -.050
hole = [G[2, 5], G[2, 6], G[2, 7], G[1, 7], G[0, 7], G[0, 6], G[0, 5], G[0, 4], G[0, 3], G[1, 3], G[2, 3], G[2, 4]]
rings = []
for zc, tilt, w, f, b in ((.110, .010, .096, -.122, .120), (.084, .004, .116, -.145, .140), (.046, 0, .124, -.155, .152), (.014, 0, .112, -.140, .138), (.0, 0, .086, -.112, .110)):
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
BLOBS = [((q * .038, -.030, -.010), (.096, .108, .092)) for q in (-1, 1)] + [((0, -.016, .026), (.100, .102, .076))]
def muzzle_shape(p, n):           # two cushions and a bridge blended into one skin, as in blockout.py
    lo, hi = 0, .3
    for _ in range(26):
        m = (lo + hi) / 2; q = n * m
        e = sum(math.exp(-9 * (math.sqrt(sum(((q[i] - c[i]) / r[i]) ** 2 for i in range(3))) - 1)) for c, r in BLOBS)
        lo, hi = (m, hi) if e > 1 else (lo, m)
    return n * lo * 1.04
def nose_shape(p, n):             # rounded upside-down triangle
    q = n * (abs(n.x) ** 2.15 + abs(n.y) ** 2.15 + abs(n.z) ** 2.15) ** (-1 / 2.15)
    return Vector((q.x * .0575 * (1 + .16 * q.z), q.y * .050, q.z * .050 + .004 * q.x ** 2))
MUZ, NOSE = Vector((0, -.175, Z(420))), Vector((0, -.270, Z(376)))
cap(MUZ, (1, 1, 1), (0, 0, 0), 14, (28, 54, 80, 104), 1, 9, muzzle_shape)
cap(NOSE, (1, 1, 1), (8, 0, 0), 10, (38, 70, 102), 2, 10, nose_shape)

# ear: closed teardrop cushion. row, inner and outer half distance (front picture), left and right pixel (second picture)
EAR = [(502, 216, 284, 658, 800), (462, 181, 309, 615, 849), (408, 169, 313, 603, 864), (330, 156, 279, 618, 841), (240, 142, 224, 639, 787)]
def ear_ring(row, a, b, l, r):
    shift = (a + b) / 2 * S * math.sin(TURN); y0, y1 = (((u - SX0) * S2 - shift) / math.cos(TURN) for u in (l, r))
    return [V(((a + b) / 2 * S + (b - a) / 2 * S * 1.09 * math.cos(math.radians(45 * k + 22.5)), (y0 + y1) / 2 + (y1 - y0) / 2 * 1.06 * math.sin(math.radians(45 * k + 22.5)), Z(row))) for k in range(8)]
er = [ear_ring(*e) for e in EAR]; eb, et = V((250 * S, .088, Z(517))), V((142 * S, .070, Z(199)))
ear_isle = lambda k: 17 if 2 <= k <= 4 else 16        # 16 = outer face, 17 = the side against the head
for k in range(8):
    j = (k + 1) % 8
    F((eb, er[0][j], er[0][k]), 6, ear_isle(k)); F((et, er[-1][k], er[-1][j]), 6, ear_isle(k))
    for a, b in zip(er, er[1:]): F((a[k], a[j], b[j], b[k]), 6, ear_isle(k))

# the rim, for the seam painted in model_build.py
EAR_RIM = [et.co[:]] + [((a[1].co + a[2].co) / 2)[:] for a in er[::-1]] + [eb.co[:]] + [((a[5].co + a[4].co) / 2)[:] for a in er] + [et.co[:]]

# tail: short thick tube that curls up, root hidden in the body. Built as a half like everything on the middle line
TAIL = [((783, 964), 51), ((822, 981), 49), ((862, 970), 46), ((889, 937), 42.5), ((903, 903), 38.5), ((909, 882), 35)]
tc = [Vector((0, (u - SX0) * S2 / math.cos(TURN), Z(141 + (r - 146) * .978))) for (u, r), _ in TAIL]; prev = None
for i, (c, (_, q)) in enumerate(zip(tc, TAIL)):
    t = (tc[min(i + 1, len(tc) - 1)] - tc[max(i - 1, 0)]).normalized(); up = Vector((1, 0, 0)).cross(t)
    cur = [V((0.0 if k in (0, 4) else q * S2 * 1.07 * math.sin(math.radians(45 * k)), *(c + up * q * S2 * 1.07 * math.cos(math.radians(45 * k))).yz)) for k in range(5)]
    if prev: [F((prev[k], prev[k + 1], cur[k + 1], cur[k]), 7, 18) for k in range(4)]
    prev = cur
te = V((0, *(tc[-1] + t * .036).yz))
for k in range(4): F((prev[k], prev[k + 1], te), 7, 18)

# collar: band lying on the neck rows, with the same 20 corners as the skin below it, lower in front
def skin_at(z): t = np.array(PROFILE); return [np.interp(z, t[:, 0], t[:, i]) for i in (1, 2, 3)]
def collar_z(sa): return .7372 + .0165 * sa
def collar_pt(a, h, lift):
    z0 = collar_z(math.sin(a)); w, f, b = np.max([np.array(skin_at(z0 + q)) * (1, -1, 1) for q in (-.02, 0, .02)], 0)
    m, d = (b - f) / 2, (b + f) / 2
    return (0.0 if abs(math.cos(a)) < 1e-6 else (w * FAT + lift) * math.cos(a), m + (d * FAT + lift) * math.sin(a), z0 + h)
cr = [[V(collar_pt(a, h, l)) for a in ANG] for h, l in ((-.0195, .0055), (.0185, .0075), (.0215, -.006))]
for c in range(NC - 1):
    for a, b in zip(cr, cr[1:]): F((a[c], a[c + 1], b[c + 1], b[c]), 8, 19)

# tag: lathe leaning on the collar and the belly, back left open
TAG_C, TAG_A, TN_ = Vector((0, -.2095, .6871)), Vector((0, -.9161, .4010)), 12
tx = Vector((1, 0, 0)); tz = TAG_A.cross(tx)
def tag_pt(q, h, k): a = 2 * math.pi * k / TN_; return TAG_C + (tx * math.cos(a) + tz * math.sin(a)) * q + TAG_A * h
tp, prev = V(TAG_C + TAG_A * .0150), None
for q, h in ((.0270, .0095), (.0450, .0180), (.0550, .0010)):
    cur = [V(tag_pt(q, h, k)) for k in range(TN_)]
    for k in range(TN_):
        j = (k + 1) % TN_
        F((tp, cur[k], cur[j]) if prev is None else (prev[k], cur[k], cur[j], prev[j]), 9, 20)
    prev = cur

EYE, EROT = (.0590, -.163, Z(282)), (-8, 0, 20)
M = Euler([math.radians(a) for a in EROT]).to_matrix()
cap(EYE, (.0570, .028, .0585), EROT, 12, (52, 92), 3, 11)
cap(EYE, (.0605, .066, .0620), EROT, 12, (32, 62, 94), 5, 12)
PUPIL_L, PUPIL_R = (-.0178, -.0190), (.0165, -.0178)        # offsets on the eye disc, not quite symmetric
for f in bm.faces:                # parts on the middle line are whole, their faces must look away from their middle
    if f[PART] == 9 and f.calc_center_median().length and (f.normal_update() or f.normal.dot(TAG_A)) < -.05: f.normal_flip()
bm.normal_update()

PN = 12
def pupil(side):
    """Returned separately because the two pupils differ."""
    b = bmesh.new(); pl = b.faces.layers.int.new("part"); il = b.faces.layers.int.new("isle"); uv = b.loops.layers.uv.new("UVMap")
    rot = Euler([math.radians(a) for a in (EROT[0], 0, side * EROT[2])]).to_matrix()
    off = PUPIL_L if side > 0 else PUPIL_R
    c = Vector((side * EYE[0], EYE[1], EYE[2])) + rot @ Vector((off[0], -.0225, off[1]))
    P = lambda t, k: c + rot @ Vector((.0325 * math.sin(t) * math.cos(k * 2 * math.pi / PN), -.014 * math.cos(t), .0325 * math.sin(t) * math.sin(k * 2 * math.pi / PN)))
    pole = b.verts.new(P(0, 0)); r1 = [b.verts.new(P(math.radians(50), k)) for k in range(PN)]; r2 = [b.verts.new(P(math.radians(92), k)) for k in range(PN)]
    for k in range(PN):
        j = (k + 1) % PN
        for q in ((pole, r1[k], r1[j]), (r1[k], r2[k], r2[j], r1[j])):
            f = b.faces.new(q); f[pl] = 4; f.smooth = True
    b.normal_update(); return b
