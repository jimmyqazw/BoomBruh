# ba_meta require api 9
"""BombSquad parity probe (T-200).

Runs the shared parity scenarios inside the original game and writes raw
traces in the format read by ``tools/parity/metrics.py``.

Usage (headless server build, no display needed)::

    BS_PROBE_OUT=/abs/out.json BS_PROBE_REPS=20 \
    ./bombsquad_headless -m <dir holding this file> -e "import bs_probe; bs_probe.start()"

Optional env: ``BS_PROBE_ONLY`` (comma list of scenario names),
``BS_PROBE_SHARD`` (``k/n``: run reps where rep % n == k),
``BS_PROBE_MAP`` (M3 map key from ``MAPS``; default ``football``).

The file is also a plugin: dropping it into the mods folder with
``BS_PROBE_OUT`` set starts the probe automatically.
"""

from __future__ import annotations

import json
import math
import os
from typing import Any, Callable, Generator

import babase
import bascenev1 as bs
from bascenev1lib.actor.bomb import Bomb, ExplodeMessage
from bascenev1lib.actor.spaz import Spaz
from bascenev1lib.actor import spazbot
from bascenev1lib.maps import (Bridgit, CragCastle, DoomShroom, FootballStadium,
                               HockeyStadium, Rampage)

ROLLER_RADIUS = 0.30  # node.position is the roller center, not the feet.
SAMPLE_S = 1.0 / 120.0
LANE_Z = 0.0
FORMAT = 1

Script = Generator[float, None, None]


def _env_int(name: str, default: int) -> int:
    try:
        return int(os.environ.get(name, default))
    except ValueError:
        return default


class Probe:
    """Owns the current run: subjects, samples and events."""

    def __init__(self, activity: 'ProbeActivity') -> None:
        self.activity = activity
        self.subjects: dict[str, Any] = {}
        self.samples: dict[str, list[list[float]]] = {}
        self.events: dict[str, Any] = {}
        self.t0 = bs.time()
        self.every = 1  # sample every n-th tick (long M3 scenarios keep traces small)
        self._tick_n = 0

    # ---------------------------------------------------------------- helpers
    def now(self) -> float:
        return round(bs.time() - self.t0, 4)

    def mark(self, name: str, value: Any = None) -> None:
        self.events[name] = self.now() if value is None else value

    def spaz(self, name: str, x: float, angle: float = 90.0,
             foot_y: float = 0.0, invincible: bool = False,
             z: float = LANE_Z) -> Spaz:
        spaz = Spaz(start_invincible=invincible)
        spaz.node.handlemessage(
            'stand', x, foot_y + ROLLER_RADIUS + 0.02, z, angle)
        self.subjects[name] = spaz
        self.samples[name] = []
        return spaz

    def bomb(self, name: str, x: float, y: float = 0.3,
             bomb_type: str = 'normal') -> Bomb:
        bomb = Bomb(position=(x, y, LANE_Z), bomb_type=bomb_type).autoretain()
        self.subjects[name] = bomb
        self.samples[name] = []
        return bomb

    def track(self, name: str, actor: Any) -> None:
        self.subjects[name] = actor
        self.samples.setdefault(name, [])

    def sample(self, force: bool = False) -> None:
        self._tick_n += 1
        if not force and self._tick_n % self.every:
            return
        t = self.now()
        for name, actor in self.subjects.items():
            node = getattr(actor, 'node', None)
            rows = self.samples.get(name)
            if not node or rows is None:
                continue
            p = node.position
            v = node.velocity
            if isinstance(actor, Spaz):
                foot = p[1] - ROLLER_RADIUS
                hp = 100.0 * actor.hitpoints / max(1, actor.hitpoints_max)
                ko = 1.0 if node.knockout > 0.0 else 0.0
                held = 1.0 if node.hold_node else 0.0
            else:
                foot, hp, ko, held = p[1], 100.0, 0.0, 0.0
            rows.append([
                t, round(p[0], 4), round(foot, 4), round(p[2], 4),
                round(v[0], 4), round(v[1], 4), round(v[2], 4),
                ko, round(hp, 3), held])

    def cleanup(self) -> None:
        for actor in self.subjects.values():
            node = getattr(actor, 'node', None)
            if node:
                node.delete()
        self.subjects.clear()


# ------------------------------------------------------------------ scenarios
# Every scenario is mirrored in tests/parity/parity_audit.gd with the same
# name, timing and inputs. Axis convention: motion is along +x.

def sc_fall(p: Probe) -> Script:
    p.spaz('a', 0.0, foot_y=3.0)
    p.mark('start')
    yield 2.0


def sc_idle(p: Probe) -> Script:
    """Stand still; a stack of thin regions finds the top of the head."""
    a = p.spaz('a', 0.0)
    yield 1.5
    shared_mat = bs.Material()
    hits: list[float] = []
    regions = []
    for i in range(70):
        y = 0.80 + 0.01 * i
        mat = bs.Material()

        def _touch(yy: float = y) -> None:
            hits.append(yy)

        mat.add_actions(
            conditions=('they_have_material', p.activity.player_mat),
            actions=(('modify_part_collision', 'collide', True),
                     ('modify_part_collision', 'physical', False),
                     ('call', 'at_connect', _touch)))
        regions.append(bs.newnode('region', attrs={
            'position': (a.node.position[0], y, a.node.position[2]),
            'scale': (0.9, 0.004, 0.9), 'type': 'box',
            'materials': [mat, shared_mat]}))
    yield 1.0
    p.mark('head_top', round(max(hits) + 0.002, 4) if hits else None)
    for r in regions:
        r.delete()


def sc_bomb_rest(p: Probe) -> Script:
    p.bomb('k', 0.0, 1.0)
    p.mark('start')
    yield 1.2
    p.subjects['k'].handlemessage(bs.DieMessage())


def _move(spaz: Spaz, x: float, z: float = 0.0) -> None:
    # node.move_up_down is +forward (= -z); keep the scenario axes in world.
    spaz.on_move_left_right(x)
    spaz.on_move_up_down(-z)


def sc_walk(p: Probe) -> Script:
    a = p.spaz('a', -10.0)
    yield 0.5
    p.mark('press')
    _move(a, 1.0)
    yield 2.0
    p.mark('release')
    _move(a, 0.0)
    yield 1.5


def sc_run(p: Probe) -> Script:
    a = p.spaz('a', -11.5)
    yield 0.5
    p.mark('press')
    a.on_run(1.0)
    _move(a, 1.0)
    yield 4.0
    p.mark('release')
    _move(a, 0.0)
    a.on_run(0.0)
    yield 1.5


def sc_run_reverse(p: Probe) -> Script:
    a = p.spaz('a', -11.5)
    yield 0.5
    a.on_run(1.0)
    _move(a, 1.0)
    p.mark('press')
    yield 3.0
    p.mark('turn')
    _move(a, -1.0)
    yield 2.0


def sc_run_turn90(p: Probe) -> Script:
    a = p.spaz('a', -11.5)
    yield 0.5
    a.on_run(1.0)
    _move(a, 1.0)
    p.mark('press')
    yield 3.0
    p.mark('turn')
    _move(a, 0.0, 1.0)
    yield 0.8
    _move(a, 0.0)
    a.on_run(0.0)
    yield 0.5


def _jump(a: Spaz) -> Script:
    a.on_jump_press()
    yield 0.1
    a.on_jump_release()


def sc_jump(p: Probe) -> Script:
    a = p.spaz('a', 0.0)
    yield 1.0
    p.mark('jump')
    yield from _jump(a)
    yield 1.4


def sc_run_jump(p: Probe) -> Script:
    a = p.spaz('a', -11.5)
    yield 0.5
    a.on_run(1.0)
    _move(a, 1.0)
    yield 1.5
    p.mark('jump')
    yield from _jump(a)
    yield 1.4


def sc_air_control(p: Probe) -> Script:
    a = p.spaz('a', 0.0)
    yield 1.0
    p.mark('jump')
    a.on_jump_press()
    yield 0.05
    p.mark('press')
    _move(a, 1.0)
    yield 0.05
    a.on_jump_release()
    yield 1.4


def sc_drop_run(p: Probe) -> Script:
    a = p.spaz('a', -11.5, foot_y=2.0)
    a.on_run(1.0)
    _move(a, 1.0)
    p.mark('press')
    yield 3.0


def _punch_at(p: Probe, run: float, move: float) -> Script:
    start = (-11.5 if run > 0.0 else -6.0) if move > 0.0 else -0.8
    a = p.spaz('a', start)
    b = p.spaz('b', 0.0, angle=270.0)
    yield 1.1  # spawn protection off
    if move > 0.0:
        a.on_run(run)
        _move(a, move)
        p.mark('press')
        while a.node and b.node and b.node.position[0] - a.node.position[0] > (
                1.05 if run > 0 else 0.9):
            yield SAMPLE_S
    p.mark('punch')
    p.mark('punch_speed', round(abs(a.node.velocity[0]), 4))
    a.on_punch_press()
    yield 0.05
    a.on_punch_release()
    yield 0.25
    _move(a, 0.0)
    a.on_run(0.0)
    yield 2.5


def sc_punch_stand(p: Probe) -> Script:
    yield from _punch_at(p, 0.0, 0.0)


def sc_punch_walk(p: Probe) -> Script:
    yield from _punch_at(p, 0.0, 1.0)


def sc_punch_run(p: Probe) -> Script:
    yield from _punch_at(p, 1.0, 1.0)


BLAST_RADIUS = 2.0
BLAST_FRACTIONS = (0.10, 0.25, 0.50, 0.75, 0.95)


# M2 (T-298): bomb types and their blast radii (PY/actor/bomb.py: ice x1.2, impact and
# land mine x0.7 of the standard 2.0).
BOMB_TYPES = {'ice': ('ice', 2.4), 'sticky': ('sticky', 2.0),
              'impact': ('impact', 1.4), 'mine': ('land_mine', 1.4)}
CHAIN_COUNT = 10
CHAIN_SPACING = 1.5


def _blast_at(p: Probe, fraction: float, bomb_type: str = 'normal',
              radius: float = BLAST_RADIUS) -> Script:
    p.spaz('b', 0.0, angle=270.0)
    yield 1.1
    k = p.bomb('k', -fraction * radius, bomb_type=bomb_type)
    # Detonate in the spawn step, before contacts can push the bomb away.
    p.mark('blast')
    p.mark('blast_distance', round(abs(
        p.subjects['b'].node.position[0] - k.node.position[0]), 4))
    k.handlemessage(ExplodeMessage())
    yield 3.0


def _make_blast(frac: float, bomb_type: str = 'normal',
                radius: float = BLAST_RADIUS) -> Callable[[Probe], Script]:
    def _sc(p: Probe) -> Script:
        yield from _blast_at(p, frac, bomb_type, radius)
    return _sc


def sc_chain(p: Probe) -> Script:
    bombs = [p.bomb(f'k{i}', -float(i) * CHAIN_SPACING)
             for i in range(CHAIN_COUNT)]
    yield 0.3
    p.mark('blast')
    bombs[0].handlemessage(ExplodeMessage())
    yield 4.0


def sc_spawn_protect(p: Probe) -> Script:
    k = p.bomb('k', -0.5)
    yield 0.4
    p.spaz('b', 0.0, angle=270.0, invincible=True)
    yield 0.3
    p.mark('blast')
    k.handlemessage(ExplodeMessage())
    yield 1.0


def _hold_then(p: Probe, hold_s: float, run: float, move: float,
               throw_with: str) -> Script:
    a = p.spaz('a', -10.0 if move else 0.0)
    yield 1.1
    if move:
        a.on_run(run)
        _move(a, move)
        yield 1.5
    p.mark('bomb_press')
    a.on_bomb_press()
    if throw_with != 'back':
        yield 0.05
        a.on_bomb_release()
        yield max(0.0, hold_s - 0.05)
    else:
        yield hold_s
    held = a.node.hold_node
    if held:
        p.track('k', _NodeRef(held))
    p.mark('throw')
    p.mark('throw_speed', round(abs(a.node.velocity[0]), 4))
    if throw_with == 'bomb':
        a.on_bomb_press()
        yield 0.05
        a.on_bomb_release()
    else:
        a.on_pickup_press()
        yield 0.05
        a.on_pickup_release()
        if throw_with == 'back':
            a.on_bomb_release()
    yield 0.3
    _move(a, 0.0)
    a.on_run(0.0)
    yield 2.0


class _NodeRef:
    def __init__(self, node: bs.Node) -> None:
        self.node = node


def sc_throw_stand(p: Probe) -> Script:
    yield from _hold_then(p, 1.0, 0.0, 0.0, 'bomb')


def sc_throw_quick(p: Probe) -> Script:
    yield from _hold_then(p, 0.1, 0.0, 0.0, 'bomb')


def sc_throw_run(p: Probe) -> Script:
    yield from _hold_then(p, 0.6, 1.0, 1.0, 'bomb')


def sc_throw_back(p: Probe) -> Script:
    yield from _hold_then(p, 1.0, 0.0, 0.0, 'back')


def sc_throw_aim(p: Probe) -> Script:
    """Stand still, hold 1 s, tilt the stick +x for 2 steps, then throw."""
    a = p.spaz('a', 0.0)
    yield 1.1
    p.mark('bomb_press')
    a.on_bomb_press()
    yield 0.05
    a.on_bomb_release()
    yield 0.95
    held = a.node.hold_node
    if held:
        p.track('k', _NodeRef(held))
    _move(a, 1.0)
    yield 2 * SAMPLE_S
    p.mark('throw')
    p.mark('throw_speed', round(abs(a.node.velocity[0]), 4))
    a.on_bomb_press()
    yield 0.05
    a.on_bomb_release()
    _move(a, 0.0)
    yield 2.0


def sc_carry_run(p: Probe) -> Script:
    a = p.spaz('a', -11.5)
    yield 1.1
    a.on_bomb_press()
    yield 0.05
    a.on_bomb_release()
    yield 0.1  # the 3 s fuse ends after the run window
    p.mark('press')
    a.on_run(1.0)
    _move(a, 1.0)
    yield 2.5
    _move(a, 0.0)
    a.on_run(0.0)
    yield 0.3


def sc_grab_awake(p: Probe) -> Script:
    a = p.spaz('a', -0.75)
    p.spaz('b', 0.0, angle=270.0)
    yield 1.5
    p.mark('grab')
    a.on_pickup_press()
    yield 0.1
    a.on_pickup_release()
    yield 0.4
    hold = a.node.hold_node
    p.mark('grabbed', 1 if hold and hold == p.subjects['b'].node else 0)
    yield 0.2


def _impact_at(p: Probe, speed: float) -> Script:
    b = p.spaz('b', 0.0, angle=270.0)
    yield 1.1
    head_y = b.node.position[1] + 0.65
    flight = 2.0 / speed
    # Aim so gravity (20) brings the bomb to head height at x = 0.
    vy = 0.5 * 20.0 * flight
    k = p.bomb('k', -2.0, head_y)
    k.node.velocity = (speed, vy, 0.0)
    p.mark('impact')
    yield 1.5


def sc_impact_8(p: Probe) -> Script:
    yield from _impact_at(p, 8.0)


def sc_impact_14(p: Probe) -> Script:
    yield from _impact_at(p, 14.0)


REACH_DISTANCES = tuple(round(0.5 + 0.1 * i, 2) for i in range(12))


def sc_grab_reach(p: Probe) -> Script:
    """12 pairs side by side; each dummy is already down. Reach = farthest grab."""
    pairs = []
    for i, d in enumerate(REACH_DISTANCES):
        x0, z = -10.0 + 4.0 * (i % 6), -2.0 if i < 6 else 2.0
        a = p.spaz(f'a{i}', x0 - d, z=z)
        b = p.spaz(f'b{i}', x0, angle=270.0, z=z)
        pairs.append((d, a, b))
    yield 1.1
    for _, _, b in pairs:
        b.node.handlemessage('knockout', 3000.0)
    yield 0.8
    p.mark('grab')
    for _, a, _ in pairs:
        a.on_pickup_press()
    yield 0.1
    for _, a, _ in pairs:
        a.on_pickup_release()
    yield 0.4
    grabbed = [d for d, a, b in pairs if a.node and b.node and a.node.hold_node == b.node]
    p.mark('reach', max(grabbed) if grabbed else 0.0)
    p.mark('reach_hits', grabbed)
    # Only keep one pair in the trace to keep the file small.
    for name in list(p.samples):
        if name not in ('a0', 'b0'):
            p.samples.pop(name)
    yield 0.1


def sc_fall_damage(p: Probe) -> Script:
    a = p.spaz('a', 0.0, foot_y=6.0)
    yield 0.05
    a.node.handlemessage('knockout', 1000.0)
    p.mark('start')
    yield 3.0


# ------------------------------------------------------------------ M3 (T-398)
MAPS: dict[str, type[bs.Map]] = {
    'shroom': DoomShroom, 'bridgit': Bridgit, 'hockey': HockeyStadium,
    'football': FootballStadium, 'crag': CragCastle, 'rampage': Rampage,
}
SCAN_STEP = 0.25
SCAN_BATCH = 1200
# Sphere radius 0.12 m at this scale (contact 0.12 below the center on flat ground). Smaller
# spheres tunnel through thin decks; tests/parity/parity_audit.gd sweeps the same radius.
SCAN_BODY_SCALE = 0.4
SCAN_RADIUS = 0.12


def _box(defs: Any, key: str) -> list[float] | None:
    box = defs.boxes.get(key)
    return [round(v, 4) for v in box[0:3]] + [round(v, 4) for v in box[6:9]] if box else None


def _pt(defs: Any, key: str) -> list[float] | None:
    pt = defs.points.get(key)
    return [round(v, 4) for v in pt[0:3]] if pt else None


def sc_ground_scan(p: Probe) -> Script:
    """Drop small spheres on a grid over map_bounds; record where each first touches footing.

    The source has no ground shapes (PLAN.md §7), so this is the only way to read them.
    """
    from bascenev1lib.gameutils import SharedObjects
    shared = SharedObjects.get()
    defs = p.activity.map.defs
    bounds = defs.boxes['map_bounds']
    aoi = defs.boxes['area_of_interest_bounds']
    cx, cz, sx, sz = bounds[0], bounds[2], bounds[6], bounds[8]
    top = max(aoi[1] + 0.5 * aoi[7], bounds[1]) + 1.0
    nx, nz = int(sx / SCAN_STEP) + 1, int(sz / SCAN_STEP) + 1
    x0, z0 = cx - 0.5 * (nx - 1) * SCAN_STEP, cz - 0.5 * (nz - 1) * SCAN_STEP
    heights: list[float | None] = [None] * (nx * nz)
    own = bs.Material()
    hit = bs.Material()
    own.add_actions(conditions=('they_have_material', own),
                    actions=(('modify_part_collision', 'collide', False),))

    errors: list[str] = []

    def _touch() -> None:
        # Props fall straight down, so the grid cell follows from the prop's own x and z.
        try:
            coll = bs.getcollision()
            node = coll.sourcenode
            center = node.position
            contact = coll.position
        except Exception as exc:  # pylint: disable=broad-except
            if len(errors) < 5:
                errors.append(repr(exc))
            return
        ix = round((center[0] - x0) / SCAN_STEP)
        iz = round((center[2] - z0) / SCAN_STEP)
        if 0 <= ix < nx and 0 <= iz < nz and heights[iz * nx + ix] is None:
            heights[iz * nx + ix] = round(contact[1], 3)

    hit.add_actions(conditions=('they_have_material', shared.footing_material),
                    actions=(('call', 'at_connect', _touch),))
    p.mark('scan_step', SCAN_STEP)
    p.mark('scan_radius', SCAN_RADIUS)
    p.mark('scan_origin', [round(x0, 4), round(z0, 4)])
    p.mark('scan_size', [nx, nz])
    p.mark('scan_top', round(top, 3))
    p.mark('bounds', _box(defs, 'map_bounds'))
    p.mark('aoi', _box(defs, 'area_of_interest_bounds'))
    p.mark('spawns', {k: _pt(defs, k) for k in defs.points if 'spawn' in k})
    p.mark('goals', [_box(defs, k) for k in ('goal1', 'goal2') if k in defs.boxes])
    for start in range(0, nx * nz, SCAN_BATCH):
        nodes = []
        for i in range(start, min(start + SCAN_BATCH, nx * nz)):
            x, z = x0 + (i % nx) * SCAN_STEP, z0 + (i // nx) * SCAN_STEP
            nodes.append(bs.newnode('prop', attrs={
                'body': 'sphere', 'body_scale': SCAN_BODY_SCALE, 'position': (x, top, z),
                'shadow_size': 0.0, 'gravity_scale': 0.25,
                'materials': [own, hit]}))
        yield 3.0
        for node in nodes:
            if node:
                node.delete()
        yield 0.05
    p.mark('heights', heights)
    p.mark('scan_errors', errors)


# Project bot type -> original class (DESIGN_ACTIVE.md §3.1).
BOT_TYPES: dict[str, str] = {
    'brawler': 'BrawlerBot', 'bomber': 'BomberBot', 'charger': 'ChargerBot',
    'sticky': 'StickyBot', 'impact': 'TriggerBot', 'explodey': 'ExplodeyBot',
    'heavy': 'BrawlerBotProShielded',
}
BOT_COUNT = 4
BOT_RING = 5.0  # the football field is 11.5 m wide: an 8 m ring drops two bots off it
BOT_LIMIT_S = 40.0


class _DummyBotSet(spazbot.SpazBotSet):
    """The stock set with the dummy as the only 'player' (bots only chase players)."""

    def __init__(self, target: Spaz) -> None:
        self.target = target
        super().__init__()

    def _update(self) -> None:
        bot_list = self._bot_lists[self._bot_update_list] = [
            b for b in self._bot_lists[self._bot_update_list] if b]
        self._bot_update_list = (self._bot_update_list + 1) % self._bot_list_count
        pts = []
        if self.target.is_alive() and self.target.node:
            pts.append((bs.Vec3(self.target.node.position), bs.Vec3(self.target.node.velocity)))
        for bot in bot_list:
            bot.set_player_points(pts)
            bot.update_ai()


def _new_bot(p: Probe, cls: type) -> Any:
    # SpazBot.__init__ asserts a GameActivity or the main menu; the probe is neither.
    import bascenev1lib.mainmenu as menu
    real = menu.MainMenuActivity
    menu.MainMenuActivity = type(p.activity)  # type: ignore[misc]
    try:
        return cls()
    finally:
        menu.MainMenuActivity = real  # type: ignore[misc]


def _bot_fight(p: Probe, kind: str) -> Script:
    """BOT_COUNT bots of one kind against a dummy that never moves (PLAN.md §7)."""
    p.every = 12  # 10 Hz
    b = p.spaz('b', 0.0, angle=270.0)
    yield 1.1  # spawn protection off
    hits: list[list[Any]] = []
    real_handle = b.handlemessage

    def _handle(msg: Any) -> Any:
        if isinstance(msg, bs.HitMessage):
            hits.append([p.now(), msg.hit_type, msg.hit_subtype])
        return real_handle(msg)

    b.handlemessage = _handle  # type: ignore[method-assign]
    botset = _DummyBotSet(b)
    cls = getattr(spazbot, BOT_TYPES[kind])
    punches: list[float] = []
    bombs: list[float] = []
    bots = []
    for i in range(BOT_COUNT):
        ang = math.radians(45.0 + 90.0 * i)
        pos = (BOT_RING * math.cos(ang), ROLLER_RADIUS + 0.02, BOT_RING * math.sin(ang))
        bot = _new_bot(p, cls)
        real_punch, real_drop = bot.on_punch_press, bot.drop_bomb

        def _punch(rp: Callable = real_punch, b: Any = bot) -> None:
            # Count punches, not presses: a press inside the cooldown does nothing (spaz.py), and
            # the project counts EventBus.punch_thrown.
            before = b.last_punch_time_ms
            rp()
            if b.last_punch_time_ms != before:
                punches.append(p.now())

        def _drop(rd: Callable = real_drop) -> Any:
            bomb = rd()
            if bomb is not None:
                bombs.append(p.now())
            return bomb

        bot.on_punch_press = _punch  # type: ignore[method-assign]
        bot.drop_bomb = _drop  # type: ignore[method-assign]
        bot.handlemessage(bs.StandMessage(pos, math.degrees(ang) + 180.0))
        botset.add_bot(bot)
        p.track(f'a{i}', bot)
        bots.append(bot)
    p.mark('start')
    while p.now() - p.events['start'] < BOT_LIMIT_S and b.is_alive():
        yield 0.05
    p.mark('end')
    p.mark('killed', 0 if b.is_alive() else 1)
    p.mark('punches', punches)
    p.mark('bombs', bombs)
    p.mark('hits', hits)
    p.mark('bots_fell', sum(1 for bot in bots if bot.node and bot.node.position[1] < -1.0))
    p.mark('bots_dead', sum(1 for bot in bots if not bot.is_alive()))
    botset.stop_moving()
    botset.clear()
    yield 0.2


def sc_bot_params(p: Probe) -> Script:
    """Source values of every bot class (PLAN.md §7 class A), read off the classes."""
    params = {}
    for kind, name in BOT_TYPES.items():
        cls = getattr(spazbot, name)
        params[kind] = {
            'punch': cls.punchiness, 'throw': cls.throwiness,
            'throw_min': cls.throw_dist_min, 'throw_max': cls.throw_dist_max,
            'throw_rate': cls.throw_rate, 'bombs': cls.default_bomb_count,
            'runs': 1 if cls.run else 0,
        }
    p.mark('params', params)
    yield 0.1


def _make_fight(kind: str) -> Callable[[Probe], Script]:
    def _sc(p: Probe) -> Script:
        yield from _bot_fight(p, kind)
    return _sc


def _make_spin(rps: float, run: bool) -> Callable[[Probe], Script]:
    """Circle the stick at ``rps`` turns a second for 3 s, running or not.

    Records ``spin`` rows: [t, torso yaw, horizontal speed, knocked out,
    punch_momentum_angular] every tick (yaw from position_forward and
    torso_position, unwrapped by the reader). Not mirrored in parity_audit and
    not in baseline.json: tests/test_spaz_move.gd (_spin) holds the measured
    result (2026-12-22, 3 reps: spin_walk 6.3/9.4/12.5/18.7 rad/s, dizzy at
    ~1.1 s from 2 turns a second; spin_run only 3-8 rad/s, it runs off).
    """
    def _sc(p: Probe) -> Script:
        a = p.spaz('a', 0.0)
        yield 0.5
        p.mark('press')
        if run:
            a.on_run(1.0)
        rows: list[list[float]] = []
        start = bs.time()
        while True:
            el = bs.time() - start
            if el >= 3.0:
                break
            ang = 2.0 * math.pi * rps * el
            a.on_move_left_right(math.cos(ang))
            a.on_move_up_down(math.sin(ang))
            n = a.node
            if n:
                f = n.position_forward
                c = n.torso_position
                v = n.velocity
                rows.append([round(el, 4),
                             round(math.atan2(f[0] - c[0], f[2] - c[2]), 4),
                             round(math.hypot(v[0], v[2]), 3),
                             1.0 if n.knockout > 0.0 else 0.0,
                             round(n.punch_momentum_angular, 4)])
            yield SAMPLE_S
        _move(a, 0.0)
        a.on_run(0.0)
        p.mark('spin', rows)
        yield 0.5
    return _sc


SCENARIOS: dict[str, Callable[[Probe], Script]] = {
    'fall': sc_fall,
    'idle': sc_idle,
    'bomb_rest': sc_bomb_rest,
    'walk': sc_walk,
    'run': sc_run,
    'run_reverse': sc_run_reverse,
    'run_turn90': sc_run_turn90,
    'jump': sc_jump,
    'run_jump': sc_run_jump,
    'air_control': sc_air_control,
    'drop_run': sc_drop_run,
    'punch_stand': sc_punch_stand,
    'punch_walk': sc_punch_walk,
    'punch_run': sc_punch_run,
    'spawn_protect': sc_spawn_protect,
    'throw_stand': sc_throw_stand,
    'throw_quick': sc_throw_quick,
    'throw_run': sc_throw_run,
    'throw_back': sc_throw_back,
    'throw_aim': sc_throw_aim,
    'carry_run': sc_carry_run,
    'grab_awake': sc_grab_awake,
    'fall_damage': sc_fall_damage,
    'grab_reach': sc_grab_reach,
    'impact_8': sc_impact_8,
    'impact_14': sc_impact_14,
}
for _f in BLAST_FRACTIONS:
    SCENARIOS[f'blast_{int(_f * 100):02d}'] = _make_blast(_f)
    for _name, (_type, _radius) in BOMB_TYPES.items():
        SCENARIOS[f'bt_{_name}_{int(_f * 100):02d}'] = _make_blast(_f, _type, _radius)
SCENARIOS['chain_10'] = sc_chain
for _rps in (1.0, 1.5, 2.0, 3.0):
    SCENARIOS[f'spin_walk_{int(_rps * 10):02d}'] = _make_spin(_rps, False)
    SCENARIOS[f'spin_run_{int(_rps * 10):02d}'] = _make_spin(_rps, True)
def sc_hockey_run(p: Probe) -> Script:
    """Needs BS_PROBE_MAP=hockey. Run 2.5 s on the ice beside the goal mouths, then let go."""
    a = p.spaz('a', -11.0, z=HOCKEY_LANE_Z)
    yield 0.5
    p.mark('press')
    a.on_run(1.0)
    _move(a, 1.0)
    yield 2.5
    p.mark('release')
    _move(a, 0.0)
    a.on_run(0.0)
    yield 3.0


HOCKEY_LANE_Z = -3.5  # goal mouths span |z| < 1.5 at x = ±8.45


for _key in MAPS:  # run each with BS_PROBE_MAP=<key>; the runner refuses a mismatched map
    SCENARIOS[f'scan_{_key}'] = sc_ground_scan
SCENARIOS['hockey_run'] = sc_hockey_run
SCENARIOS['bot_params'] = sc_bot_params
for _kind in BOT_TYPES:
    SCENARIOS[f'bots_{_kind}'] = _make_fight(_kind)


def _map_ok(scenario: str, map_key: str) -> bool:
    if scenario.startswith('scan_'):
        return scenario == f'scan_{map_key}'
    if scenario == 'hockey_run':
        return map_key == 'hockey'
    return map_key == 'football'  # every other scenario is calibrated on the football lane


# ------------------------------------------------------------------- runner
class ProbeActivity(bs.Activity[bs.Player, bs.Team]):
    def __init__(self, settings: dict) -> None:
        super().__init__(settings)
        self.map_key = os.environ.get('BS_PROBE_MAP', 'football')
        self.map_cls = MAPS.get(self.map_key, FootballStadium)
        self.map_cls.preload()
        self.player_mat: bs.Material | None = None

    def on_transition_in(self) -> None:
        super().on_transition_in()
        from bascenev1lib.gameutils import SharedObjects
        self.player_mat = SharedObjects.get().player_material
        self.map = self.map_cls()

    def on_begin(self) -> None:
        super().on_begin()
        self.out = os.environ.get('BS_PROBE_OUT', 'bs_probe_out.json')
        reps = max(1, _env_int('BS_PROBE_REPS', 20))
        only = [s for s in os.environ.get('BS_PROBE_ONLY', '').split(',') if s]
        shard = os.environ.get('BS_PROBE_SHARD', '0/1').split('/')
        k, n = int(shard[0]), max(1, int(shard[1]))
        names = [s for s in SCENARIOS if (not only or s in only) and _map_ok(s, self.map_key)]
        self.queue = [(s, r) for s in names for r in range(reps)
                      if r % n == k]
        self.runs: list[dict] = []
        self.probe: Probe | None = None
        self.script: Script | None = None
        self.wait_until = 0.0
        self.sampler = bs.timer(SAMPLE_S, self._tick, repeat=True)
        bs.timer(0.5, self._next)

    def _next(self) -> None:
        if self.probe is not None:
            self.probe.sample(force=True)
            self.runs.append({
                'scenario': self.current[0], 'rep': self.current[1], 'map': self.map_key,
                'samples': self.probe.samples, 'events': self.probe.events})
            self.probe.cleanup()
            self.probe = None
        if not self.queue:
            self._finish()
            return
        self.current = self.queue.pop(0)
        self.probe = Probe(self)
        self.script = SCENARIOS[self.current[0]](self.probe)
        self.wait_until = bs.time()
        self._advance()

    def _advance(self) -> None:
        assert self.script is not None
        try:
            delay = next(self.script)
        except StopIteration:
            bs.timer(0.3, self._next)  # let nodes settle away from the lane
            self.script = None
            return
        except Exception as exc:  # keep going; record the failure
            assert self.probe is not None
            self.probe.mark('error', repr(exc))
            self.script = None
            bs.timer(0.3, self._next)
            return
        self.wait_until = bs.time() + max(0.0, delay)

    def _tick(self) -> None:
        if self.probe is None:
            return
        self.probe.sample()
        if self.script is not None and bs.time() + 1e-6 >= self.wait_until:
            self._advance()

    def _finish(self) -> None:
        data = {
            'format': FORMAT,
            'source': 'bombsquad',
            'version': babase.app.env.engine_version,
            'build': babase.app.env.engine_build_number,
            'sample_s': SAMPLE_S,
            'runs': self.runs,
        }
        with open(self.out, 'w', encoding='utf-8') as f:
            json.dump(data, f, separators=(',', ':'))
        print(f'BS_PROBE wrote {len(self.runs)} runs to {self.out}')
        babase.quit()


class ProbeSession(bs.Session):
    def __init__(self) -> None:
        super().__init__()
        self.setactivity(bs.newactivity(ProbeActivity))

    def on_player_request(self, player: bs.SessionPlayer) -> bool:
        return False


def start() -> None:
    babase.apptimer(1.0, lambda: bs.new_host_session(ProbeSession))


# ba_meta export babase.Plugin
class ProbePlugin(babase.Plugin):
    def on_app_running(self) -> None:
        if os.environ.get('BS_PROBE_OUT') and not os.environ.get(
                'BS_PROBE_MANUAL'):
            start()
