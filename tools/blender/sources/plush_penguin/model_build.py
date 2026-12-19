"""Phase C + D: unwrap the half mesh, paint the atlas (colour, normal, roughness) and build the final objects.
The left and right halves share the same texture space, so a 1024 atlas looks almost as sharp as a 1448 one."""
import bpy, bmesh, math, os
import numpy as np
ROOT = bpy.path.abspath("//")
exec(open(ROOT + "model_mesh.py").read())
SIZE = globals().get("SIZE", 2048)          # painted at this size, saved at half
TAG = "penguin_model"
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
LEN, WID = .0165 * px, max(.00165 * px, 1.25)
cnt = int(N * N / (LEN * WID * 2) * 7)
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
BR, TN, OR = srgb(83, 78, 81), srgb(236, 215, 188), srgb(234, 163, 56)
TH = srgb(160, 134, 108)                        # tan thread on charcoal; darker on the light fabrics
rgb = np.ones((N, N, 3), np.float32) * BR
H = FIB * .0052                                # metres
fabric = np.isin(PT, (0, 1)) | (PT < 0)
orange = (PT == 1) | np.isin(IS, (7, 8))
rgb[orange] = OR
dark = np.zeros((N, N), np.float32)
def tree(parts): return BVHTree.FromPolygons([v.co[:] for v in me.vertices], [p.vertices[:] for p in me.polygons if part[p.index] in parts])
bvh = tree((0,))                               # body only, or seams would cling to the eyes
def wrap(half):                                # front-picture outline (half distance, row) laid on the skin
    P = []
    for a, b in zip(half, half[1:]):
        n = max(1, int(math.hypot(b[0] - a[0], b[1] - a[1]) / 6)); P += [(a[0] + (b[0] - a[0]) * i / n, a[1] + (b[1] - a[1]) * i / n) for i in range(n)]
    P = np.array(P + [half[-1]], float)
    for _ in range(6): P[1:-1] = (P[:-2] + 2 * P[1:-1] + P[2:]) / 4
    hits = [bvh.ray_cast(Vector((max(a, .3) * S, -1, Z(b))), Vector((0, 1, 0)))[0] for a, b in P]
    return P, np.array([h[:] for h in hits if h], np.float32)
def along(P, box):                             # distance to a 3D polyline and length along it, for the texels in box
    q = POS[box]; best = np.full(len(q), 9.0, np.float32); arc = np.zeros(len(q), np.float32); s0 = 0.0
    for a, b in zip(P, P[1:]):
        d = b - a; l = float(np.linalg.norm(d))
        if l < 1e-6: continue
        t = np.clip(((q - a) @ d) / l ** 2, 0, 1); r = np.linalg.norm(q - a - t[:, None] * d, axis=1)
        m = r < best; best[m] = r[m]; arc[m] = s0 + t[m] * l; s0 += l
    D = np.full((N, N), 9.0, np.float32); A = np.zeros((N, N), np.float32); D[box] = best; A[box] = arc
    return D, A, s0
def within(P):                                 # inside the outline, seen from the front
    qx, qy = POS[..., 0] / S, 1169 - POS[..., 2] / S; c = np.zeros((N, N), bool); P = np.vstack([P, [(0, P[-1][1])], [(0, P[0][1])]])
    for a, b in zip(P, np.roll(P, -1, 0)):
        if a[1] == b[1]: continue
        c ^= ((a[1] > qy) != (b[1] > qy)) & (qx < (b[0] - a[0]) * (qy - a[1]) / (b[1] - a[1]) + a[0])
    return c
# the cream fabric: face and belly are one outline, so they stay joined at the neck
FACE = [(0, 262), (10, 250), (24, 236), (44, 222), (66, 214), (90, 212), (112, 217), (134, 228), (154, 244), (170, 260), (184, 280), (194, 300),
        (205, 320), (213, 340), (219, 360), (222, 380), (221, 400), (215, 420), (206, 440), (191, 460), (167, 480), (141, 496), (128, 508)]
BELLY = [(136, 530), (146, 550), (158, 572), (173, 600), (191, 640), (207, 680), (219, 720), (230, 760), (239, 800), (242, 830), (243, 860), (239, 890),
         (230, 920), (217, 945), (200, 968), (178, 988), (150, 1006), (118, 1022), (85, 1037), (45, 1048), (0, 1052)]
FRONT = np.isin(IS, (0, 2)) & (PT == 0)
P2, P3 = wrap(FACE + BELLY); D, ARC, _ = along(P3, FRONT)
dist = np.where(FRONT, np.where(within(P2), -D, D), 1.0) + blur(noise(4), 1) * .0011      # a slightly ragged fleece edge
inside = 1 - smooth(-.0012, .0012, dist)
rgb = rgb * (1 - inside[..., None]) + TN * inside[..., None]
light = np.maximum(inside, orange)
H *= 1 - .38 * light - .22 * (PT == 1)                    # shorter loops on the light fabrics
H += inside * .0030 * smooth(0, .010, -dist) + .0012 * inside      # the cream fabric is a second, padded layer
groove = np.exp(-(np.maximum(dist, 0) / .0035) ** 2) * (dist > -.001) * (dist < .02)
dark = groove * .30
H -= groove * .0030
def thread(mask, depth=0.0, tone=None):
    global rgb, H, dark
    c = TH if tone is None else tone
    rgb = rgb * (1 - mask[..., None]) + c * mask[..., None]; H = H * (1 - .75 * mask) + (.0022 - depth) * .75 * mask
    dark = dark * (1 - mask)
# running stitch: the round belly panel, and the side edge of the face
TH_CREAM, TH_ORANGE = srgb(137, 103, 68), srgb(150, 96, 34)
def running(line, arc, period, zone):
    global H, dark
    line = np.abs(line + .0009 * np.sin(arc * 97) + .0006 * np.sin(arc * 171 + 1)); ph = np.mod(arc / period + .10 * np.sin(arc * 41), 1)
    sunk = np.exp(-(line / .0050) ** 2) * zone
    H -= sunk * .0032; dark = np.maximum(dark, sunk * .13)
    thread((1 - smooth(.0019, .0029, line)) * (1 - smooth(.25, .30, np.abs(ph - .5))) * zone, .0012, TH_CREAM)
PANEL = [(0, 551), (45, 555), (85, 570), (120, 593), (150, 628), (175, 675), (197, 725), (210, 780), (216, 835), (213, 890), (200, 935), (178, 972), (145, 1002), (100, 1023), (50, 1034), (0, 1037)]
D1, A1, L1 = along(wrap(PANEL)[1], FRONT); running(D1, A1 * (round(L1 / .0345) * .0345 / L1), .0345, FRONT * 1.0)
running(dist + .0125, ARC, .031, FRONT * smooth(.765, .785, POS[..., 2]) * (1 - smooth(.985, 1.0, POS[..., 2])))

# sewn seams: polylines on the surface
def front(pts): return [bvh.ray_cast(Vector((X(a), -1, Z(b))), Vector((0, 1, 0)))[0] for a, b in pts]
def snap(pts): return [bvh.find_nearest(Vector(p))[0] for p in pts]
def dense(pts, step=.006, again=True):
    out = []
    for a, b in zip(pts, pts[1:]):
        n = max(1, int((b - a).length / step)); out += [a.lerp(b, i / n) for i in range(n)]
    out.append(pts[-1])
    return [bvh.find_nearest(p)[0] for p in out] if again else out
def seam(pts, parts, period=.030, ticks=True, width=.0030, strength=1.0, sewn=True, tone=None):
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
    run = (1 - smooth(.0018, .0028, D)) * (1 - smooth(.36, .42, np.abs(ph - .5)))
    tick = (1 - smooth(.0010, .0018, np.abs(np.abs(ph - .5) - .40) * period)) * (1 - smooth(.0050, .0065, D)) if ticks else 0 * run
    thread(np.maximum(run, tick) * .92, .0006, tone)
seam(snap([(0, -.232, 1.0), (0, -.217, 1.04), (0, -.186, 1.09), (0, -.14, 1.13), (0, -.06, 1.17), (0, .01, 1.18), (0, .10, 1.16), (0, .20, 1.10), (0, .27, .99), (0, .28, .88), (0, .24, .78), (0, .20, .724)]), (0,))
seam(snap([(0, .20, .722), (0, .23, .64), (0, .28, .50), (0, .29, .38), (0, .265, .26), (0, .18, .135)]), (0,), strength=.8)
seam(snap([(0, .005, 1.18), (.10, .003, 1.165), (.20, .0, 1.09), (.255, .006, .99), (.277, .016, .88), (.268, .022, .80), (.22, .024, .735)]), (0,))
seam(front([(858, 574), (884, 620), (916, 670), (946, 720), (974, 775), (995, 830), (1011, 885)]), (0,))
seam(snap([(LX, -.195, .112), (LX, -.208, .085), (LX, -.214, .048)]), (0,), period=.026, tone=TH_ORANGE)
seam(snap([(LX + .125 * math.cos(a), LY + .152 * math.sin(a), .036) for a in np.linspace(0, 2 * math.pi, 33)]), (0,), period=.027, ticks=False, width=.0030, tone=TH_ORANGE)
# where charcoal meets the orange foot, and the fold between head and body
seam(snap([(LX + .10 * math.cos(a), LY + .125 * math.sin(a), .112 + .014 * math.cos(a)) for a in np.linspace(0, 2 * math.pi, 33)]), (0,), width=.0040, strength=.8, sewn=False)
# beak: a soft fold between the two halves, no thread
bvh = tree((1,))
seam(snap([(BEAK[0] + .10 * math.sin(a), BEAK[1] - .122 * math.cos(a), BEAK[2] + .004 * math.cos(a)) for a in np.linspace(-1.45, 1.45, 25)]), (1,), width=.0042, strength=.75, sewn=False)

# ---------- colour ----------
var = 1 + .006 * noise(.05 * px) + .016 * noise(.010 * px)
shade = 1 + .095 * CREV + .20 * TONE
shade = 1 + (shade - 1) * (1.35 - .88 * light)          # dark terry shows its loops more than the light fabrics
f = np.clip(var * shade, .45, 1.6) * (1 - dark)
col = rgb * f[..., None]
warm = (CREV > .9)[..., None] * np.array([.048, .044, .044], np.float32); col = col + warm * fabric[..., None]
H += .0003 * noise(.035 * px)                   # soft lumps of the stuffing
ROUGH = np.full((N, N), .92, np.float32)
for p, c, r in ((3, srgb(232, 226, 220), .35), (4, srgb(14, 13, 14), .12)):
    m = PT == p; col[m] = c; ROUGH[m] = r; H[m] = 0
col = np.clip(col, 0, 1)
gy, gx = np.gradient(H * px)
nrm = np.stack([-gx, -gy, np.ones_like(gx)], -1) ; nrm[np.isin(PT, (3, 4))] = (0, 0, 1)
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
T_COL = save("plush_penguin_basecolor", halve(col), False)
T_NRM = save("plush_penguin_normal", n2 * .5 + .5, True)
T_RGH = save("plush_penguin_roughness", halve(ROUGH), True)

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
            b.inputs["Sheen Tint"].default_value = (1, .95, .90, 1); b.inputs["Specular IOR Level"].default_value = .15
    return m, b
MATS = [mat("MAT_Fabric_Charcoal", .10)[0], mat("MAT_Fabric_Orange", .12)[0], mat("MAT_Fabric_Cream", .10)[0], mat("MAT_Eye_Base")[0], mat("MAT_Eye_Pupil")[0]]
clear, b = mat("MAT_Eye_ClearPlastic", atlas=False); MATS.append(clear)
b.inputs["Base Color"].default_value = (.6, .56, .56, 1); b.inputs["Roughness"].default_value = .04; b.inputs["Alpha"].default_value = .08
clear.surface_render_method = 'BLENDED'; clear.diffuse_color = (1, 1, 1, .1)
for m, c in zip(MATS, (BR, OR, TN, srgb(232, 226, 220), srgb(14, 13, 14))): m.diffuse_color = (*c, 1)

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
OBJ = [finish("Body_Mesh", {0}, True, "Body_Mesh"), finish("Beak", {1}, False, "Beak"),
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

# ---------- display light: charcoal reads about (85, 80, 83) like the front picture ----------
for n, e in (("Light_Key", 95), ("Light_Fill", 26), ("Light_Back", 45)): bpy.data.objects[n].data.energy = e
next(n for n in bpy.context.scene.world.node_tree.nodes if n.type == "MAP_RANGE").inputs["To Min"].default_value = .33

# the approved Phase B shapes stay in the file, out of the way
keep = bpy.data.collections.get("Blockout_PhaseB") or bpy.data.collections.new("Blockout_PhaseB")
if keep.name not in bpy.data.collections["PlushPenguin"].children: bpy.data.collections["PlushPenguin"].children.link(keep)
for o in [o for o in bpy.data.objects if o.name.startswith("Blockout_")]:
    for c in list(o.users_collection): c.objects.unlink(o)
    keep.objects.link(o); o.hide_set(True); o.hide_viewport = o.hide_render = True
