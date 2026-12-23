"""Writes scenes/arenas/arena_rail.tscn from the same numbers as arena_build.rail(). Plain python3, run from the project root."""
import math
PORTAL, Z, TRACKS = 10.6, 6.4, (-4.8, -1.6, 1.6, 4.8)
DECK, NORTH, SOUTH, END, HILL = 1.2, -12.0, 9.4, 34.0, 3.6
POSTS = (-8.0, -4.0, 0.0, 4.0, 8.0); CANOPY = (-11.4, -7.0, 4.7)
BENCHES = ((-6.0, -8.3), (6.0, -8.3), (-4.5, 8.3), (4.5, 8.3))
LUGGAGE = ((-9.3, -10.9), (2.2, -11.0))
LAMPS = ((-9.6, -7.0), (9.6, -7.0), (-9.6, 7.0), (9.6, 7.0))
f = lambda x: ('%.4f' % (x + 0)).rstrip('0').rstrip('.') if abs(x) > 5e-5 else '0'
v3 = lambda a, b, c: f'Vector3({f(a)}, {f(b)}, {f(c)})'
o = ['[gd_scene format=3]\n', '[ext_resource type="Script" path="res://scripts/arenas/hazard_zone.gd" id="hazard"]',
     '[ext_resource type="Script" path="res://scripts/components/model_skin.gd" id="skin"]',
     '[ext_resource type="Script" path="res://scripts/arenas/rail_line.gd" id="rail"]\n']
box = lambda i, a, b, c: o.append(f'[sub_resource type="BoxShape3D" id="{i}"]\nsize = {v3(a, b, c)}\n')
box('pit', 2 * PORTAL, 1.0, 2 * Z); box('track', 2 * PORTAL, .1, 2.3)
box('north', 2 * PORTAL, DECK + 1.0, -Z - NORTH); box('south', 2 * PORTAL, DECK + 1.0, SOUTH - Z)
box('hill', END - PORTAL, HILL + 1.0, SOUTH - NORTH + .6); box('wall', 2 * END, 8.0, 1.0); box('hedge', 2 * END, 1.0, .9)
box('canopy', 21.0, .18, CANOPY[1] - CANOPY[0]); box('bench', 1.8, .55, .55); box('luggage', 1.3, 1.28, .8)
o.append('[sub_resource type="CylinderShape3D" id="post"]\nheight = 3.5\nradius = 0.12\n')
o.append('[sub_resource type="CylinderShape3D" id="lamp"]\nheight = 2.9\nradius = 0.1\n')
box('fall', 128, 16, 128)
o.append('[node name="Rail" type="Node3D"]\nmetadata/focus_size = Vector2(23, 13.6)\nmetadata/bounds_size = Vector2(30, 21)\n')
o.append('[node name="Ground" type="StaticBody3D" parent="."]\ncollision_mask = 0\n')
def shape(name, shp, x, y, z): o.append(f'[node name="{name}" type="CollisionShape3D" parent="Ground"]\nposition = {v3(x, y, z)}\nshape = SubResource("{shp}")\n')
shape('Pit', 'pit', 0, -.5, 0)
for i, z in enumerate(TRACKS): shape(f'Track{i + 1}', 'track', 0, .05, z)
shape('North', 'north', 0, DECK / 2 - .5, (-Z + NORTH) / 2); shape('South', 'south', 0, DECK / 2 - .5, (Z + SOUTH) / 2)
for i, s in enumerate((-1, 1)): shape(f'Hill{i + 1}', 'hill', s * (PORTAL + END) / 2, (HILL - 1.0) / 2 - .05 + .0, (NORTH + SOUTH) / 2)
shape('Station', 'wall', 0, DECK + 3.6, NORTH - .5); shape('Hedge', 'hedge', 0, DECK + .5, SOUTH + .45)
shape('Canopy', 'canopy', 0, CANOPY[2] - .09, (CANOPY[0] + CANOPY[1]) / 2)
for i, x in enumerate(POSTS): shape(f'Post{i + 1}', 'post', x, DECK + 1.75, -9.6)
for i, (x, z) in enumerate(BENCHES): shape(f'Bench{i + 1}', 'bench', x, DECK + .275, z)
for i, (x, z) in enumerate(LUGGAGE): shape(f'Luggage{i + 1}', 'luggage', x + .08, DECK + .64, z)
for i, (x, z) in enumerate(LAMPS): shape(f'Lamp{i + 1}', 'lamp', x, DECK + 1.45, z)
o.append('[node name="Railway" type="Node3D" parent="."]\nscript = ExtResource("rail")\n')
def folder(n, ms):
    o.append(f'[node name="{n}" type="Node3D" parent="."]\n')
    for name, x, y, z, t in ms: o.append(f'[node name="{name}" type="Marker3D" parent="{n}"]\nposition = {v3(x, y, z)}\n' + (f'metadata/team = {t}\n' if t else ''))
sp = [(8.4, 0), (8.0, -3.2), (8.0, 3.2), (5.6, 0)]
folder('SpawnPoints', [(f'Player{2 * i + k + 1}', (-1, 1)[k] * x, .64, z, k + 1) for i, (x, z) in enumerate(sp) for k in (0, 1)])
folder('ItemPoints', [(f'Drop{i + 1}', x, .64, z, 0) for i, (x, z) in enumerate([(-3.0, -3.2), (3.0, 3.2), (3.0, -3.2), (-3.0, 3.2)])])
folder('WavePoints', [(f'Wave{i + 1}', x, .64, z, 0) for i, (x, z) in enumerate([(-7.5, -3.2), (7.5, -3.2), (-7.5, 3.2), (7.5, 3.2)])])
folder('FlagPoints', [('Middle', 0, .1, 0, 0), ('West', -8.6, .1, 0, 1), ('East', 8.6, .1, 0, 2)])
o.append('[node name="FallZone" type="Area3D" parent="."]\nposition = Vector3(0, -10.5, 0)\ncollision_layer = 2\ncollision_mask = 4\nmonitorable = false\nscript = ExtResource("hazard")\n\n[node name="Collision" type="CollisionShape3D" parent="FallZone"]\nshape = SubResource("fall")\n')
o.append('[node name="Model" type="Node3D" parent="."]\nscript = ExtResource("skin")\npath = "res://assets/models/arenas/arena_rail.glb"\nkeep_loaded = false\n')
open('scenes/arenas/arena_rail.tscn', 'w').write('\n'.join(o))
