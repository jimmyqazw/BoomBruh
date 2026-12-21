"""Makes the plush cat or raccoon from the plush dog: other ears, muzzle, tail, markings and fur colour.

blender -b --factory-startup --python plush_variant.py -- cat|raccoon skinned/plush_dog.glb out.glb [dog_texture]
dog_texture: a larger colour texture of the dog to start from (the 2048 one of the high quality version).
The result still has the dog's bones; tools/blender/ragdoll_parts.py then cuts it into rigid parts.
"""
import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
import ragdoll_parts as parts  # noqa: E402

# Linear-ish multipliers are avoided on purpose: colours are sRGB, as painted.
LOOK = {
    "cat": {"fur": (0.93, 0.87, 0.77), "dark": (0.86, 0.49, 0.22), "light": (0.95, 0.62, 0.62), "nose": (0.85, 0.42, 0.45)},
    "raccoon": {"fur": (0.60, 0.58, 0.57), "dark": (0.20, 0.18, 0.19), "light": (0.91, 0.88, 0.82), "nose": (0.10, 0.09, 0.10)},
}
DARK, LIGHT, BLACK = Vector((0.578, 0.3)), Vector((0.02, 0.51)), Vector((0.304, 0.025))


def paint(look):
    image = next(i for i in bpy.data.images if i.name.endswith("basecolor"))
    w, h = image.size
    px = np.empty(w * h * 4, dtype=np.float32)
    image.pixels.foreach_get(px)
    px = px.reshape(h, w, 4)
    rgb = px[..., :3].copy()
    high, low = rgb.max(-1), rgb.min(-1)
    sat = (high - low) / np.maximum(high, 1e-4)
    u, v = np.meshgrid((np.arange(w) + 0.5) / w, (np.arange(h) + 0.5) / h)
    box = lambda a, b, c, d: (u > a) & (u < b) & (v > c) & (v < d)
    nose = box(0.72, 0.83, 0.535, 0.655)
    tag = (u - 0.04) ** 2 + (v - 0.51) ** 2 < 0.043 ** 2
    collar = box(0.495, 0.61, 0.10, 0.49) & (rgb[..., 1] < 0.36 * rgb[..., 0])
    for _ in range(3 * w // 1024):  # over the soft edge of the band, not the body fur around it
        collar |= np.roll(collar, 1, 0) | np.roll(collar, -1, 0) | np.roll(collar, 1, 1) | np.roll(collar, -1, 1)
    fur = (sat > 0.42) & ~nose
    mean = np.median(rgb[fur & ~tag & ~collar], axis=0)
    shade = (rgb @ np.array([0.3, 0.59, 0.11])) / float(mean @ np.array([0.3, 0.59, 0.11]))
    out = rgb.copy()
    out[fur] = np.clip(np.array(look["fur"]) * shade[fur, None], 0, 1)
    # Patches of other colours take the grain of the plain fur beside them.
    plain = np.clip(shade[int(0.86 * h):int(0.98 * h), int(0.45 * w):int(0.65 * w)], 0.8, 1.2)
    tile = np.tile(plain, (h // plain.shape[0] + 1, w // plain.shape[1] + 1))[:h, :w]
    for mask, name in ((collar, "dark"), (tag, "light"), (nose, "nose")):
        out[mask] = np.clip(np.array(look[name]) * tile[mask, None], 0, 1)
    px[..., :3] = out
    image.pixels.foreach_set(px.ravel())
    image.update()
    image.pack()


class Maker:
    def __init__(self, bm, uv):
        self.bm, self.uv = bm, uv

    def add(self, make, place, at, scale=0.03):
        """Adds one closed shape; its faces take the flat colour around `at` in the atlas."""
        known = set(self.bm.verts)
        make(self.bm)
        verts = [v for v in self.bm.verts if v not in known]
        for v in verts:
            spot = v.co.copy()
            for loop in v.link_loops:
                loop[self.uv].uv = at + Vector((spot.x, spot.y)).normalized() * 0.5 * scale if spot.xy.length > 1e-6 else at
            v.co = place(spot)
        for f in {f for v in verts for f in v.link_faces}:
            f.smooth = True
        return verts

    def ball(self, centre, size, at, seg=8, rings=5, turn=None):
        rot = turn or Matrix.Identity(3)
        self.add(lambda b: bmesh.ops.create_uvsphere(b, u_segments=seg, v_segments=rings, radius=1.0),
                 lambda c: Vector(centre) + rot @ Vector((c.x * size[0], c.y * size[1], c.z * size[2])), at)

    def spike(self, base, tip, r, flat, at, seg=6):
        """A rounded cone from base to tip; flat squashes it front to back."""
        base, tip = Vector(base), Vector(tip)
        up = (tip - base).normalized()
        front = Vector((0, 1, 0))
        front = (front - up * front.dot(up)).normalized()
        side = front.cross(up)
        length = (tip - base).length

        def make(b):
            bmesh.ops.create_cone(b, cap_ends=True, cap_tris=True, segments=seg, radius1=1.0, radius2=0.12, depth=1.0)
        self.add(make, lambda c: base + side * c.x * r + front * c.y * r * flat + up * (c.z + 0.5) * length, at)

    def tail(self, points, radii, colours, seg=7):
        """Closed tube along points; ring k to k + 1 takes colours[k]."""
        rings = []
        for k, p in enumerate(points):
            a, b = points[max(k - 1, 0)], points[min(k + 1, len(points) - 1)]
            along = (Vector(b) - Vector(a)).normalized()
            x = Vector((1, 0, 0))
            y = along.cross(x).normalized()
            rings.append([self.bm.verts.new(Vector(p) + (x * math.cos(t) + y * math.sin(t)) * radii[k])
                          for t in (2 * math.pi * i / seg for i in range(seg))])

        def face(verts, at):
            f = self.bm.faces.new(verts)
            f.smooth = True
            for i, loop in enumerate(f.loops):
                loop[self.uv].uv = at + Vector(((i & 1) * 0.012, (i >> 1) * 0.012))
        for k in range(len(rings) - 1):
            for i in range(seg):
                j = (i + 1) % seg
                face((rings[k][i], rings[k][j], rings[k + 1][j], rings[k + 1][i]), colours[k])
        face(list(reversed(rings[0])), colours[0])
        face(rings[-1], colours[-1])


def main(kind, source, target, texture=None):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=source)
    for extra in [o for o in bpy.data.objects if o.name.startswith("Icosphere")]:
        bpy.data.objects.remove(extra)
    if texture:
        image = next(i for i in bpy.data.images if i.name.endswith("basecolor"))
        name = image.name
        image.user_remap(bpy.data.images.load(texture))
        bpy.data.images.remove(image)
        bpy.data.images[os.path.basename(texture)].name = name
    mesh = next(o for o in bpy.data.objects if o.type == "MESH")
    bm = bmesh.new()
    bm.from_mesh(mesh.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    uv = bm.loops.layers.uv.active
    fur_at = None
    for group in parts.islands(bm):
        verts = {v for f in group for v in f.verts}
        lo = Vector([min(v.co[i] for v in verts) for i in range(3)])
        hi = Vector([max(v.co[i] for v in verts) for i in range(3)])
        mid = (lo + hi) / 2
        ear = abs(mid.x) > 0.2 and mid.z > 0.8
        collar = hi.x - lo.x > 0.4 and hi.z - lo.z < 0.1
        tag = hi.z < 0.76 and lo.z > 0.6
        tail = hi.y < -0.1 and hi.z < 0.5
        muzzle = hi.x - lo.x > 0.25 and mid.z > 0.8 and mid.y > 0.2 and len(group) < 200
        nose = 0.1 < hi.x - lo.x < 0.13 and mid.y > 0.3
        if ear or collar or tag or tail:
            bmesh.ops.delete(bm, geom=list(verts), context="VERTS")
        elif muzzle:
            size = Vector((0.82, 0.62, 0.72)) if kind == "cat" else Vector((0.74, 1.0, 0.78))
            for v in verts:
                v.co = Vector((v.co.x * size.x, lo.y + (v.co.y - lo.y) * size.y, mid.z - 0.005 + (v.co.z - mid.z) * size.z))
        elif nose:
            for v in verts:
                if kind == "cat":
                    v.co = Vector((v.co.x * 0.62, v.co.y - 0.072, 0.905 + (v.co.z - mid.z) * 0.55))
                else:
                    v.co = Vector((v.co.x * 0.8, v.co.y, 0.905 + (v.co.z - mid.z) * 0.75))
    make = Maker(bm, uv)
    fur_at = Vector((0.55, 0.92))
    look = LOOK[kind]
    if kind == "cat":
        for s in (-1, 1):
            make.spike((0.125 * s, 0.0, 1.06), (0.18 * s, 0.0, 1.218), 0.092, 0.5, DARK)
            make.spike((0.128 * s, 0.028, 1.085), (0.174 * s, 0.018, 1.188), 0.058, 0.5, LIGHT)
            for dz in (-0.028, 0.0, 0.028):
                make.spike((0.07 * s, 0.27, 0.85 + dz * 0.5), (0.235 * s, 0.25, 0.855 + dz * 1.5), 0.008, 1.0, BLACK, seg=3)
            # Stripes on the cheeks and flanks.
            make.ball((0.172 * s, 0.07, 0.93), (0.03, 0.07, 0.016), DARK, 6, 4)
            make.ball((0.178 * s, 0.05, 0.98), (0.03, 0.06, 0.016), DARK, 6, 4)
        for x, z in ((-0.05, 1.12), (0.0, 1.13), (0.05, 1.12)):
            make.ball((x, 0.135, z), (0.014, 0.05, 0.05), DARK, 6, 4)
        path = [(0, -0.20, 0.28), (0, -0.30, 0.27), (0, -0.375, 0.33), (0, -0.40, 0.42), (0, -0.385, 0.51), (0, -0.345, 0.57)]
        make.tail(path, [0.035, 0.042, 0.044, 0.044, 0.042, 0.022], [fur_at, DARK, fur_at, DARK, DARK])
    else:
        for s in (-1, 1):
            make.ball((0.135 * s, 0.0, 1.145), (0.07, 0.035, 0.075), DARK, 8, 6)
            make.ball((0.137 * s, 0.022, 1.145), (0.045, 0.028, 0.05), LIGHT, 7, 5)
            # The mask: a slanted dark patch under each eye, and a pale brow over it.
            tilt = Matrix.Rotation(0.5 * s, 3, "Y")
            make.ball((0.092 * s, 0.155, 0.995), (0.105, 0.062, 0.07), DARK, 10, 6, tilt)
            make.ball((0.085 * s, 0.135, 1.075), (0.07, 0.05, 0.022), LIGHT, 8, 5, Matrix.Rotation(0.35 * s, 3, "Y"))
        path = [(0, -0.18, 0.27), (0, -0.27, 0.24), (0, -0.355, 0.25), (0, -0.42, 0.31), (0, -0.455, 0.39), (0, -0.46, 0.47), (0, -0.44, 0.54)]
        make.tail(path, [0.045, 0.075, 0.088, 0.09, 0.086, 0.07, 0.025], [fur_at, DARK, fur_at, DARK, fur_at, DARK], 8)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    added = [g for g in parts.islands(bm)]
    for g in added:
        bmesh.ops.recalc_face_normals(bm, faces=g)
    bm.to_mesh(mesh.data)
    bm.free()
    paint(look)
    name = "plush_" + kind
    mesh.name = mesh.data.name = name
    for m in mesh.data.materials:
        if m.name.startswith("plush_dog"):
            m.name = name
    for i in bpy.data.images:
        i.name = i.name.replace("plush_dog", name)
    bpy.ops.export_scene.gltf(filepath=target, export_format="GLB", export_yup=True, export_animations=False,
                              export_image_format="JPEG", export_jpeg_quality=90)


if __name__ == "__main__":
    main(*sys.argv[sys.argv.index("--") + 1:])
