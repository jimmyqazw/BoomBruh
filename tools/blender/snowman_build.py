"""Blender (background) script: the plush snowman of the race: he holds up 3, 2 and 1 and presses a remote control that
fires the cannon (cannon_build.py).

blender -b --factory-startup --python tools/blender/snowman_build.py -- [--quality low|medium|high] [--out FILE]

Same cloths as the arenas (arena_build.py). Godot coordinates, y up, the feet at the origin, facing +z.
One mesh per moving part: Body, ArmSign and ArmRemote (origin at the shoulder; the first is up, the second holds the
remote in front of the chest), Paddle with Digit1..3 on it (origin at the hand), Remote (origin at the hand) and Button.
One cloth per moving part: each material is a draw call. scripts/components/race_snowman.gd puts them together.
"""
import math, os, sys
sys.argv.insert(sys.argv.index('--') + 1, 'snowman') if '--' in sys.argv else sys.argv.extend(['--', 'snowman'])
import bpy
from mathutils import Matrix, Vector
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import arena_build as ab
import kit_utils as kit
from arena_build import Group, lathe, ball, bar, slab, more, QUALITY, RUST, OCHRE, MOSS, SLATE, BONE, CLAY

ab.FINE['round'] = {'low': 1, 'medium': 1.15, 'high': 1.7}[QUALITY]                # one figure: the items limits, not an arena's

SIZE = .88                                                           # the finished figure, times the numbers below
SNOW, COAL, IRON, GRIP = (.86, .85, .82), (.12, .11, .12), (.20, .20, .22), (.42, .25, .15)
SHOULDER_S, SHOULDER_G = Vector((-.36, 1.30, .10)), Vector((.36, 1.30, .10))
HAND_S, HAND_G = Vector((-.86, 1.58, .34)), Vector((.20, 1.20, .66))
TILT = Matrix.Rotation(-.40, 3, 'X')                                 # the board leans back toward the high camera
BOARD = HAND_S + TILT @ Vector((-.06, .78, 0)); BOARD_SIZE = (1.04, 1.04, .13)
REMOTE = HAND_G + Vector((-.10, .13, .04)); RTILT = Matrix.Rotation(.45, 3, 'X')      # its face up and a little forward
BUTTON = REMOTE + RTILT @ Vector((0, .07, 0))

def body():
    g = Group('Body')
    lathe(g, (0, 0, 0), [(1e-4, 0), (.42, .02), (.60, .24), (.61, .56), (.40, .90), (.47, 1.10), (.45, 1.30), (.27, 1.50), (.35, 1.66), (.38, 1.84), (.30, 2.04), (1e-4, 2.14)], SNOW, 11)
    for y, z in ((.98, .425), (1.17, .475), (1.35, .43)): ball(g, (0, y, z), (.05, .05, .035), COAL, 'plastic', 6, 3)
    for x in (-1, 1): ball(g, (x * .135, 1.90, .335), (.045, .055, .03), COAL, 'plastic', 6, 3)
    for i in range(5): a = (i - 2) * .30; ball(g, (.20 * math.sin(a) * 1.15, 1.72 - .075 * math.cos(a * 1.35), .368 - .055 * abs(i - 2) * .6), (.024, .024, .02), COAL, 'plastic', 4, 3)
    bar(g, (0, 1.81, .34), (.02, 1.79, .68), .068, CLAY, 7, 'knit', .012)
    # scarf: a thick roll and one tail over the chest
    lathe(g, (0, 1.42, .01), [(.30, .0), (.42, .02), (.455, .10), (.40, .18), (.29, .19)], RUST, 9, 'knit')
    slab(g, (.20, 1.20, .485), (.19, .50, .07), RUST, 'knit', .03, 1, Matrix.Rotation(.10, 3, 'Z') @ Matrix.Rotation(-.05, 3, 'X'), var=0)
    slab(g, (.225, .975, .505), (.20, .06, .075), BONE, 'knit', .02, 1, Matrix.Rotation(.10, 3, 'Z'), var=0)
    # woolly hat with a turned-up brim
    lathe(g, (0, 1.98, -.02), [(.345, .10), (.33, .24), (.24, .40), (.09, .48), (1e-4, .49)], SLATE, 9, 'knit')
    lathe(g, (0, 1.96, -.01), [(.33, .0), (.392, .02), (.40, .13), (.34, .16)], BONE, 9, 'knit')
    ball(g, (0, 2.50, -.02), (.115, .11, .115), BONE, 'terry', 6, 4)
    return g, Vector((0, 0, 0))

def arm(name, shoulder, hand):
    g = Group(name); d = (hand - shoulder).normalized()
    ball(g, shoulder, (.13, .13, .13), SNOW, 'knit', 7, 4); bar(g, shoulder, hand - d * .06, .125, SNOW, 7, 'knit', .095)
    bar(g, hand - d * .17, hand - d * .07, .125, BONE, 7, 'knit', .125)      # cuff
    ball(g, hand, (.145, .15, .135), RUST, 'knit', 7, 4); ball(g, hand + Vector((0, .08, .10)), (.055, .075, .055), RUST, 'knit', 5, 3)
    for f in g.bm.faces:                                             # the sleeve's ends sit inside the balls: keep that shade off its sides
        for l in f.loops: c = l[g.col]; l[g.col] = (c[0], c[1], c[2], .82)
    return g, shoulder

def paddle():
    g = Group('Paddle'); up = TILT @ Vector((0, 1, 0))
    bar(g, HAND_S - up * .22, HAND_S + up * .34, .038, GRIP, 6, 'knit')
    slab(g, BOARD, BOARD_SIZE, SLATE, 'knit', .055, 1, TILT, var=0)
    slab(g, BOARD + TILT @ Vector((0, 0, .025)), (.88, .88, .12), BONE, 'knit', .04, 1, TILT, var=0)
    return g, HAND_S

def stroke(g, pts, col, w=.088, h=.045):
    """A thick felt line through points on the board."""
    pts = [Vector((x, y)) for x, y in pts]; prof = [(-w, 0), (-w, h * .6), (-w * .82, h), (w * .82, h), (w, h * .6), (w, 0)]; m = len(prof); verts = []
    for i, p in enumerate(pts):
        a = (p - pts[i - 1]).normalized() if i else (pts[1] - p).normalized(); b = (pts[i + 1] - p).normalized() if i + 1 < len(pts) else a
        t = (a + b).normalized(); k = 1 / max(.5, t.dot(a)); n = Vector((t.y, -t.x)) * k
        verts += [BOARD + TILT @ Vector((p.x + n.x * o, p.y + n.y * o, .083 + e)) for o, e in prof]
    faces = [[i * m + j + 1, (i + 1) * m + j + 1, (i + 1) * m + j, i * m + j] for i in range(len(pts) - 1) for j in range(m - 1)]
    faces += [list(range(m)), [(len(pts) - 1) * m + j for j in reversed(range(m))]]
    g.add(verts, faces, 'knit', col, ab.UV['knit'], False)

def arc(cx, cy, r, a, b, n): return [(cx + r * math.cos(math.radians(a + (b - a) * i / n)), cy + r * math.sin(math.radians(a + (b - a) * i / n))) for i in range(n + 1)]
def digit(k):
    g = Group(f'Digit{k}'); n = more(5)
    if k == 3: stroke(g, arc(-.01, .155, .165, 150, -75, n) , RUST); stroke(g, arc(-.01, -.155, .185, 75, -150, n), RUST)
    if k == 2: stroke(g, arc(0, .13, .185, 165, -35, n) + [(-.17, -.285), (.21, -.285)], OCHRE)
    if k == 1: stroke(g, [(-.17, .17), (.02, .31), (.02, -.285)], MOSS); stroke(g, [(-.17, -.285), (.21, -.285)], MOSS)
    return g, HAND_S

def remote():
    g = Group('Remote'); at = lambda x, y, z: REMOTE + RTILT @ Vector((x, y, z))
    slab(g, REMOTE, (.34, .13, .30), IRON, 'plastic', .035, 1, RTILT, var=0); slab(g, at(0, .062, 0), (.25, .03, .21), OCHRE, 'plastic', .01, 1, RTILT, var=0)
    bar(g, at(.12, .05, -.10), at(.17, .42, -.14), .014, IRON, 4); ball(g, at(.17, .43, -.14), (.032, .032, .032), RUST, 'plastic', 4, 3)
    return g, HAND_G

def button():
    g = Group('Button'); n = more(6); at = lambda x, y, z: BUTTON + RTILT @ Vector((x, y, z)); prof = [(.080, 0), (.080, .035), (.055, .055)]
    vs = [at(q * math.cos(2 * math.pi * i / n), y, q * math.sin(2 * math.pi * i / n)) for q, y in prof for i in range(n)]
    g.add(vs, [[j * n + (i + 1) % n, j * n + i, (j + 1) * n + i, (j + 1) * n + (i + 1) % n] for j in range(2) for i in range(n)] + [[2 * n + i for i in reversed(range(n))]], 'plastic', (.72, .12, .09), None, False)
    return g, BUTTON

def export(name, parts, size, out):
    """Every part with its joint as its origin, shaded on its own because they move."""
    bpy.ops.wm.read_factory_settings(use_empty=True); objs = []
    for g, at in parts():
        o = ab.make(g, 0); at = Vector((at.x, -at.z, at.y)); o.data.transform(Matrix.Scale(size, 4) @ Matrix.Translation(-at)); o.location = at * size; objs.append(o)
    bpy.context.view_layer.update()
    for o in objs:
        for x in objs: x.hide_render = x is not o; x.select_set(False)
        bpy.context.view_layer.update()
        ab.bake_ao([o])
    for x in objs: x.hide_render = False
    print(f'[{name}] {QUALITY}: {sum(len(o.data.polygons) for o in objs)} tris', {o.name: len(o.data.polygons) for o in objs})
    kit.export_glb(out or f'assets/models/items/{name}/{name}{"" if QUALITY == "low" else "_" + QUALITY}.glb', origin='scene')      # any other rule would move the joints to the feet

def snowman(): return [body(), arm('ArmSign', SHOULDER_S, HAND_S), arm('ArmRemote', SHOULDER_G, HAND_G), paddle(), digit(3), digit(2), digit(1), remote(), button()]

if __name__ == '__main__':
    export('race_snowman', snowman, SIZE, ab.opt('--out'))
