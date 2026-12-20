"""Overlay the render on a reference picture. Grey-brown = both, red = only in the picture, blue = only in the model."""
import bpy, numpy as np, os
ROOT = bpy.path.abspath("//")          # the .blend lives in this folder
TMP = bpy.app.tempdir
def px(path):
    im = bpy.data.images.load(path); w, h = im.size
    a = np.empty(w * h * 4, dtype=np.float32); im.pixels.foreach_get(a); bpy.data.images.remove(im)
    return a.reshape(h, w, 4)[::-1]
def fill(m):
    out = m.copy()
    for y in range(m.shape[0]):           # close bright gaps of the eyes only, keep the gaps at the horns and feet
        xs = np.where(m[y])[0]
        if len(xs) < 2: continue
        for i in np.where(np.diff(xs) > 1)[0]:
            if 225 < y < 385 and xs[i+1] - xs[i] < 140: out[y, xs[i]:xs[i+1]] = True
    return out
def refmask(file):
    a = px(ROOT + "references/" + file)[..., :3]
    mx, mn = a.max(2), a.min(2)
    return a, fill(((mx - mn) / (mx + 1e-5) > .115) | (mx < .62))
def render(cam, path, res=900):
    s = bpy.context.scene; old = (s.camera, s.render.film_transparent, s.render.resolution_x, s.render.resolution_y, s.render.filepath)
    g = bpy.data.objects["Ground"]; hid = g.hide_render; g.hide_render = True
    s.camera = bpy.data.objects[cam]; s.render.film_transparent = True
    s.render.resolution_x = s.render.resolution_y = res; s.render.resolution_percentage = 100; s.render.filepath = path
    s.render.image_settings.file_format = 'PNG'; s.render.image_settings.color_mode = 'RGBA'
    bpy.ops.render.render(write_still=True)
    g.hide_render = hid
    s.camera, s.render.film_transparent, s.render.resolution_x, s.render.resolution_y, s.render.filepath = old
    return px(path)
def box(m):
    ys, xs = np.where(m.sum(1) > 3)[0], np.where(m.sum(0) > 3)[0]
    return ys[0], ys[-1], xs[0], xs[-1]
def compare(cam, file, out, rows=()):
    ref, rm = refmask(file); r = render(cam, TMP + "r.png")
    k = r[..., 3] > .5; a, b = box(rm), box(k)
    sc = (b[1] - b[0]) / (a[1] - a[0]); h, w = rm.shape
    best = None
    for dx in range(-24, 25, 2):
        c0, c1 = (a[2] + a[3]) / 2 + dx, (b[2] + b[3]) / 2
        yy = np.clip(((np.arange(h) - a[0]) * sc + b[0]).round().astype(int), 0, k.shape[0] - 1)
        xx = np.clip(((np.arange(w) - c0) * sc + c1).round().astype(int), 0, k.shape[1] - 1)
        mm = k[np.ix_(yy, xx)]; iou = (mm & rm).sum() / (mm | rm).sum()
        if best is None or iou > best[0]: best = (iou, dx, mm, r[np.ix_(yy, xx)])
    iou, dx, mm, rr = best
    al = rr[..., 3:4]; comp = rr[..., :3] * al + (1 - al)
    ov = ref * .5 + comp * .5
    ov[rm & ~mm] = (1, .1, .1); ov[mm & ~rm] = (.1, .3, 1)
    sheet = np.ones((h, w * 3, 4), np.float32); sheet[:, :w, :3] = ref; sheet[:, w:2*w, :3] = comp; sheet[:, 2*w:, :3] = ov
    im = bpy.data.images.new("cmp", w * 3, h); im.pixels.foreach_set(sheet[::-1].ravel()); im.filepath_raw = out; im.file_format = 'PNG'; im.save(); bpy.data.images.remove(im)
    print(cam, "IoU %.4f dx %d" % (iou, dx))
    for y in rows:
        p, q = np.where(rm[y])[0], np.where(mm[y])[0]
        if len(p) and len(q): print(y, "left %+d right %+d" % (q[0] - p[0], q[-1] - p[-1]), end=" | ")
    print()
    return iou
