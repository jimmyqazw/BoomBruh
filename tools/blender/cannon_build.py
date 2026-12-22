"""Blender (background) script: the plush cannon in the middle of the race track, fired by the snowman's remote control.

blender -b --factory-startup --python tools/blender/cannon_build.py -- [--quality low|medium|high] [--out FILE]

Base stands still, Carriage turns (origin on the base), Barrel tips (origin at the axle) and points straight up in the
file. scripts/components/race_cannon.gd holds AXLE and LENGTH as well. Godot coordinates, y up.
"""
import math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import snowman_build as sb
from snowman_build import ab, Group, Matrix, Vector, lathe, ball, bar, slab, RUST, OCHRE, SLATE, BONE, COAL
AXLE, LENGTH, DECK = .95, 1.35, .26
TIMBER, DARK = (.50, .33, .20), (.35, .22, .14)

def base():
    g = Group('Base')
    lathe(g, (0, 0, 0), [(.92, 0), (.95, .06), (.95, .17), (.90, .22), (1e-4, .225)], DARK, 14, 'knit')
    lathe(g, (0, 0, 0), [(.955, .075), (.985, .09), (.985, .135), (.955, .15)], BONE, 14, 'knit')
    return g, Vector((0, 0, 0))

def carriage():
    g = Group('Carriage')
    slab(g, (0, DECK - .01, 0), (1.10, .09, 1.10), TIMBER, 'knit', .03, 1, var=0)
    for x in (-1, 1):                                                # stepped cheeks, a wheel-like pad and the axle's end on each side
        slab(g, (x * .49, .50, 0), (.13, .46, .92), TIMBER, 'knit', .04, 1, var=0); slab(g, (x * .49, .86, 0), (.13, .40, .50), TIMBER, 'knit', .05, 1, var=0)
        m = Matrix.Rotation(math.pi / 2, 3, 'Z'); ball(g, (x * .555, AXLE, 0), (.06, .15, .15), OCHRE, 'knit', 8, 4)
        ball(g, (x * .56, .46, .26), (.05, .10, .10), RUST, 'knit', 7, 4); ball(g, (x * .56, .46, -.26), (.05, .10, .10), RUST, 'knit', 7, 4)
    return g, Vector((0, DECK, 0))

def barrel():
    g = Group('Barrel'); c = (0, AXLE, 0); body = (.25, .33, .42)
    lathe(g, c, [(1e-4, -.52), (.09, -.50), (.10, -.42), (.30, -.36), (.38, -.20), (.375, .10), (.34, .80), (.335, 1.12)], body, 12, 'knit')
    for y, r, k in ((-.10, .385, .12), (.42, .365, .09)): lathe(g, c, [(r, y), (r + .035, y + .02), (r + .033, y + k - .02), (r - .005, y + k)], RUST if y < 0 else BONE, 12, 'knit')
    lathe(g, c, [(.335, 1.10), (.41, 1.14), (.42, 1.28), (.39, LENGTH), (.31, LENGTH), (.295, 1.22), (.29, .75), (1e-4, .74)], lambda p, n: COAL if math.hypot(p.x, p.z) < .312 and p.y - AXLE < 1.30 else OCHRE, 12, 'knit')
    return g, Vector(c)

if __name__ == '__main__':
    sb.export('race_cannon', lambda: [base(), carriage(), barrel()], 1.0, ab.opt('--out'))
