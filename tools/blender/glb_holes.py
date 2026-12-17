"""List open edges (holes) per mesh in a GLB: vertices are welded by position first, then an edge
used by only one triangle is a boundary edge. Reports boundary edge count, loop count and the
height range of the open rim (glTF / Godot axes, y up)."""
import json, struct, sys
from collections import defaultdict

data = open(sys.argv[1], 'rb').read()
off, doc, binc = 12, None, b''
while off < len(data):
    clen, ctype = struct.unpack_from('<I4s', data, off)
    chunk = data[off + 8: off + 8 + clen]
    if ctype == b'JSON': doc = json.loads(chunk)
    elif ctype == b'BIN\x00': binc = chunk
    off += 8 + clen

def read(acc_i):
    a = doc['accessors'][acc_i]; bv = doc['bufferViews'][a['bufferView']]
    base = bv.get('byteOffset', 0) + a.get('byteOffset', 0)
    n = {'SCALAR': 1, 'VEC3': 3}[a['type']]
    fmt = {5126: 'f', 5125: 'I', 5123: 'H', 5121: 'B'}[a['componentType']]
    size = struct.calcsize(fmt) * n
    stride = bv.get('byteStride', size)
    return [struct.unpack_from('<' + fmt * n, binc, base + i * stride) for i in range(a['count'])]

name_of = {n['mesh']: n.get('name') for n in doc.get('nodes', []) if 'mesh' in n}
for mi, m in enumerate(doc['meshes']):
    edges = defaultdict(int); pos_all = {}
    for p in m['primitives']:
        pos = read(p['attributes']['POSITION'])
        idx = [i[0] for i in read(p['indices'])] if 'indices' in p else list(range(len(pos)))
        key = [tuple(round(c, 5) for c in v) for v in pos]
        for k in key: pos_all[k] = k
        for t in range(0, len(idx), 3):
            a, b, c = key[idx[t]], key[idx[t + 1]], key[idx[t + 2]]
            for e in ((a, b), (b, c), (c, a)):
                edges[tuple(sorted(e))] += 1
    open_e = [e for e, n in edges.items() if n == 1]
    # count loops by connectivity of boundary edges
    adj = defaultdict(set)
    for a, b in open_e: adj[a].add(b); adj[b].add(a)
    seen, loops = set(), []
    for v in adj:
        if v in seen: continue
        stack, comp = [v], []
        while stack:
            x = stack.pop()
            if x in seen: continue
            seen.add(x); comp.append(x); stack.extend(adj[x])
        loops.append(comp)
    loops.sort(key=len, reverse=True)
    desc = ', '.join(f'{len(l)} verts y {min(v[1] for v in l):.2f}-{max(v[1] for v in l):.2f}' for l in loops[:4])
    print(f'{name_of.get(mi, m.get("name"))}: open edges {len(open_e)}, holes {len(loops)}' + (f'  [{desc}]' if loops else ''))
