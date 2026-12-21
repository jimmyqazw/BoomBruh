"""Blender (background) script for the character themes (T-505): which texels take the main and the second colour,
and the cloth patterns.

blender -b --factory-startup --python tools/blender/theme_masks.py -- masks|patterns|all

masks: for every character .glb, <same name>_mask.png beside it. Red: the main colour goes here (fur), green: the
second colour (belly, muzzle, paws, collar). Black keeps its own colour: eyes, nose, beak, dark face marks.
Each texel joins the nearest of the character's own colours in KINDS. assets/materials/character_masks.json keeps the
mean brightness of both areas; the shader divides by it, so stripes, stitches and shading stay under a new colour.
patterns: assets/materials/patterns/<name>.png, tiling. Red: lighter or darker (128 = none), green and blue: the slope.
"""
import glob, json, math, os, sys
import bpy
import numpy as np
ROOT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
SIZE = 512
CRUMBS = ('teddy_bear', 'tabby_cat', 'chubby_penguin', 'googly_penguin')      # their pictures are cut into hundreds of small pieces: twice as fine
WHITE, BLACK = (.93, .93, .93), (.05, .05, .05)
YELLOW, PINK = (.90, .66, .18), (.88, .48, .54)
# character: main colours, second colours, colours that stay (sRGB, read off the textures)
KINDS = {
    'teddy_bear': ([(.60, .32, .16), (.40, .19, .08), (.66, .36, .19)], [(.90, .70, .48), (.95, .80, .62), (.84, .59, .39)], [(.90, .90, .95), BLACK]),
    'plush_cat': ([(.93, .87, .75)], [(.97, .82, .68), (.86, .49, .20)], [(.90, .89, .87), BLACK, (.85, .39, .45), (.95, .58, .62)]),
    'plush_cow': ([(.65, .40, .25), (.45, .26, .15)], [(.95, .78, .54), (.84, .60, .39)], [(.92, .91, .89), BLACK, (.36, .26, .24)]),
    'plush_dog': ([(.87, .57, .30), (.62, .42, .26)], [(.95, .86, .72), (.63, .10, .10)], [(.90, .89, .87), BLACK, (.34, .24, .20), (.78, .58, .22)]),
    'plush_penguin': ([(.34, .32, .35)], [(.93, .87, .77)], [(.95, .94, .93), BLACK, YELLOW, (.80, .55, .18)]),
    'plush_raccoon': ([(.61, .60, .58), (.42, .41, .40)], [(.98, .85, .71)], [(.91, .90, .87), BLACK, (.17, .16, .17)]),
    'tabby_cat': ([(.44, .41, .45), (.27, .26, .29), (.58, .55, .59), (.70, .67, .71)], [(.88, .80, .73), (.72, .63, .57), (.60, .52, .47)], [(.97, .97, .98), (.84, .84, .87), BLACK, PINK]),
    'chubby_penguin': ([(.42, .38, .36), (.28, .25, .24), (.55, .51, .48), (.68, .64, .61)], [(.90, .78, .65), (.74, .63, .52), (.61, .51, .42)], [(.95, .95, .95), (.80, .80, .81), BLACK, YELLOW, (.62, .47, .08), (.40, .30, .04)]),
    'googly_penguin': ([(.28, .22, .18), (.21, .17, .14), (.33, .26, .22), (.47, .40, .35)], [(.74, .61, .50), (.61, .48, .38), (.84, .72, .60)], [(.95, .95, .95), (.80, .80, .81), BLACK, (.98, .76, .32), (.75, .53, .15), (.11, .08, .04)])}


def linear(c): return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
def light(c): return linear(c) @ np.array((.2126, .7152, .0722))
def lab(c):
    xyz = linear(c) @ np.array(((.4124, .2126, .0193), (.3576, .7152, .1192), (.1805, .0722, .9505))) / np.array((.9505, 1, 1.089))
    f = np.cbrt(np.maximum(xyz, .0089)); return np.stack([(116 * f[..., 1] - 16) * .5, 500 * (f[..., 0] - f[..., 1]), 200 * (f[..., 1] - f[..., 2])], -1)

def blur(a, r):
    k = np.exp(-np.arange(-3 * r, 3 * r + 1) ** 2 / (2 * r * r)); k /= k.sum(); w = len(k) // 2
    for axis in (0, 1):
        pad = [(0, 0)] * a.ndim; pad[axis] = (w, w); b = np.pad(a, pad, 'edge')
        a = sum(k[i] * np.take(b, range(i, i + a.shape[axis]), axis) for i in range(len(k)))
    return a

def load(path):
    img = bpy.data.images.load(path); w, h = img.size; a = np.empty(w * h * 4, np.float32); img.pixels.foreach_get(a); bpy.data.images.remove(img)
    return a.reshape(h, w, 4)[..., :3].astype(float)

def save(path, rgb):
    h, w = rgb.shape[:2]; img = bpy.data.images.new('out', w, h); img.colorspace_settings.name = 'Non-Color'
    img.pixels.foreach_set(np.dstack([np.clip(rgb, 0, 1), np.ones((h, w))]).astype(np.float32).ravel())
    img.filepath_raw = path; img.file_format = 'PNG'; os.makedirs(os.path.dirname(path), exist_ok=True); img.save(); bpy.data.images.remove(img)

def places(path, size, parts=('Head',)):
    """Where on these parts each texel lies, in the part's own space, front +Y, up +Z (NaN elsewhere)."""
    bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=path)
    out = np.full((size, size, 3), np.nan)
    for me in [o.data for o in bpy.data.objects if o.type == 'MESH' and o.name.startswith(parts)]:
        me.calc_loop_triangles()
        for t in me.loop_triangles:
            uv = np.array([me.uv_layers[0].data[l].uv for l in t.loops]) * size - .5; at = np.array([me.vertices[v].co for v in t.vertices])
            lo, hi = np.maximum(np.floor(uv.min(0)) - 1, 0).astype(int), np.minimum(np.ceil(uv.max(0)) + 2, size).astype(int)
            if (hi <= lo).any(): continue
            x, y = np.meshgrid(np.arange(lo[0], hi[0]), np.arange(lo[1], hi[1])); a, b, c = uv; area = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1])
            if abs(area) < 1e-9: continue
            v = ((x - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (y - a[1])) / area; w = ((b[0] - a[0]) * (y - a[1]) - (x - a[0]) * (b[1] - a[1])) / area; u = 1 - v - w; e = 1.5 / max(math.sqrt(abs(area)), 1)
            inside = (u > -e) & (v > -e) & (w > -e); out[y[inside], x[inside]] = u[inside, None] * at[0] + v[inside, None] * at[1] + w[inside, None] * at[2]
    return out

def eyes(small, path):
    """The texels of both eyeballs: shaded white looks like fur or cream, so they are found by place, not by colour."""
    at = places(path, small.shape[0]); white = (small.min(-1) > .74) & (np.ptp(small, axis=-1) < .09) & np.isfinite(at[..., 0]); found = np.zeros(white.shape, bool)
    for side in (-1, 1):
        points = at[white & (at[..., 0] * side > 0)]
        if len(points) < 40: print('no eye', path, side); continue
        centre = np.median(points, 0)
        for _ in range(4): near = points[np.linalg.norm(points - centre, axis=1) < .09]; centre = (near.min(0) + near.max(0)) / 2 if len(near) else centre
        reach = np.percentile(np.linalg.norm(near - centre, axis=1), 97); print('eye', side, centre.round(3), round(float(reach), 3)); found |= np.linalg.norm(np.nan_to_num(at, nan=9) - centre, axis=-1) < reach
    return found

def mask(name, rgb, path):
    size = SIZE * (2 if name in CRUMBS else 1); n = rgb.shape[0] // size; small = rgb.reshape(size, n, size, n, 3).mean((1, 3)); at = lab(blur(small, 1))
    kinds = KINDS[name]; far = np.stack([np.min([np.linalg.norm(at - lab(np.array(c)), axis=-1) for c in kind], 0) for kind in kinds], -1)
    share = np.eye(3)[np.argmin(far, -1)]; empty = small.max(-1) < .045
    if name == 'teddy_bear':
        # Its lit fur is as light as its shaded belly: away from the muzzle and the belly only the pale claws count as second colour.
        head, trunk = places(path, size), places(path, size, ('Torso', 'Pelvis')); front = ((head[..., 1] > .13) & (head[..., 2] < .13) & (np.abs(head[..., 0]) < .13)) | (trunk[..., 1] > 0)
        fur = np.min([np.linalg.norm(at - lab(np.array(c)), axis=-1) for c in kinds[0] + [(.74, .45, .27), (.82, .54, .35)]], 0); pale = np.min([np.linalg.norm(at - lab(np.array(c)), axis=-1) for c in kinds[1][:2]], 0)
        share[~front] = np.eye(3)[np.argmin(np.stack([fur, pale, far[..., 2]], -1)[~front], -1)]
    if name in CRUMBS: ball = eyes(small, path); share[ball] = (0, 0, 1); empty &= ~ball
    # Black around the pieces of the picture takes over its neighbour's kind, so no old colour shows at the seams.
    share[empty] = 0; known = ~empty
    for _ in range(14):
        total = np.zeros_like(share); count = np.zeros(known.shape)
        for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)): k = np.roll(known, (dy, dx), (0, 1)); total += np.roll(share, (dy, dx), (0, 1)) * k[..., None]; count += k
        new = ~known & (count > 0); share[new] = np.eye(3)[np.argmax(total[new], -1)]; known |= new
    # Single stray texels follow their surroundings; the edge stays soft.
    share = np.eye(3)[np.argmax(blur(share, 2), -1)] * known[..., None]; soft = blur(share, 1)
    lum = light(small); mean = [float(lum[(share[..., i] > 0) & ~empty].mean()) if ((share[..., i] > 0) & ~empty).any() else .5 for i in (0, 1)]
    return soft * np.array((1, 1, 0)), mean

def masks():
    table = {}
    for path in sorted(glob.glob(os.path.join(ROOT, 'assets/models/characters/*/*.glb'))):
        base = path[:-4]; name = os.path.basename(os.path.dirname(path)); pictures = [p for p in glob.glob(base + '_*basecolor*.jpg') if not any(t in p[len(base):] for t in ('_medium', '_high'))]
        assert len(pictures) == 1, (base, pictures)
        out, mean = mask(name, load(pictures[0]), path); save(base + '_mask.png', out)
        table[os.path.basename(base)] = [round(m, 4) for m in mean]; print('MASK', os.path.basename(base), mean, 'main %.2f second %.2f' % (out[..., 0].mean(), out[..., 1].mean()))
    with open(os.path.join(ROOT, 'assets/materials/character_masks.json'), 'w') as f: json.dump(table, f, indent=1); f.write('\n')


# ---- patterns: height 0..1 and shade -1..1 on a tile of N texels ---------------------------------------
N = 256
def noise(beta, seed, lo=1, hi=1e9):
    f = np.fft.fftfreq(N) * N; f = np.hypot(*np.meshgrid(f, f)); f[0, 0] = 1e9; a = np.fft.ifft2(np.fft.fft2(np.random.default_rng(seed).normal(size=(N, N))) / f ** beta * ((f >= lo) & (f <= hi))).real
    return np.clip(a / (3 * a.std()), -1, 1)
def patterns():
    v, u = np.meshgrid(np.arange(N) / N, np.arange(N) / N, indexing='ij'); s = lambda x: .5 + .5 * np.cos(2 * math.pi * x); fine = noise(0, 1, 30, 90)
    out = {}
    twill = s(16 * u + 16 * v); thread = s(32 * v); out['denim'] = (twill * .7 + thread * .3, (twill - .5) * .9 + fine * .35 + noise(1.2, 2, 2) * .25)
    rib = np.sqrt(np.abs(np.sin(math.pi * 8 * u))); out['corduroy'] = (rib, (rib - .72) * 1.5 + fine * .22)
    k = (8 * u) % 1; side = np.where(k < .5, 1, -1); x = np.abs(k - .5) * 2; loop = s(8 * v + side * x * .0 + .55 * np.abs(k - .5)); wale = np.sin(math.pi * ((2 * k) % 1)) ** .6; out['knit'] = (wale * (.35 + .65 * loop), (wale * (.4 + .6 * loop) - .45) * 1.3 + fine * .15)
    rng = np.random.default_rng(4); p = rng.random((260, 2)); d = np.full((2, N, N), 9.)
    for px, py in p:
        r = np.hypot((u - px + .5) % 1 - .5, (v - py + .5) % 1 - .5); d[1] = np.minimum(d[1], np.maximum(r, d[0])); d[0] = np.minimum(d[0], r)
    grain = np.clip((d[1] - d[0]) * 45, 0, 1) ** .5; out['leather'] = (grain, (grain - .85) * .9 + noise(1.5, 5, 1) * .22)
    col = np.floor(8 * u); up = np.where(col % 2 == 0, 1, -1); bone = s(16 * v + up * ((8 * u) % 1) * 1.0); out['tweed'] = (bone * .8 + fine * .1, np.where(bone > .5, .55, -.5) + fine * .35)
    pile = noise(.4, 6, 8, 100); out['velvet'] = (.5 + pile * .2, noise(1.3, 7, 2) * .30 + pile * .12)
    for name, (h, shade) in out.items():
        dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 1.6; dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 1.6
        save(os.path.join(ROOT, 'assets/materials/patterns', name + '.png'), np.dstack([.5 + .5 * np.clip(shade, -1, 1), .5 - .5 * np.clip(dx, -1, 1), .5 - .5 * np.clip(dy, -1, 1)])); print('PATTERN', name)

if __name__ == '__main__':
    what = sys.argv[sys.argv.index('--') + 1]
    if what in ('masks', 'all'): masks()
    if what in ('patterns', 'all'): patterns()
