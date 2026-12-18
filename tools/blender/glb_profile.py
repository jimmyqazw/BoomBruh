"""Print a height profile of a GLB's mesh: per height slice, the x and z extents
(glTF / Godot axes: y up, front -Z) and the x gap structure, to choose part cut lines."""
import json, struct, sys

path = sys.argv[1]
slices = int(sys.argv[2]) if len(sys.argv) > 2 else 24
data = open(path, 'rb').read()
off, doc, binc = 12, None, b''
while off < len(data):
    clen, ctype = struct.unpack_from('<I4s', data, off)
    chunk = data[off + 8: off + 8 + clen]
    if ctype == b'JSON': doc = json.loads(chunk)
    elif ctype == b'BIN\x00': binc = chunk
    off += 8 + clen
pts = []
for m in doc['meshes']:
    for p in m['primitives']:
        a = doc['accessors'][p['attributes']['POSITION']]
        bv = doc['bufferViews'][a['bufferView']]
        base = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
        stride = bv.get('byteStride', 12)
        for i in range(a['count']):
            pts.append(struct.unpack_from('<3f', binc, base + i * stride))
ys = [p[1] for p in pts]
lo, hi = min(ys), max(ys)
step = (hi - lo) / slices
print(f'height {lo:.3f}..{hi:.3f}  verts {len(pts)}')
print('   y range      |x|max  z min  z max   x occupancy (-0.45..0.45, 5 cm bins)')
for s in range(slices - 1, -1, -1):
    y0, y1 = lo + s * step, lo + (s + 1) * step
    sl = [p for p in pts if y0 <= p[1] < y1 or (s == slices - 1 and p[1] == hi)]
    if not sl:
        print(f'{y0:.3f}-{y1:.3f}  (empty)'); continue
    occ = ['.'] * 18
    for x, _, _ in sl:
        b = int((x + 0.45) / 0.05)
        if 0 <= b < 18: occ[b] = '#'
    print(f'{y0:.3f}-{y1:.3f}  {max(abs(p[0]) for p in sl):6.3f} {min(p[2] for p in sl):6.3f} {max(p[2] for p in sl):6.3f}   {"".join(occ)}')
