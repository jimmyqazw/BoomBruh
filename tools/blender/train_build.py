"""Blender (background) script: the plush toy train that runs through the railway arena (scenes/arenas/arena_rail.tscn).

blender -b --factory-startup --python tools/blender/train_build.py -- [--quality low|medium|high] [--out FILE]

Three models, each facing -z (Godot), its middle at the origin, wheels on y 0: rail_engine and two wagons
(rail_wagon_ochre, rail_wagon_moss). scenes/items/rail_train.tscn strings an engine and six wagons together; it holds
their lengths (printed here, times SIZE) as well. Godot coordinates, y up.
"""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import snowman_build as sb
from snowman_build import ab, Group, Matrix, Vector, lathe, ball, bar, slab, RUST, OCHRE, SLATE, BONE, MOSS, COAL
SIZE = 1.4                                                           # everything below times this: 1.6 m wide, 2.3 m tall
TIMBER, DARK, SOOT = (.50, .33, .20), (.30, .20, .14), (.24, .19, .17)

def wheels(g, z0, z1, n=8):
    for z in (z0, z1):
        for x in (-.47, .47):
            bar(g, (x - .05, .24, z), (x + .05, .24, z), .24, SOOT, n, 'knit')

def centred(name, build):
    """Builds one car and moves it so that its box is centred on the origin (its lowest point on y 0)."""
    g = Group(name); build(g)
    xs = [v.co.x for v in g.bm.verts]; zs = [v.co.z for v in g.bm.verts]; c = Vector(((min(xs) + max(xs)) / 2, min(v.co.y for v in g.bm.verts), (min(zs) + max(zs)) / 2))
    for v in g.bm.verts: v.co -= c
    print(f'[{name}] length {max(zs) - min(zs):.3f}, shifted {c.z:+.3f}')
    return g, Vector((0, 0, 0))

def engine(g):
    """Faces -z: smokebox and lamp in front, cab behind."""
    f = -1.5
    slab(g, (0, .36, f + 1.3), (.96, .2, 2.6), DARK, 'knit', .05, 1, var=0); wheels(g, f + .55, f + 1.45); wheels(g, f + 2.15, f + 2.15)
    bar(g, (0, .8, f + .2), (0, .8, f + 1.75), .38, RUST, 12, 'knit')
    for z in (f + .55, f + 1.2): bar(g, (0, .8, z - .05), (0, .8, z + .05), .4, OCHRE, 12, 'knit')
    ball(g, (0, .8, f + .2), (.36, .36, .09), SOOT, 'knit', 12, 4)
    lathe(g, (0, 1.1, f + .5), [(.12, 0), (.12, .28), (.2, .42), (.21, .5), (1e-4, .5)], SOOT, 10, 'knit')
    ball(g, (0, 1.16, f + 1.2), (.17, .14, .17), OCHRE, 'knit', 8, 4)
    slab(g, (0, 1.0, f + 2.15), (.98, 1.12, .9), SLATE, 'knit', .07, 1, var=0); slab(g, (0, 1.6, f + 2.15), (1.14, .1, 1.06), SOOT, 'knit', .04, 1, var=0)
    for x in (-.495, .495): slab(g, (x, 1.18, f + 2.15), (.02, .38, .5), (.16, .14, .14), 'knit', .02, 1, var=0)
    slab(g, (0, .26, f - .05), (.9, .3, .24), SOOT, 'knit', .05, 1, rot=Matrix.Rotation(-.5, 3, 'X'), var=0)
    ball(g, Vector((0, .8, f - .02)), (.16, .16, .1), BONE, 'knit', 10, 4)
    bar(g, (0, .36, f + 2.6), (0, .36, f + 2.75), .05, SOOT, 5, 'knit')             # coupling

def wagon(body, trim, roof):
    def build(g):
        slab(g, (0, .36, 0), (.96, .2, 2.0), DARK, 'knit', .05, 1, var=0); wheels(g, -.6, .6, 6)
        slab(g, (0, .82, 0), (1.02, .74, 1.9), body, 'knit', .08, 1, var=0); slab(g, (0, 1.21, 0), (1.06, .08, 1.94), trim, 'knit', .03, 1, var=0)
        for e in (-1, 1): ball(g, (0, 1.35, e * .45), (.3, .16, .3), roof[(e + 1) // 2], 'knit', 7, 3)
        bar(g, (0, .36, 1.0), (0, .36, 1.15), .05, SOOT, 5, 'knit')                    # coupling to the car behind
    return build

if __name__ == '__main__':
    sb.export('rail_engine', lambda: [centred('Engine', engine)], SIZE, ab.opt('--out'))
    sb.export('rail_wagon_ochre', lambda: [centred('Wagon', wagon(OCHRE, RUST, (BONE, RUST)))], SIZE, None)
    sb.export('rail_wagon_moss', lambda: [centred('Wagon', wagon(MOSS, BONE, (BONE, SLATE)))], SIZE, None)
