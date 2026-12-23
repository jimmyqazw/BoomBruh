"""Blender (background) script: the woven cloth of the menus (T-714), a tile in the format of the toys' patterns.

blender -b --factory-startup --python tools/blender/linen_build.py -- [--out assets/materials/patterns/linen.png]

512 x 512, seamless, 64 x 64 threads in plain weave. Red: lighter or darker, green and blue: slope (right, down), all
around 0.5. Threads differ a little in thickness and shade and waver, as in washed cotton and linen.
"""
import os, sys
import bpy
import numpy as np

N, THREADS = 512, 64
if '--' not in sys.argv: sys.argv.append('--')
ARGS = sys.argv[sys.argv.index('--') + 1:]
OUT = ARGS[ARGS.index('--out') + 1] if '--out' in ARGS else 'assets/materials/patterns/linen.png'
rng = np.random.default_rng(715)
Y, X = np.meshgrid(np.arange(N) + .5, np.arange(N) + .5, indexing='ij')


def soft(sy, sx):
    """Seamless noise with lumps of about sy x sx pixels, mean 0, spread 1."""
    f = (np.fft.fftfreq(N)[:, None] * sy) ** 2 + (np.fft.fftfreq(N)[None] * sx) ** 2
    n = np.fft.ifft2(np.fft.fft2(rng.normal(size=(N, N))) * np.exp(-f * 6)).real
    return (n - n.mean()) / n.std()


step = N / THREADS
x, y = X / step + .10 * soft(60, 12), Y / step + .10 * soft(12, 60)          # the threads waver
ix, iy = np.floor(x).astype(int), np.floor(y).astype(int)
fx, fy = x - ix - .5, y - iy - .5
over = (ix + iy) % 2 == 0                                                        # which thread lies on top here
thick = 1 + .16 * rng.normal(size=(2, THREADS))
shade = .5 * rng.normal(size=(2, THREADS))
across, along = np.where(over, fx, fy), np.where(over, fy, fx)
wide = np.where(over, thick[0][ix % THREADS], thick[1][iy % THREADS])
h = np.sqrt(np.clip(1 - (across / (.56 * wide)) ** 2, 0, 1)) * (.55 + .45 * np.cos(along * np.pi))   # round, diving under
twist = np.sin((along * 2.2 + across * 1.6) * 2 * np.pi)
tone = 1.5 * (h - h.mean()) / h.std() * .5 + .45 * np.where(over, shade[0][ix % THREADS], shade[1][iy % THREADS]) + .10 * twist \
    + .28 * soft(40, 5) + .28 * soft(5, 40) + .25 * soft(70, 70)
gy, gx = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * .5, (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * .5
pack = lambda c, k: np.clip(.5 + (c - c.mean()) / c.std() * k, 0, 1)
picture = np.dstack([pack(tone, .15), pack(gx, .13), pack(gy, .13), np.ones((N, N))])
im = bpy.data.images.new('linen', N, N, alpha=False); im.pixels.foreach_set(picture[::-1].astype(np.float32).ravel())
im.filepath_raw = os.path.abspath(OUT); im.file_format = 'PNG'; im.save(); print('[linen]', OUT)
