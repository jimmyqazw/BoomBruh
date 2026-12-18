"""Summarise a GLB: size by buffer view use, meshes, triangle counts, textures."""
import json, struct, sys
from collections import defaultdict

path = sys.argv[1]
with open(path, 'rb') as f:
    data = f.read()
magic, ver, length = struct.unpack_from('<4sII', data, 0)
assert magic == b'glTF', magic
off = 12
doc, binchunk = None, b''
while off < len(data):
    clen, ctype = struct.unpack_from('<I4s', data, off)
    chunk = data[off + 8: off + 8 + clen]
    if ctype == b'JSON':
        doc = json.loads(chunk)
    elif ctype == b'BIN\x00':
        binchunk = chunk
    off += 8 + clen

MB = 1024 * 1024
print(f"file {len(data)/MB:.1f} MB, gltf v{ver}, JSON {len(json.dumps(doc))/1024:.0f} KB, BIN {len(binchunk)/MB:.1f} MB")
print("generator:", doc.get('asset', {}).get('generator'))
print("extensionsUsed:", doc.get('extensionsUsed'))
print("counts:", {k: len(doc.get(k, [])) for k in ('nodes', 'meshes', 'materials', 'textures', 'images', 'skins', 'animations', 'accessors', 'bufferViews')})

bv = doc.get('bufferViews', [])
acc = doc.get('accessors', [])
use = defaultdict(int)
seen = set()
img_bytes = 0
for i, im in enumerate(doc.get('images', [])):
    if 'bufferView' in im:
        n = bv[im['bufferView']]['byteLength']
        seen.add(im['bufferView'])
        img_bytes += n
        w = h = None
        b = binchunk[bv[im['bufferView']].get('byteOffset', 0):][:32]
        if b[:8] == b'\x89PNG\r\n\x1a\n':
            w, h = struct.unpack('>II', b[16:24])
        print(f"  image {i}: {im.get('name','')!r} {im.get('mimeType')} {n/MB:.2f} MB {w}x{h if h else ''}")
    else:
        print(f"  image {i}: uri {im.get('uri','')[:60]}")
use['images'] = img_bytes

tris_total = 0
for mi, m in enumerate(doc.get('meshes', [])):
    mt = 0
    for p in m['primitives']:
        mode = p.get('mode', 4)
        if 'indices' in p:
            n = acc[p['indices']]['count']
        else:
            n = acc[p['attributes']['POSITION']]['count']
        if mode == 4:
            mt += n // 3
        for name, a in list(p['attributes'].items()) + ([('indices', p['indices'])] if 'indices' in p else []):
            v = acc[a].get('bufferView')
            if v is not None and v not in seen:
                seen.add(v)
                use['geometry:' + name.split('_')[0]] += bv[v]['byteLength']
    verts = sum(acc[p['attributes']['POSITION']]['count'] for p in m['primitives'])
    print(f"  mesh {mi}: {m.get('name','')!r} prims {len(m['primitives'])} verts {verts} tris {mt}")
    tris_total += mt
for a in acc:
    v = a.get('bufferView')
    if v is not None and v not in seen:
        seen.add(v)
        use['other (anim/skin)'] += bv[v]['byteLength']
print("triangles total:", tris_total)
for k, v in sorted(use.items(), key=lambda x: -x[1]):
    print(f"  {k}: {v/MB:.1f} MB")
for mi, m in enumerate(doc.get('materials', [])):
    print("  material", mi, m.get('name'), [k for k in m if k.endswith('Texture')] + [k for k in m.get('pbrMetallicRoughness', {}) if k.endswith('Texture')])
pos = [acc[p['attributes']['POSITION']] for m in doc.get('meshes', []) for p in m['primitives']]
if pos:
    mn = [min(a['min'][i] for a in pos) for i in range(3)]
    mx = [max(a['max'][i] for a in pos) for i in range(3)]
    print("mesh-space bounds min", [round(x, 3) for x in mn], "max", [round(x, 3) for x in mx])
