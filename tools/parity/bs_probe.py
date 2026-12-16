# ba_meta require api 9
"""BombSquad parity probe (T-200).

Runs the shared parity scenarios inside the original game and writes raw
traces in the format read by ``tools/parity/metrics.py``.

Usage (headless server build, no display needed)::

    BS_PROBE_OUT=/abs/out.json BS_PROBE_REPS=20 \
    ./bombsquad_headless -m <dir holding this file> -e "import bs_probe; bs_probe.start()"

Optional env: ``BS_PROBE_ONLY`` (comma list of scenario names),
``BS_PROBE_SHARD`` (``k/n``: run reps where rep % n == k).

The file is also a plugin: dropping it into the mods folder with
``BS_PROBE_OUT`` set starts the probe automatically.
"""

from __future__ import annotations

import json
import os
from typing import Any, Callable, Generator

import babase
import bascenev1 as bs
from bascenev1lib.actor.bomb import Bomb, ExplodeMessage
from bascenev1lib.actor.spaz import Spaz
from bascenev1lib.maps import FootballStadium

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

    def sample(self) -> None:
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


# ------------------------------------------------------------------- runner
class ProbeActivity(bs.Activity[bs.Player, bs.Team]):
    def __init__(self, settings: dict) -> None:
        super().__init__(settings)
        FootballStadium.preload()
        self.player_mat: bs.Material | None = None

    def on_transition_in(self) -> None:
        super().on_transition_in()
        from bascenev1lib.gameutils import SharedObjects
        self.player_mat = SharedObjects.get().player_material
        self.map = FootballStadium()

    def on_begin(self) -> None:
        super().on_begin()
        self.out = os.environ.get('BS_PROBE_OUT', 'bs_probe_out.json')
        reps = max(1, _env_int('BS_PROBE_REPS', 20))
        only = [s for s in os.environ.get('BS_PROBE_ONLY', '').split(',') if s]
        shard = os.environ.get('BS_PROBE_SHARD', '0/1').split('/')
        k, n = int(shard[0]), max(1, int(shard[1]))
        names = [s for s in SCENARIOS if not only or s in only]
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
            self.probe.sample()
            self.runs.append({
                'scenario': self.current[0], 'rep': self.current[1],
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
