"""Phase C + D: unwrap the half mesh, paint the atlas (colour, normal, roughness) and build the final objects.
The left and right halves share the same texture space, so a 1024 atlas looks almost as sharp as a 1448 one."""
import bpy, bmesh, math, os
import numpy as np
ROOT = bpy.path.abspath("//")
exec(open(ROOT + "model_mesh.py").read())
SIZE = globals().get("SIZE", 2048)          # painted at this size, saved at half
TAG = "teddy_model"
for o in [o for o in bpy.data.objects if o.get(TAG) or o.name.startswith("tmp_")]: bpy.data.objects.remove(o, do_unlink=True)

# ---------- one pupil joins the half mesh, so the atlas holds it too ----------
pb = pupil(1); tmp = bpy.data.meshes.new("tmp_p"); pb.to_mesh(tmp); pb.free(); n0 = len(bm.faces); bm.from_mesh(tmp)
bm.faces.ensure_lookup_table()
for f in bm.faces[n0:]: f[PART] = 4; f[ISLE] = 13
bmesh.ops.recalc_face_normals(bm, faces=[f for f in bm.faces if f[PART] == 0])
UV = bm.loops.layers.uv.verify(); UV = bm.loops.layers.uv.active
for e in bm.edges:
    fs = e.link_faces
    e.seam = len(fs) == 2 and fs[0][ISLE] != fs[1][ISLE]
for a, b in CUTS: bm.edges.get((a, b)).seam = True
me = bpy.data.meshes.new("tmp_half"); bm.to_mesh(me)
half = bpy.data.objects.new("tmp_half", me); bpy.context.scene.collection.objects.link(half)
bpy.ops.object.select_all(action='DESELECT'); half.select_set(True); bpy.context.view_layer.objects.active = half
bpy.ops.object.mode_set(mode='EDIT'); bpy.ops.mesh.select_all(action='SELECT')
bpy.ops.uv.unwrap(method='ANGLE_BASED', margin=0.0)
bpy.ops.uv.average_islands_scale()
bpy.ops.uv.pack_islands(margin=.008, rotate=True)
bpy.ops.object.mode_set(mode='OBJECT')

# ---------- rasterise: 3D position, normal and part of every texel ----------
me = half.data; me.calc_loop_triangles()
uv = np.array([d.uv[:] for d in me.uv_layers.active.data]); co = np.array([v.co[:] for v in me.vertices]); vn = np.array([v.normal[:] for v in me.vertices])
part = np.array([a.value for a in me.attributes["part"].data]); isle = np.array([a.value for a in me.attributes["isle"].data])
N = SIZE; POS = np.zeros((N, N, 3), np.float32); NOR = np.zeros((N, N, 3), np.float32); PT = np.full((N, N), -1, np.int8); IS = np.full((N, N), -1, np.int8)
stretch = []
for t in me.loop_triangles:
    q = uv[list(t.loops)] * N - .5; vi = list(t.vertices); p = part[t.polygon_index]
    d = (q[1, 0] - q[0, 0]) * (q[2, 1] - q[0, 1]) - (q[2, 0] - q[0, 0]) * (q[1, 1] - q[0, 1])
    if abs(d) < 1e-6: continue
    if p == 0: stretch.append((abs(d) / 2, t.area))
    x0, y0 = np.maximum(np.floor(q.min(0)).astype(int) - 2, 0); x1, y1 = np.minimum(np.ceil(q.max(0)).astype(int) + 3, N)
    xx, yy = np.meshgrid(np.arange(x0, x1), np.arange(y0, y1))
    b1 = ((xx - q[0, 0]) * (q[2, 1] - q[0, 1]) - (q[2, 0] - q[0, 0]) * (yy - q[0, 1])) / d
    b2 = ((q[1, 0] - q[0, 0]) * (yy - q[0, 1]) - (xx - q[0, 0]) * (q[1, 1] - q[0, 1])) / d
    b0 = 1 - b1 - b2; m = (np.minimum(np.minimum(b0, b1), b2) >= -1e-4)
    w = np.stack([b0, b1, b2], -1)[m]
    POS[yy[m], xx[m]] = w @ co[vi]; NOR[yy[m], xx[m]] = w @ vn[vi]; PT[yy[m], xx[m]] = p; IS[yy[m], xx[m]] = isle[t.polygon_index]
cover = (PT >= 0).mean()
px_per_m = math.sqrt(sum(a for a, _ in stretch) / sum(b for _, b in stretch))
ratio = np.array([math.sqrt(a / b) / px_per_m for a, b in stretch if b > 1e-5])
print("atlas cover %.2f, %d px/m at %d, stretch p5 %.2f p95 %.2f" % (cover, px_per_m, N, *np.percentile(ratio, [5, 95])))
for _ in range(14):                           # grow the islands, so filtering never reads the background
    hole = PT < 0
    for ax_, sh in ((0, 1), (0, -1), (1, 1), (1, -1)):
        src = np.roll(PT, sh, ax_); m = hole & (src >= 0)
        POS[m], NOR[m], IS[m], PT[m] = np.roll(POS, sh, ax_)[m], np.roll(NOR, sh, ax_)[m], np.roll(IS, sh, ax_)[m], src[m]
        hole &= ~m

# ---------- terry cloth: many short curls laid over each other ----------
rng = np.random.default_rng(7)
def blur(a, r):
    k = np.exp(-.5 * (np.fft.fftfreq(N)[:, None] ** 2 + np.fft.rfftfreq(N)[None] ** 2) * (2 * math.pi * r) ** 2)
    return np.fft.irfft2(np.fft.rfft2(a) * k, s=a.shape).astype(np.float32)
def noise(r):
    a = blur(rng.standard_normal((N, N)).astype(np.float32), r); return a / a.std()
px = px_per_m
LEN, WID = .0150 * px, max(.0019 * px, 1.7)      # coarse, clearly visible loops
cnt = int(N * N / (LEN * WID * 2) * 5)
steps = int(LEN / .8) + 1
ang = rng.uniform(0, 2 * math.pi, cnt); bend = rng.choice([-1, 1], cnt) * rng.uniform(1.2, 3.6, cnt)
L = LEN * rng.uniform(.7, 1.25, cnt); layer = rng.uniform(0, 1, cnt); tone = rng.integers(0, 256, cnt)
x, y = rng.uniform(0, N, cnt), rng.uniform(0, N, cnt)
key = np.zeros(N * N, np.int32)
off = range(-int(WID + 1), int(WID + 2))
for s in range(steps):
    u = s / (steps - 1); th = ang + bend * u
    x += np.cos(th) * L / steps; y += np.sin(th) * L / steps
    arch = 4 * u * (1 - u)                     # a loop rises in the middle and dives back at the ends
    for dy in off:
        for dx in off:
            ix, iy = np.floor(x).astype(int) + dx, np.floor(y).astype(int) + dy
            r2 = ((ix + .5 - x) ** 2 + (iy + .5 - y) ** 2) / WID ** 2
            ok = r2 < 1
            h = (.42 * layer + .28 * arch + .30 * np.sqrt(np.maximum(1 - r2, 0)))
            np.maximum.at(key, (iy[ok] % N) * N + ix[ok] % N, ((h[ok] * 4000).astype(np.int32) << 8) + tone[ok])
key = key.reshape(N, N); FIB = (key >> 8).astype(np.float32) / 4000; TONE = (key & 255).astype(np.float32) / 255 - .5
FIB = blur(FIB, .55); lo = blur(FIB, LEN * .35); CREV = np.clip((FIB - lo) / (FIB - lo).std(), -1.5, 2.3)

# ---------- masks ----------
def smooth(a, b, v): t = np.clip((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def srgb(r, g, b): return np.array([r, g, b], np.float32) / 255
BR, TN, DK, TH, TD = srgb(148, 94, 66), srgb(218, 160, 100), srgb(74, 48, 40), srgb(172, 138, 112), srgb(74, 44, 32)      # TH: pale seam thread, TD: the dark stitches round the belly
IV = srgb(250, 218, 168)                          # claws
rgb = np.ones((N, N, 3), np.float32) * BR
H = FIB * .0052                                # metres
fabric = np.isin(PT, (0, 1, 2)) | (PT < 0)
rgb[PT == 1] = TN; rgb[PT == 2] = DK
# belly patch: an egg drawn in front view, then wrapped by the 3D position
topz, botz, midz, halfw = Z(385), Z(662), Z(545), .205
dz = POS[..., 2] - midz; zr = np.where(dz > 0, topz - midz, midz - botz)
ex, ez = POS[..., 0] / halfw, dz / zr
k = np.sqrt(ex ** 2 + ez ** 2) + 1e-6
belly_zone = np.isin(IS, (0,)) & (POS[..., 1] < 0)
dist = (k - 1) * np.sqrt((ex * halfw) ** 2 + dz ** 2) / k          # signed metres from the edge, inside < 0
dist = np.where(belly_zone, dist, 1.0) + noise(6) * .0011 + np.clip(CREV, -1, 1) * .0012      # ragged, fuzzy edge
inside = 1 - smooth(-.0012, .0012, dist)
rgb = rgb * (1 - inside[..., None]) + TN * inside[..., None]
H += inside * .0065 * smooth(0, .020, -dist) + .0015 * inside      # the patch is a second, padded layer
groove = np.exp(-(np.maximum(dist, 0) / .0035) ** 2) * (dist > -.001) * (dist < .02)
dark = groove * .30
H -= groove * .0030
def thread(mask, depth=0.0, TH=TH):
    global rgb, H, dark
    rgb = rgb * (1 - mask[..., None]) + TH * mask[..., None]; H = H * (1 - .75 * mask) + (.0022 - depth) * .75 * mask
    dark = dark * (1 - mask)
# running stitch inside the patch edge
th = np.arctan2(dz / zr, ex); wob = .0011 * np.sin(th * 23) + .0007 * np.sin(th * 41 + 1)
ring_len = np.abs(th + math.pi / 2) * .222
ph = np.mod(ring_len / .0300 + .10 * np.sin(th * 9), 1)      # short stitches over the edge, each pulls the cloth in
tick = np.exp(-((ph - .5) * .0300 / .0042) ** 2) * np.exp(-((dist + .0050) / .0095) ** 4) * (dist < .5)
H -= tick * .0050; dark = np.maximum(dark, tick * .30)
dash = (1 - smooth(.0016, .0028, np.abs(ph - .5) * .0300)) * (1 - smooth(.0065, .0085, np.abs(dist + .0050)))
thread(dash * .85, .0016, TD)

# sewn seams: polylines on the surface
def tree(parts): return BVHTree.FromPolygons([v.co[:] for v in me.vertices], [p.vertices[:] for p in me.polygons if part[p.index] in parts])
bvh = tree((0,))                               # body only, or seams would cling to the eyes
def front(pts): return [bvh.ray_cast(Vector((X(a), -1, Z(b))), Vector((0, 1, 0)))[0] for a, b in pts]
def snap(pts): return [bvh.find_nearest(Vector(p))[0] for p in pts]
def dense(pts, step=.006, again=True):
    out = []
    for a, b in zip(pts, pts[1:]):
        n = max(1, int((b - a).length / step)); out += [a.lerp(b, i / n) for i in range(n)]
    out.append(pts[-1])
    return [bvh.find_nearest(p)[0] for p in out] if again else out
def seam(pts, parts, period=.030, ticks=True, width=.0030, strength=1.0, sewn=True):
    global H, dark
    P = np.array([p[:] for p in dense(pts)], np.float32)
    if all(abs(p[0]) < 1e-4 for p in pts): P[:, 0] = 0      # a centre seam stays on the mirror line
    box = np.isin(PT, parts) & np.all((POS > P.min(0) - .02) & (POS < P.max(0) + .02), -1)
    idx = np.argwhere(box)
    if not len(idx): print("empty seam"); return
    q = POS[box]; best = np.full(len(q), 9.0, np.float32); arc = np.zeros(len(q), np.float32); s0 = 0.0
    for a, b in zip(P, P[1:]):
        d = b - a; l = float(np.linalg.norm(d))
        if l < 1e-6: continue
        t = np.clip(((q - a) @ d) / l ** 2, 0, 1); r = np.linalg.norm(q - a - t[:, None] * d, axis=1)
        m = r < best; best[m] = r[m]; arc[m] = s0 + t[m] * l; s0 += l
    D = np.full((N, N), 9.0, np.float32); A = np.zeros((N, N), np.float32); D[box] = best; A[box] = arc
    D = np.abs(D + .0006 * np.sin(A * 210))
    g = np.exp(-(D / width) ** 2) * strength
    H -= g * .0036; H += .0010 * strength * np.exp(-((D - .010) / .006) ** 2); dark = np.maximum(dark, g * .34)
    if not sewn: return
    ph = np.mod(A / period, 1)
    run = (1 - smooth(.0012, .0021, D)) * (1 - smooth(.36, .42, np.abs(ph - .5)))
    tick = (1 - smooth(.0010, .0018, np.abs(np.abs(ph - .5) - .40) * period)) * (1 - smooth(.0050, .0065, D)) if ticks else 0 * run
    thread(np.maximum(run, tick) * .92, .0006)

def side(pts): return [bvh.ray_cast(Vector((1, y, Z(b))), Vector((-1, 0, 0)))[0] for y, b in pts]
def back(pts): return [bvh.ray_cast(Vector((X(a), 1, Z(b))), Vector((0, -1, 0)))[0] for a, b in pts]
def fold(pts, depth=.0062, width=.0100, shadow=.11):
    """A crease in the cloth that fades out at both ends, with a soft roll on each side."""
    global H, dark
    if any(p is None for p in pts): print("fold misses the body", pts); return
    curve = [Vector(p) for p in pts]
    for _ in range(2):                              # round the corners
        curve = [curve[0]] + [q for a, b in zip(curve, curve[1:]) for q in (a.lerp(b, .25), a.lerp(b, .75))] + [curve[-1]]
    P = np.array([p[:] for p in dense(curve, .010)], np.float32); box = np.isin(PT, (0,)) & np.all((POS > P.min(0) - .04) & (POS < P.max(0) + .04), -1)
    q = POS[box]
    if not len(q): return
    best = np.full(len(q), 9.0, np.float32); arc = np.zeros(len(q), np.float32); s0 = 0.0
    for a, b in zip(P, P[1:]):
        d = b - a; l = float(np.linalg.norm(d))
        if l < 1e-6: continue
        t = np.clip(((q - a) @ d) / l ** 2, 0, 1); r = np.linalg.norm(q - a - t[:, None] * d, axis=1)
        m = r < best; best[m] = r[m]; arc[m] = s0 + t[m] * l; s0 += l
    u = arc / s0; closed = [abs(p.x) < 1e-3 for p in (curve[0], curve[-1])]      # on the mirror line the fold runs on into the other half
    fade = (1 if closed[0] else smooth(0, .25, u)) * (1 if closed[1] else smooth(0, .30, 1 - u)); wd = width * (.65 + .35 * fade)
    g = np.exp(-(best / wd) ** 2) * fade; roll = np.exp(-((best - 2.3 * wd) / (1.3 * wd)) ** 2) * fade
    h = H[box]; H[box] = h - g * depth + roll * depth * .45
    k = dark[box]; dark[box] = np.maximum(k, g * shadow)
# folds first, so the stitches lie on top of them. Pixels are the front view of the reference, right half
for pts in ([(271, 432), (310, 440), (350, 430)], [(285, 486), (335, 474), (384, 446)], [(271, 528), (322, 534), (372, 516)], [(296, 590), (340, 582), (382, 556)]): fold(front(pts), .0070, .0125, .08)
for pts in ([(271, 360), (330, 366), (384, 352)], [(350, 376), (376, 388), (400, 408)], [(404, 470), (424, 500), (440, 520)], [(402, 596), (424, 588), (446, 566)],
            [(330, 676), (376, 664), (430, 634)], [(346, 704), (388, 708), (436, 690)], [(334, 162), (352, 180), (368, 196)], [(352, 306), (376, 308), (400, 296)]): fold(front(pts))
for pts in ([(271, 366), (320, 372), (376, 384)], [(330, 412), (362, 424), (394, 446)], [(271, 470), (318, 476), (366, 496)], [(340, 520), (374, 530), (412, 534)],
            [(271, 560), (330, 572), (392, 604)], [(330, 640), (376, 642), (428, 622)], [(284, 312), (330, 316), (384, 300)], [(340, 700), (385, 704), (436, 688)]): fold(back(pts))
for y0, y1, a, b in ((-.06, .12, 588, 604), (-.08, .12, 652, 636), (-.02, .16, 312, 296)): fold(side([(y0, a), ((y0 + y1) / 2, (a + b) / 2 + 6), (y1, b)]))
for pts in ([(424, 420), (440, 428), (462, 420)], [(446, 500), (466, 504), (492, 492)]): fold(front(pts), .0055); fold(back(pts), .0055)
# deep joins: neck, ankle, arm root, crotch
ring = lambda z, rx, rf, rb, n=13: [(rx * math.sin(a), -rf * math.cos(a) if math.cos(a) > 0 else -rb * math.cos(a), z) for a in np.linspace(0, math.pi, n)]
fold(snap(ring(.727, .207, .148, .174)), .0085, .0125, .34)
fold(snap([(LX + .11 * math.cos(a), LY + .14 * math.sin(a), .112) for a in np.linspace(0, 2 * math.pi, 25)]), .0060, .0110, .18)
seam(snap([(0, -.10, 1.00), (0, -.06, 1.035), (0, -.02, 1.08), (0, .05, 1.12), (0, .13, 1.08), (0, .20, .99), (0, .23, .88), (0, .21, .77), (0, .175, .727)]), (0,))
seam(snap([(0, .175, .727), (0, .21, .66), (0, .24, .53), (0, .255, .40), (0, .235, .28), (0, .17, .18)]), (0,))
seam(side([(.020, 205), (.026, 240), (.028, 280), (.026, 320)]), (0,))
seam(side([(.028, 590), (.024, 625), (.020, 660), (.016, 695), (.010, 735)]), (0,))
seam(front([(414, 384), (434, 418), (456, 456), (474, 496), (486, 536), (489, 558)]), (0,))
seam(back([(414, 384), (438, 420), (462, 460), (480, 500), (490, 540)]), (0,))
seam(front([(378, 655), (381, 685), (384, 720), (386, 742)]), (0,), ticks=False)
seam(snap([(LX + .14 * math.cos(a), LY + .17 * math.sin(a), .022) for a in np.linspace(0, 2 * math.pi, 25)]), (0,), period=.022, width=.0030)
# mouth: a soft fold, no thread
bvh = tree((1,))
zm = Z(400)
seam([bvh.ray_cast(Vector((x, -1, z)), Vector((0, 1, 0)))[0] for x, z in ((0, .838), (0, .818), (0, .800))], (1,), width=.0045, strength=.9, sewn=False)
seam([bvh.ray_cast(Vector((x, -1, z)), Vector((0, 1, 0)))[0] for x, z in ((-.050, .803), (-.028, .797), (0, .800), (.028, .797), (.050, .803))], (1,), width=.0050, strength=1.1, sewn=False)

# the ear front: a padded rim around a sunk middle
er = np.linalg.norm(POS - np.array(C[:], np.float32), axis=-1)
ear = (IS == 6) & (POS[..., 2] > .99)
H -= ear * .0060 * (1 - smooth(.030, .075, er)); dark = np.maximum(dark, ear * .30 * (1 - smooth(.010, .070, er)))      # shadow in the cupped middle, no drawn rim

# ---------- colour ----------
var = 1 + .016 * noise(.05 * px) + .022 * noise(.014 * px)
shade = 1 + .125 * CREV + .26 * TONE
shade = np.where((PT == 1) | (inside > .5), 1 + (shade - 1) * .62, shade)
shade = np.where(PT == 2, 1 + (shade - 1) * 1.1, shade)
f = np.clip(var * shade, .45, 1.6) * (1 - dark)
col = rgb * f[..., None]
warm = (CREV > .9)[..., None] * np.array([.060, .034, .018], np.float32); col = col + warm * fabric[..., None]
H += .0009 * noise(.035 * px)                   # soft lumps of the stuffing
ROUGH = np.full((N, N), .92, np.float32)
for p, c, r in ((3, srgb(222, 210, 206), .35), (4, srgb(14, 13, 14), .12), (6, IV, .38)):
    m = PT == p; col[m] = c; ROUGH[m] = r; H[m] = 0
m = PT == 6; low = smooth(.0, .050, np.where(POS[..., 2] > .2, POS[..., 2] - Z(590), POS[..., 2]))      # claws: paler tip, warm root
col[m] = (IV * (1.06 - .20 * low[..., None]))[m]
col = np.clip(col, 0, 1)
gy, gx = np.gradient(H * px)
nrm = np.stack([-gx, -gy, np.ones_like(gx)], -1) ; nrm[np.isin(PT, (3, 4, 6))] = (0, 0, 1)
nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)

def halve(a): return (a[::2, ::2] + a[1::2, ::2] + a[::2, 1::2] + a[1::2, 1::2]) / 4
def save(name, a, data):
    n = a.shape[0]; path = ROOT + "textures/" + name + ".png"; os.makedirs(ROOT + "textures", exist_ok=True)
    old = bpy.data.images.get(name)
    if old: bpy.data.images.remove(old)
    im = bpy.data.images.new(name, n, n, alpha=False, is_data=data)
    out = np.ones((n, n, 4), np.float32); out[..., :3] = a if a.ndim == 3 else a[..., None]
    im.pixels.foreach_set(out.ravel()); im.filepath_raw = path; im.file_format = 'PNG'; im.save(); bpy.data.images.remove(im)
    im = bpy.data.images.load(path); im.name = name; im.filepath = "//textures/" + name + ".png"
    im.colorspace_settings.name = 'Non-Color' if data else 'sRGB'; return im
n2 = halve(nrm); n2 /= np.linalg.norm(n2, axis=-1, keepdims=True)
T_COL = save("teddy_bear_basecolor", halve(col), False)
T_NRM = save("teddy_bear_normal", n2 * .5 + .5, True)
T_RGH = save("teddy_bear_roughness", halve(ROUGH), True)

# ---------- materials: the fabric ones share the atlas, so they can merge into one draw call on export ----------
def mat(name, sheen=0.0, atlas=True):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name); m.use_nodes = True
    t = m.node_tree; t.nodes.clear(); out = t.nodes.new("ShaderNodeOutputMaterial"); b = t.nodes.new("ShaderNodeBsdfPrincipled"); b.location = (-300, 0)
    t.links.new(b.outputs[0], out.inputs[0]); m.use_backface_culling = True
    if atlas:
        for i, (im, sock) in enumerate(((T_COL, "Base Color"), (T_RGH, "Roughness"), (T_NRM, None))):
            n = t.nodes.new("ShaderNodeTexImage"); n.image = im; n.location = (-900, 300 - 300 * i)
            if sock: t.links.new(n.outputs[0], b.inputs[sock])
            else:
                nm = t.nodes.new("ShaderNodeNormalMap"); nm.location = (-550, -300); nm.uv_map = "UVMap"
                t.links.new(n.outputs[0], nm.inputs["Color"]); t.links.new(nm.outputs[0], b.inputs["Normal"])
        if sheen:
            b.inputs["Sheen Weight"].default_value = sheen; b.inputs["Sheen Roughness"].default_value = .55
            b.inputs["Sheen Tint"].default_value = (1, .86, .74, 1); b.inputs["Specular IOR Level"].default_value = .15
    return m, b
MATS = [mat("MAT_Fabric_Brown", .22)[0], mat("MAT_Fabric_LightBrown", .15)[0], mat("MAT_Fabric_DarkBrown", .08)[0], mat("MAT_Eye_Base")[0], mat("MAT_Eye_Pupil")[0]]
clear, b = mat("MAT_Eye_ClearPlastic", atlas=False); MATS += [clear, mat("MAT_Claw")[0]]
b.inputs["Base Color"].default_value = (.6, .56, .56, 1); b.inputs["Roughness"].default_value = .04; b.inputs["Alpha"].default_value = .08
clear.surface_render_method = 'BLENDED'; clear.diffuse_color = (1, 1, 1, .1)
for m, c in zip(MATS[:5] + MATS[6:], (BR, TN, DK, srgb(222, 208, 202), srgb(14, 13, 14), IV)): m.diffuse_color = (*c, 1)

# ---------- final objects ----------
def finish(name, parts, mirrored, col_name):
    b = bmesh.new(); b.from_mesh(half.data); pl = b.faces.layers.int["part"]; ul = b.loops.layers.uv.active
    bmesh.ops.delete(b, geom=[f for f in b.faces if f[pl] not in parts], context='FACES')
    if mirrored:
        src = list(b.faces); new = {}
        for v in list(b.verts): new[v] = v if abs(v.co.x) < 1e-6 else b.verts.new((-v.co.x, v.co.y, v.co.z))
        for f in src:
            g = b.faces.new([new[l.vert] for l in reversed(f.loops)]); g[pl] = f[pl]; g.smooth = True
            for a, c in zip(reversed(f.loops), g.loops): c[ul].uv = a[ul].uv
    m = bpy.data.meshes.new(name); b.to_mesh(m); b.free()
    for e in m.edges: e.use_seam = False
    for p in sorted(parts): m.materials.append(MATS[p])
    order = sorted(parts)
    for p, a in zip(m.polygons, m.attributes["part"].data): p.material_index = order.index(a.value)
    for n in ("part", "isle"): m.attributes.remove(m.attributes[n])
    o = bpy.data.objects.new(name, m); o[TAG] = 1; bpy.data.collections[col_name].objects.link(o); return o
OBJ = [finish("Body_Mesh", {0}, True, "Body_Mesh"), finish("Muzzle", {1}, False, "Muzzle"), finish("Nose", {2}, False, "Nose"), finish("Claws", {6}, True, "Body_Mesh"),
       finish("Eye_Base", {3}, True, "Eyes"), finish("Eye_ClearPlastic", {5}, True, "Eyes")]
src_uv = half.data.uv_layers.active
first = min(p.index for p in half.data.polygons if part[p.index] == 4)
pupil_uv = [src_uv.data[l].uv[:] for p in half.data.polygons if part[p.index] == 4 for l in p.loop_indices]
for side, nm in ((1, "L"), (-1, "R")):
    b = pupil(side); m = bpy.data.meshes.new("Eye_Pupil_" + nm); b.to_mesh(m); b.free()
    for i, d in enumerate(m.uv_layers["UVMap"].data): d.uv = pupil_uv[i]
    for n in ("part", "isle"): m.attributes.remove(m.attributes[n])
    m.materials.append(MATS[4]); o = bpy.data.objects.new("Eye_Pupil_" + nm, m); o[TAG] = 1; bpy.data.collections["Eyes"].objects.link(o); OBJ.append(o)
bpy.data.objects.remove(half, do_unlink=True)
bm.free()
tot = 0
for o in OBJ:
    b = bmesh.new(); b.from_mesh(o.data); t = sum(len(f.verts) - 2 for f in b.faces); tot += t
    print(o.name, "verts", len(b.verts), "tris", t, "open edges", sum(e.is_boundary for e in b.edges), "bad edges", sum(len(e.link_faces) > 2 for e in b.edges),
          "loose", sum(not v.link_faces for v in b.verts), "tiny", sum(f.calc_area() < 1e-7 for f in b.faces), "volume %.4f" % b.calc_volume(signed=True)); b.free()
globals()["TOTAL"] = tot; print("TOTAL TRIS", tot, "height", max((o.matrix_world @ v.co).z for o in OBJ for v in o.data.vertices))

# ---------- display light: brown reads about (150, 93, 60) like the front picture ----------
for n, e in (("Light_Key", 95), ("Light_Fill", 26), ("Light_Back", 45)): bpy.data.objects[n].data.energy = e
next(n for n in bpy.context.scene.world.node_tree.nodes if n.type == "MAP_RANGE").inputs["To Min"].default_value = .33
