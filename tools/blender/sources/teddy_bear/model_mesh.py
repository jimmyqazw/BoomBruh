"""Phase C: the low-poly game mesh. One continuous skin (head, torso, ears, arms, legs) built ring by ring so
every joint has clean edge loops, plus muzzle, nose and googly eyes. Built as a half and mirrored.
Run inside Blender with teddy_bear.blend open, after blockout.py has made the collections."""
import bpy, bmesh, math
import numpy as np
from mathutils import Vector, Euler
from mathutils.bvhtree import BVHTree

S = 1.18 / 684.0                  # metres per pixel of references/reference_turnaround.webp
Z = lambda py: (762 - py) * S      # its front view, row -> height
X = lambda px: (px - 271) * S

# ---------- measured profile of torso + head: z, half width, front y, back y ----------
PROFILE = [
    (.195, .298, -.172, .180), (.240, .309, -.206, .212), (.295, .314, -.232, .238), (.360, .302, -.252, .254),
    (.435, .280, -.255, .256), (.505, .261, -.243, .247),
    (.575, .242, -.217, .232), (.635, .229, -.190, .216), (.690, .222, -.176, .205),       # shoulder rows
    (.727, .207, -.148, .174),                                                             # neck crease
    (.758, .231, -.164, .208), (.805, .244, -.164, .223), (.865, .247, -.158, .227), (.925, .237, -.142, .220),
    (.980, .215, -.103, .202), (1.030, .181, -.064, .172), (1.073, .135, -.026, .134), (1.104, .076, .014, .093)]
FAT = 1.012                      # a 20-sided ring is inscribed in the real outline; this makes up for it
NC = 11                          # verts in half a ring, front (x = 0) to back (x = 0)
ANG = [math.radians(-90 + 18 * c) for c in range(NC)]

bm = bmesh.new()
PART = bm.faces.layers.int.new("part")     # 0 body, 1 muzzle, 2 nose, 3 eye base, 4 pupil, 5 dome
ISLE = bm.faces.layers.int.new("isle")     # UV islands; a seam goes wherever this changes
def V(p): return bm.verts.new(p)
def F(vs, part, isle):
    f = bm.faces.new(vs); f[PART] = part; f[ISLE] = isle; f.smooth = True; return f

rows = [[(0.048 * math.cos(a) * 1.0, (-.112 if math.sin(a) < 0 else .092) * abs(math.sin(a)) + .000, .142) for a in ANG],
        [(0.190 * math.cos(a), (-.140 if math.sin(a) < 0 else .145) * abs(math.sin(a)), .160) for a in ANG]]
for z, w, f, b in PROFILE:
    m, d = (f + b) / 2, (b - f) / 2
    rows.append([(w * FAT * math.cos(a), m + d * FAT * math.sin(a), z) for a in ANG])
R = len(rows)
ARM_ROW, EAR_ROW = 8, 16          # first row of each 2 x 2 opening
ARM_C, EAR_C, LEG_C = (4, 5, 6), (5, 6, 7), (3, 4, 5, 6, 7)
skip_v = {(ARM_ROW + 1, 5), (EAR_ROW + 1, 6), (1, 4), (1, 5), (1, 6)}
skip_f = {(r, c) for r in (ARM_ROW, ARM_ROW + 1) for c in (4, 5)} | {(r, c) for r in (EAR_ROW, EAR_ROW + 1) for c in (5, 6)} \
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
bot, top = V((0, .000, .139)), V((0, .053, 1.1165))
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
ARM = [((420, 380), (401, 440), .080), ((447, 409), (403, 470), .092), ((472, 439), (408, 497), .101), ((493, 471), (415, 522), .107),
       ((509, 503), (425, 543), .109), ((518, 530), (437, 558), .104), ((516, 551), (453, 567), .088), ((500, 564), (471, 571), .056)]
rings = []
for (ox, oy), (ix, iy), d in ARM:
    o, i = Vector((X(ox), ARM_Y, Z(oy))), Vector((X(ix), ARM_Y, Z(iy)))
    m, h = (o + i) / 2, (o - i) / 2
    rings.append([m + h * math.cos(math.radians(45 * k)) + Vector((0, d * 1.03 * math.sin(math.radians(45 * k)), 0)) for k in range(8)])
tube(opening(ARM_ROW, ARM_C), rings, (X(487), ARM_Y, Z(572)), lambda i, k: 4 if k >= 4 else 14)      # front and back half of the sleeve

# ear: a thick disc growing out of the side of the head, dished on the front
C, rad = Vector((.190, .030, 1.0745)), .1055
ax = Vector((.67, 0, .742)).normalized(); up = Vector((-ax.z, 0, ax.x))
rings = []
for s, t, dish in ((-.076, .062, 0), (-.046, .078, .022), (-.010, .085, .052), (.028, .083, .056), (.062, .072, .036), (.085, .057, .012), (.100, .036, .002)):
    h = math.sqrt(rad * rad - s * s); ring = []
    for k in range(8):
        a = math.radians(45 * k); p = C + ax * s + up * h * math.cos(a) + Vector((0, t * math.sin(a), 0))
        if k == 6: p.y += dish
        ring.append(p)
    rings.append(ring)
tube(opening(EAR_ROW, EAR_C), rings, C + ax * rad, lambda i, k: 5 if 1 <= k <= 3 or k == 0 else 6)

# leg: 12-sided, opening under the torso
LX, LY = .180, -.006
hole = [G[2, 5], G[2, 6], G[2, 7], G[1, 7], G[0, 7], G[0, 6], G[0, 5], G[0, 4], G[0, 3], G[1, 3], G[2, 3], G[2, 4]]
rings = []
for zc, tilt, w, f, b in ((.146, .016, .114, -.139, .146), (.112, .006, .106, -.134, .139), (.078, 0, .122, -.154, .147), (.046, 0, .129, -.162, .150), (.016, 0, .128, -.160, .149), (.0, 0, .108, -.138, .128)):
    ring = []
    for k in range(12):
        a = math.radians(30 * k); ca, sa = math.cos(a), math.sin(a)
        sq = (abs(ca) ** 2.3 + abs(sa) ** 2.3) ** (-1 / 2.3)            # a little boxier than an ellipse
        ring.append((LX + w * ca * sq, LY + (b if sa > 0 else -f) * sa * sq, zc + tilt * ca))
    rings.append(ring)
tube(hole, rings, (LX, LY, 0), lambda i, k: 8 if i == len(rings) else 7, cut=6)

# relax only the verts around the openings, so the limbs flow into the body
bm.verts.ensure_lookup_table()
loose = set(opening(ARM_ROW, ARM_C) + opening(EAR_ROW, EAR_C) + hole)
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
def muzzle_shape(p, n):
    if n.z < 0: p.x *= 1 - .05 * n.z
    p.z -= .010 * (1 - abs(n.z)) * max(0, -n.y); return p
def nose_shape(p, n): p.x *= 1 + .16 * n.z; return p
cap((0, -.158, .847), (.112, .104, .086), (4, 0, 0), 14, (28, 54, 78, 108), 1, 9, muzzle_shape)
cap((0, -.250, .886), (.050, .040, .043), (-14, 0, 0), 14, (42, 80, 122), 2, 10, nose_shape)

EYE, EROT = (.0670, -.117, .972), (-22, 0, 14)
M = Euler([math.radians(a) for a in EROT]).to_matrix()
cap(EYE, (.0640, .022, .0640), EROT, 16, (55, 90), 3, 11)
cap(Vector(EYE) + M @ Vector((0, -.004, 0)), (.0660, .058, .0660), EROT, 16, (32, 62, 92), 5, 12)
PUPIL_L, PUPIL_R = (.010, -.016), (.007, -.020)            # offsets on the eye disc, not quite symmetric

# ---------- claws (part 6): three on each paw and each foot, rooted inside the cloth ----------
bm.normal_update()
_bvh = BVHTree.FromPolygons([v.co[:] for v in bm.verts], [[v.index for v in f.verts] for f in bm.faces if f[PART] == 0]) if [bm.verts.index_update()] else None
CLAWS = []
def claw(root, direction, length, radius, isle):
    """A tapered bead: the open end sits in the cloth, the pole is the tip."""
    d = Vector(direction).normalized(); q = d.to_track_quat('Z', 'Y').to_matrix(); r0 = Vector(root); prev = None; n = 6
    tip = V(r0 + d * length)
    for u, w in ((.88, .60), (.50, 1.0), (.0, .62)):
        cur = [V(r0 + d * length * u + q @ Vector((math.cos(2 * math.pi * k / n), math.sin(2 * math.pi * k / n), 0)) * radius * w) for k in range(n)]
        for k in range(n):
            j = (k + 1) % n
            F((tip, cur[k], cur[j]) if prev is None else (prev[k], cur[k], cur[j], prev[j]), 6, isle)
        prev = cur
    CLAWS.append((r0, d))
for i, (px_, y_, dx) in enumerate(((468, -.052, .00), (490, -.046, .10), (509, -.016, .24))):
    top_ = _bvh.ray_cast(Vector((X(px_), y_, 0)), Vector((0, 0, 1)))[0]
    claw(top_ + Vector((0, 0, .012)), (dx, -.30, -1), .062, .0185, 20 + i)
for i, x_ in enumerate((.150, .207, .259)):
    hit = _bvh.ray_cast(Vector((x_, -1, .040)), Vector((0, 1, 0)))[0]
    claw(hit + Vector((0, -.003, .022)), (.10 * i, -.30, -1), .060, .0205, 23 + i)
bm.normal_update()

PN = 14
def pupil(side):
    """Returned separately because the two pupils differ."""
    b = bmesh.new(); pl = b.faces.layers.int.new("part"); il = b.faces.layers.int.new("isle"); uv = b.loops.layers.uv.new("UVMap")
    rot = Euler([math.radians(a) for a in (EROT[0], 0, side * EROT[2])]).to_matrix()
    off = PUPIL_L if side > 0 else PUPIL_R
    c = Vector((side * EYE[0], EYE[1], EYE[2])) + rot @ Vector((off[0], -.020, off[1]))
    P = lambda t, k: c + rot @ Vector((.0385 * math.sin(t) * math.cos(k * 2 * math.pi / PN), -.016 * math.cos(t), .0360 * math.sin(t) * math.sin(k * 2 * math.pi / PN)))
    pole = b.verts.new(P(0, 0)); r1 = [b.verts.new(P(math.radians(50), k)) for k in range(PN)]; r2 = [b.verts.new(P(math.radians(92), k)) for k in range(PN)]
    for k in range(PN):
        j = (k + 1) % PN
        for q in ((pole, r1[k], r1[j]), (r1[k], r2[k], r2[j], r1[j])):
            f = b.faces.new(q); f[pl] = 4; f.smooth = True
    b.normal_update(); return b
