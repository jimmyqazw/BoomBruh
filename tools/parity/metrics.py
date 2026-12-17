"""Turn raw parity traces into comparable metrics (T-200).

Both sides write the same trace format, so every metric is defined once here:
``tools/parity/bs_probe.py`` (original game) and
``tests/parity/parity_audit.gd`` (this project).

Trace format (``format`` 1)::

    {"source": "bombsquad" | "project", "runs": [
        {"scenario": str, "rep": int, "events": {name: time | value},
         "samples": {subject: [[t, x, foot_y, z, vx, vy, vz, ko, hp_pct, held], ...]}}]}

``foot_y`` is the lowest point of a character (ground = 0). For bombs it is
the bomb center. ``hp_pct`` is the remaining health in % of max health.
"""

from __future__ import annotations

import json
import math
import statistics
from typing import Any, Callable, Iterable, Optional

T, X, Y, Z, VX, VY, VZ, KO, HP, HELD = range(10)
GROUND_EPS = 0.04
DROP_RECOVER_SPEED = 2.0  # m/s, about walking speed
BLAST_FRACTIONS = (10, 25, 50, 75, 95)

Run = dict[str, Any]
Metric = Callable[[Run], Optional[float]]


# ------------------------------------------------------------------ helpers
def _s(run: Run, who: str) -> list[list[float]]:
    return run['samples'].get(who, [])


def _ev(run: Run, name: str) -> Any:
    return run['events'].get(name)


def _hspeed(row: list[float]) -> float:
    return math.hypot(row[VX], row[VZ])


def _window(rows: list[list[float]], t0: float, t1: float = 1e9) -> list[list[float]]:
    return [r for r in rows if t0 <= r[T] <= t1]


def _at(rows: list[list[float]], t: float) -> list[float] | None:
    best = None
    for r in rows:
        if r[T] <= t + 1e-6:
            best = r
        else:
            break
    return best if best is not None else (rows[0] if rows else None)


def _hdist(a: list[float], b: list[float]) -> float:
    return math.hypot(a[X] - b[X], a[Z] - b[Z])


def _first(rows: Iterable[list[float]], pred: Callable[[list[float]], bool]) -> list[float] | None:
    for r in rows:
        if pred(r):
            return r
    return None


def _airtime(rows: list[list[float]], t0: float) -> tuple[float, float] | None:
    """Take-off and touch-down times of the first hop after t0."""
    after = _window(rows, t0)
    if not after:
        return None
    base = after[0][Y]
    up = _first(after, lambda r: r[Y] > base + GROUND_EPS)
    if up is None:
        return None
    down = _first(_window(after, up[T] + 0.05), lambda r: r[Y] <= base + GROUND_EPS)
    return (up[T], down[T]) if down else None


# ---------------------------------------------------------------- movement
def gravity(run: Run) -> float | None:
    rows = [r for r in _window(_s(run, 'a'), 0.03, 0.30) if r[Y] > 0.2]
    if len(rows) < 4:
        return None
    ts = [r[T] for r in rows]
    vs = [r[VY] for r in rows]
    mt, mv = statistics.fmean(ts), statistics.fmean(vs)
    den = sum((t - mt) ** 2 for t in ts)
    return -sum((t - mt) * (v - mv) for t, v in zip(ts, vs)) / den if den else None


def stand_height(run: Run) -> float | None:
    v = _ev(run, 'head_top')
    return float(v) if v is not None else None


def bomb_diameter(run: Run) -> float | None:
    rows = _s(run, 'k')
    if not rows:
        return None
    tail = _window(rows, rows[-1][T] - 0.3)
    return 2.0 * statistics.median(r[Y] for r in tail)


def _press_window(run: Run, end_event: str) -> list[list[float]]:
    return _window(_s(run, 'a'), _ev(run, 'press') or 0.0, _ev(run, end_event) or 1e9)


def top_speed(end_event: str) -> Metric:
    def m(run: Run) -> float | None:
        rows = _press_window(run, end_event)
        return max((_hspeed(r) for r in rows), default=None)
    return m


def time_to_90(end_event: str) -> Metric:
    def m(run: Run) -> float | None:
        rows = _press_window(run, end_event)
        vmax = max((_hspeed(r) for r in rows), default=0.0)
        hit = _first(rows, lambda r: _hspeed(r) >= 0.9 * vmax)
        return hit[T] - rows[0][T] if hit and vmax > 0.1 else None
    return m


def slide_after_release(run: Run) -> float | None:
    rows = _window(_s(run, 'a'), _ev(run, 'release') or 0.0)
    if not rows:
        return None
    stop = _first(rows, lambda r: _hspeed(r) < 0.1) or rows[-1]
    return _hdist(rows[0], stop)


def reverse_overshoot(run: Run) -> float | None:
    rows = _window(_s(run, 'a'), _ev(run, 'turn') or 0.0)
    return max(r[X] for r in rows) - rows[0][X] if rows else None


def reverse_time(run: Run) -> float | None:
    before = _window(_s(run, 'a'), 0.0, _ev(run, 'turn') or 0.0)
    rows = _window(_s(run, 'a'), _ev(run, 'turn') or 0.0)
    vmax = max((_hspeed(r) for r in before), default=0.0)
    hit = _first(rows, lambda r: -r[VX] >= 0.9 * vmax)
    return hit[T] - rows[0][T] if hit and rows else None


def turn90_overshoot(run: Run) -> float | None:
    rows = _window(_s(run, 'a'), _ev(run, 'turn') or 0.0, (_ev(run, 'turn') or 0.0) + 1.0)
    return max(r[X] for r in rows) - rows[0][X] if rows else None


def turn90_time(run: Run) -> float | None:
    before = _window(_s(run, 'a'), 0.0, _ev(run, 'turn') or 0.0)
    rows = _window(_s(run, 'a'), _ev(run, 'turn') or 0.0, (_ev(run, 'turn') or 0.0) + 1.0)
    vmax = max((_hspeed(r) for r in before), default=0.0)
    hit = _first(rows, lambda r: abs(r[VZ]) >= 0.9 * vmax)
    return hit[T] - rows[0][T] if hit and rows else None


def jump_height(run: Run) -> float | None:
    rows = _window(_s(run, 'a'), _ev(run, 'jump') or 0.0)
    return max(r[Y] for r in rows) - rows[0][Y] if rows else None


def jump_airtime(run: Run) -> float | None:
    hop = _airtime(_s(run, 'a'), _ev(run, 'jump') or 0.0)
    return hop[1] - hop[0] if hop else None


def jump_distance(run: Run) -> float | None:
    rows = _s(run, 'a')
    hop = _airtime(rows, _ev(run, 'jump') or 0.0)
    if not hop:
        return None
    a, b = _at(rows, hop[0]), _at(rows, hop[1])
    return _hdist(a, b) if a and b else None


def drop_recover(run: Run) -> float | None:
    rows = _s(run, 'a')
    land = _first(_window(rows, 0.1), lambda r: r[Y] <= GROUND_EPS)
    if not land:
        return None
    hit = _first(_window(rows, land[T]), lambda r: _hspeed(r) >= DROP_RECOVER_SPEED)
    return hit[T] - land[T] if hit else None


def carry_speed(run: Run) -> float | None:
    rows = [r for r in _window(_s(run, 'a'), _ev(run, 'press') or 0.0) if r[HELD] > 0.5]
    return max((_hspeed(r) for r in rows), default=None)


# ------------------------------------------------------------------ combat
def _hit_rows(run: Run, event: str, span: float) -> list[list[float]]:
    t0 = _ev(run, event)
    return _window(_s(run, 'b'), t0, t0 + span) if t0 is not None else []


def damage_after(event: str, span: float) -> Metric:
    def m(run: Run) -> float | None:
        rows = _hit_rows(run, event, span)
        return rows[0][HP] - min(r[HP] for r in rows) if rows else None
    return m


def knocked(event: str, span: float = 0.8) -> Metric:
    def m(run: Run) -> float | None:
        rows = _hit_rows(run, event, span)
        return (1.0 if any(r[KO] > 0.5 for r in rows) else 0.0) if rows else None
    return m


def knock_time(event: str) -> Metric:
    """Seconds from the first knocked sample to the first upright one after it."""
    def m(run: Run) -> float | None:
        rows = _hit_rows(run, event, 99.0)
        start = _first(rows, lambda r: r[KO] > 0.5)
        if not start:
            return 0.0 if rows else None
        end = _first(_window(rows, start[T]), lambda r: r[KO] < 0.5)
        return (end or rows[-1])[T] - start[T]
    return m


def launch(event: str, axis: str) -> Metric:
    def m(run: Run) -> float | None:
        rows = _hit_rows(run, event, 0.3)
        if not rows:
            return None
        if axis == 'h':
            return max(_hspeed(r) for r in rows) - _hspeed(rows[0])
        return max(r[VY] for r in rows) - rows[0][VY]
    return m


def flight(event: str, axis: str) -> Metric:
    def m(run: Run) -> float | None:
        rows = _hit_rows(run, event, 99.0)
        if not rows:
            return None
        if axis == 'h':
            return _hdist(rows[0], rows[-1])
        return max(r[Y] for r in rows) - rows[0][Y]
    return m


def event_value(name: str) -> Metric:
    def m(run: Run) -> float | None:
        v = _ev(run, name)
        return float(v) if v is not None else None
    return m


def spawn_damage(run: Run) -> float | None:
    rows = _hit_rows(run, 'blast', 0.5)
    return rows[0][HP] - min(r[HP] for r in rows) if rows else None


def fall_damage(run: Run) -> float | None:
    rows = _s(run, 'a')
    return rows[0][HP] - rows[-1][HP] if rows else None


# ------------------------------------------------------------------- throws
def _release(run: Run) -> list[float] | None:
    t0 = _ev(run, 'throw')
    rows = _window(_s(run, 'k'), (t0 or 0.0) + 0.06) if t0 is not None else []
    return rows[0] if rows else None


def throw_speed(axis: str) -> Metric:
    def m(run: Run) -> float | None:
        r = _release(run)
        if not r:
            return None
        return _hspeed(r) if axis == 'h' else r[VY]
    return m


def throw_angle(run: Run) -> float | None:
    r = _release(run)
    return math.degrees(math.atan2(r[VY], _hspeed(r))) if r else None


def throw_landing(signed: bool) -> Metric:
    """Horizontal distance from the thrower (at the throw) to the first bounce."""
    def m(run: Run) -> float | None:
        t0 = _ev(run, 'throw')
        if t0 is None:
            return None
        thrower = _at(_s(run, 'a'), t0)
        rows = _window(_s(run, 'k'), t0 + 0.06)
        if not thrower or len(rows) < 3:
            return None
        apex = max(range(len(rows)), key=lambda i: rows[i][Y])
        land = rows[-1]
        for i in range(apex + 1, len(rows) - 1):
            if rows[i + 1][Y] >= rows[i][Y] - 1e-4:
                land = rows[i]
                break
        dist = _hdist(thrower, land)
        if not signed:
            return dist
        facing = 1.0 if (_ev(run, 'facing_x') or 1.0) >= 0 else -1.0
        return math.copysign(dist, (land[X] - thrower[X]) * facing)
    return m


# ------------------------------------------------------------------- table
METRICS: dict[str, tuple[str, Metric]] = {
    'gravity': ('fall', gravity),
    'stand_height': ('idle', stand_height),
    'bomb_diameter': ('bomb_rest', bomb_diameter),
    'walk_speed': ('walk', top_speed('release')),
    'walk_t90': ('walk', time_to_90('release')),
    'walk_slide': ('walk', slide_after_release),
    'run_speed': ('run', top_speed('release')),
    'run_t90': ('run', time_to_90('release')),
    'run_slide': ('run', slide_after_release),
    'reverse_overshoot': ('run_reverse', reverse_overshoot),
    'reverse_t90': ('run_reverse', reverse_time),
    'turn90_overshoot': ('run_turn90', turn90_overshoot),
    'turn90_t90': ('run_turn90', turn90_time),
    'jump_height': ('jump', jump_height),
    'jump_airtime': ('jump', jump_airtime),
    'run_jump_height': ('run_jump', jump_height),
    'run_jump_airtime': ('run_jump', jump_airtime),
    'run_jump_distance': ('run_jump', jump_distance),
    'air_control_distance': ('air_control', jump_distance),
    'drop_recover': ('drop_run', drop_recover),
    'carry_run_speed': ('carry_run', carry_speed),
    'grab_awake': ('grab_awake', event_value('grabbed')),
    'grab_reach': ('grab_reach', event_value('reach')),
    'spawn_protect_damage': ('spawn_protect', spawn_damage),
    'fall_damage': ('fall_damage', fall_damage),
}
for _v in (8, 14):
    METRICS[f'impact_{_v}_damage'] = (f'impact_{_v}', damage_after('impact', 1.5))
    METRICS[f'impact_{_v}_ko'] = (f'impact_{_v}', knocked('impact', 1.5))
for _p in ('stand', 'walk', 'run'):
    _sc = f'punch_{_p}'
    METRICS[f'{_sc}_speed'] = (_sc, event_value('punch_speed'))
    METRICS[f'{_sc}_damage'] = (_sc, damage_after('punch', 0.6))
    METRICS[f'{_sc}_ko'] = (_sc, knocked('punch'))
    METRICS[f'{_sc}_ko_time'] = (_sc, knock_time('punch'))
    METRICS[f'{_sc}_launch_h'] = (_sc, launch('punch', 'h'))
BOMB_TYPES = ('ice', 'sticky', 'impact', 'mine')
CHAIN_COUNT = 10


def chain_total(run: Run) -> float | None:
    """Seconds from the first blast to the last bomb of the row going off."""
    t0 = _ev(run, 'blast')
    ends = [rows[-1][0] for i in range(CHAIN_COUNT) if (rows := _s(run, f'k{i}'))]
    return round(max(ends) - t0, 4) if t0 is not None and len(ends) == CHAIN_COUNT else None


def chain_links(run: Run) -> float | None:
    """Bombs of the row that went off within 2.5 s (the rest waited for their fuse)."""
    t0 = _ev(run, 'blast')
    if t0 is None:
        return None
    return float(sum(1 for i in range(CHAIN_COUNT)
                     if (rows := _s(run, f'k{i}')) and rows[-1][0] - t0 <= 2.5))


METRICS['chain_10_total'] = ('chain_10', chain_total)
METRICS['chain_10_links'] = ('chain_10', chain_links)
for _f in BLAST_FRACTIONS:
    for _t in BOMB_TYPES:
        _sc = f'bt_{_t}_{_f:02d}'
        METRICS[f'{_sc}_distance'] = (_sc, event_value('blast_distance'))
        METRICS[f'{_sc}_damage'] = (_sc, damage_after('blast', 0.15))
        METRICS[f'{_sc}_ko'] = (_sc, knocked('blast'))
        METRICS[f'{_sc}_launch_h'] = (_sc, launch('blast', 'h'))
        METRICS[f'{_sc}_launch_v'] = (_sc, launch('blast', 'v'))
        METRICS[f'{_sc}_flight_h'] = (_sc, flight('blast', 'h'))
        METRICS[f'{_sc}_flight_v'] = (_sc, flight('blast', 'v'))
    _sc = f'blast_{_f:02d}'
    METRICS[f'{_sc}_distance'] = (_sc, event_value('blast_distance'))
    METRICS[f'{_sc}_damage'] = (_sc, damage_after('blast', 0.15))
    METRICS[f'{_sc}_total_damage'] = (_sc, damage_after('blast', 99.0))
    METRICS[f'{_sc}_ko'] = (_sc, knocked('blast'))
    METRICS[f'{_sc}_ko_time'] = (_sc, knock_time('blast'))
    METRICS[f'{_sc}_launch_h'] = (_sc, launch('blast', 'h'))
    METRICS[f'{_sc}_launch_v'] = (_sc, launch('blast', 'v'))
    METRICS[f'{_sc}_flight_h'] = (_sc, flight('blast', 'h'))
    METRICS[f'{_sc}_flight_v'] = (_sc, flight('blast', 'v'))
for _t in ('stand', 'quick', 'run', 'aim', 'back'):
    _sc = f'throw_{_t}'
    METRICS[f'{_sc}_vh'] = (_sc, throw_speed('h'))
    METRICS[f'{_sc}_vv'] = (_sc, throw_speed('v'))
    METRICS[f'{_sc}_angle'] = (_sc, throw_angle)
    METRICS[f'{_sc}_landing'] = (_sc, throw_landing(_t == 'back'))
METRICS['throw_run_speed'] = ('throw_run', event_value('throw_speed'))


# ---------------------------------------------------------------- M3 (T-398)
# Maps: both sides drop/sweep a 0.12 m sphere over a grid and record the first footing contact.
MAP_KEYS = ('shroom', 'bridgit', 'hockey', 'football', 'crag', 'rampage')
STEP_UP = 0.2  # highest step per 0.25 m cell (about 39°) that still counts as walkable


class _Grid:
    """Standable cells: everything connected to a spawn point without a step over STEP_UP."""

    def __init__(self, ev: dict[str, Any]) -> None:
        self.step = float(ev['scan_step'])
        self.x0, self.z0 = ev['scan_origin']
        self.nx, self.nz = ev['scan_size']
        self.h: list[Optional[float]] = ev['heights']
        self.spawns: dict[str, list[float]] = ev.get('spawns') or {}
        seeds = [v for k, v in self.spawns.items() if k.startswith(('spawn', 'ffa_spawn')) and v]
        ok = [False] * len(self.h)
        stack = [i for i in (self._seed(p) for p in seeds) if i is not None]
        for i in stack:
            ok[i] = True
        while stack:
            i = stack.pop()
            for j in self._nbrs(i):
                hj = self.h[j]
                if not ok[j] and hj is not None and abs(hj - self.h[i]) <= STEP_UP:
                    ok[j] = True
                    stack.append(j)
        # Close single-cell holes (mesh seams where a sphere slipped through) the same way on both
        # sides.
        closed = list(ok)
        for i, v in enumerate(ok):
            if not v and sum(ok[j] for j in self._nbrs(i)) >= 3:
                closed[i] = True
        self.fill = ok  # heights are only read here: a closed hole has no real height
        self.ok = closed
        self.clear = self._clearance()

    def _clearance(self) -> list[float]:
        """Chamfer (3-4) distance from each standable cell centre to the nearest other cell, in m."""
        big = 1e9
        d = [big if v else 0.0 for v in self.ok]
        nx, nz = self.nx, self.nz
        fwd = ((-1, 0, 1.0), (0, -1, 1.0), (-1, -1, 4 / 3), (1, -1, 4 / 3))
        for passes in (fwd, tuple((-a, -b, c) for a, b, c in fwd)):
            rng_z = range(nz) if passes is fwd else range(nz - 1, -1, -1)
            rng_x = list(range(nx)) if passes is fwd else list(range(nx - 1, -1, -1))
            for iz in rng_z:
                for ix in rng_x:
                    i = iz * nx + ix
                    if d[i] == 0.0:
                        continue
                    for dx, dz, w in passes:
                        jx, jz = ix + dx, iz + dz
                        if 0 <= jx < nx and 0 <= jz < nz:
                            cand = d[jz * nx + jx] + w
                            if cand < d[i]:
                                d[i] = cand
                    if not (0 < ix < nx - 1 and 0 < iz < nz - 1):
                        d[i] = min(d[i], 1.0)  # the scan border counts as an edge
        return [max(0.0, (v - 0.5) * self.step) if v < big else 0.0 for v in d]

    def _nbrs(self, i: int) -> list[int]:
        ix, iz = i % self.nx, i // self.nx
        out = []
        if ix > 0:
            out.append(i - 1)
        if ix < self.nx - 1:
            out.append(i + 1)
        if iz > 0:
            out.append(i - self.nx)
        if iz < self.nz - 1:
            out.append(i + self.nx)
        return out

    def cell(self, x: float, z: float) -> Optional[int]:
        ix, iz = round((x - self.x0) / self.step), round((z - self.z0) / self.step)
        return iz * self.nx + ix if 0 <= ix < self.nx and 0 <= iz < self.nz else None

    def xz(self, i: int) -> tuple[float, float]:
        return self.x0 + (i % self.nx) * self.step, self.z0 + (i // self.nx) * self.step

    def _seed(self, p: list[float]) -> Optional[int]:
        """Highest surface within 1 m of the spawn's x/z that is not above the spawn point itself
        (spawn heights differ between games; a goal net roof beside a spawn is not the floor)."""
        best, best_h = None, -1e9
        r = int(1.0 / self.step)
        c = self.cell(p[0], p[2])
        if c is None:
            return None
        cx, cz = c % self.nx, c // self.nx
        for dz in range(-r, r + 1):
            for dx in range(-r, r + 1):
                ix, iz = cx + dx, cz + dz
                if 0 <= ix < self.nx and 0 <= iz < self.nz:
                    hv = self.h[iz * self.nx + ix]
                    if hv is not None and best_h < hv <= p[1] + 0.5 and dx * dx + dz * dz <= r * r:
                        best, best_h = iz * self.nx + ix, hv
        return best

    def standable(self, x: float, z: float) -> bool:
        c = self.cell(x, z)
        return c is not None and self.ok[c]

    def edge_distance(self, x: float, z: float) -> Optional[float]:
        """Distance from the cell at (x, z) to the nearest non-standable cell, minus half a cell."""
        c = self.cell(x, z)
        return self.clear[c] if c is not None and self.ok[c] else (0.0 if c is not None else None)

    def nearest_ok(self, x: float, z: float) -> Optional[int]:
        cells = [i for i, v in enumerate(self.ok) if v]
        if not cells:
            return None
        return min(cells, key=lambda i: (self.xz(i)[0] - x) ** 2 + (self.xz(i)[1] - z) ** 2)

    def widest_path(self, a: int, b: int) -> Optional[float]:
        """Largest clearance c such that a walk from a to b never comes closer than c to an edge."""
        import heapq
        best = [-1.0] * len(self.ok)
        best[a] = self.clear[a]
        heap = [(-best[a], a)]
        while heap:
            neg, i = heapq.heappop(heap)
            if i == b:
                return -neg
            if -neg < best[i]:
                continue
            for j in self._nbrs(i):
                if self.ok[j]:
                    cand = min(-neg, self.clear[j])
                    if cand > best[j]:
                        best[j] = cand
                        heapq.heappush(heap, (-cand, j))
        return None

    def team_spawns(self) -> Optional[tuple[list[float], list[float]]]:
        a, b = self.spawns.get('spawn1'), self.spawns.get('spawn2')
        return (a, b) if a and b else None


_GRIDS: dict[int, tuple[Run, _Grid]] = {}


def _grid(run: Run) -> _Grid:
    # The run is kept next to its grid so its id cannot be reused by a later run (a freed run's
    # id would otherwise hand back another map's grid).
    key = id(run)
    if key not in _GRIDS or _GRIDS[key][0] is not run:
        _GRIDS[key] = (run, _Grid(run['events']))
    return _GRIDS[key][1]


def map_area(run: Run) -> float:
    g = _grid(run)
    return sum(g.ok) * g.step * g.step


def map_span(axis: int) -> Metric:
    def m(run: Run) -> Optional[float]:
        g = _grid(run)
        vals = [g.xz(i)[axis] for i, v in enumerate(g.ok) if v]
        return max(vals) - min(vals) + g.step if vals else None
    return m


def map_height_range(run: Run) -> Optional[float]:
    g = _grid(run)
    hs = sorted(g.h[i] for i, v in enumerate(g.fill) if v and g.h[i] is not None)
    if len(hs) < 10:
        return None
    return hs[int(0.98 * (len(hs) - 1))] - hs[int(0.02 * (len(hs) - 1))]


def map_spawn_gap(run: Run) -> Optional[float]:
    pair = _grid(run).team_spawns()
    return math.hypot(pair[0][0] - pair[1][0], pair[0][2] - pair[1][2]) if pair else None


def map_spawn_edge(run: Run) -> Optional[float]:
    g = _grid(run)
    pair = g.team_spawns()
    if not pair:
        return None
    d = [g.edge_distance(p[0], p[2]) for p in pair]
    return statistics.mean(d) if None not in d else None


def map_center_edge(run: Run) -> Optional[float]:
    """From the midpoint between the team spawns (or the nearest standable cell) to an edge."""
    g = _grid(run)
    pair = g.team_spawns()
    if not pair:
        return None
    c = g.nearest_ok(0.5 * (pair[0][0] + pair[1][0]), 0.5 * (pair[0][2] + pair[1][2]))
    return g.clear[c] if c is not None else None


def map_narrowest(run: Run) -> Optional[float]:
    """Narrowest passage on the widest walk between the team spawns: twice its edge clearance plus
    one cell (a 1.5 m bridge reads about 1.5)."""
    g = _grid(run)
    pair = g.team_spawns()
    if not pair:
        return None
    a, b = g.nearest_ok(pair[0][0], pair[0][2]), g.nearest_ok(pair[1][0], pair[1][2])
    if a is None or b is None:
        return None
    width = g.widest_path(a, b)
    return None if width is None else 2.0 * width + g.step


def map_box(key: str, idx: int) -> Metric:
    def m(run: Run) -> Optional[float]:
        box = _ev(run, key)
        return float(box[idx]) if box else None
    return m


def map_count(prefix: str) -> Metric:
    def m(run: Run) -> Optional[float]:
        return float(sum(1 for k in (_ev(run, 'spawns') or {}) if k.startswith(prefix)))
    return m


def goal_size(idx: int) -> Metric:
    def m(run: Run) -> Optional[float]:
        goals = _ev(run, 'goals') or []
        return statistics.mean(g[idx] for g in goals) if len(goals) == 2 else None
    return m


def goal_gap(run: Run) -> Optional[float]:
    goals = _ev(run, 'goals') or []
    if len(goals) != 2:
        return None
    return math.hypot(goals[0][0] - goals[1][0], goals[0][2] - goals[1][2])


for _m in MAP_KEYS:
    _sc = f'scan_{_m}'
    METRICS[f'map_{_m}_area'] = (_sc, map_area)
    METRICS[f'map_{_m}_span_x'] = (_sc, map_span(0))
    METRICS[f'map_{_m}_span_z'] = (_sc, map_span(1))
    METRICS[f'map_{_m}_height'] = (_sc, map_height_range)
    METRICS[f'map_{_m}_narrowest'] = (_sc, map_narrowest)
    METRICS[f'map_{_m}_spawn_gap'] = (_sc, map_spawn_gap)
    METRICS[f'map_{_m}_spawn_edge'] = (_sc, map_spawn_edge)
    METRICS[f'map_{_m}_center_edge'] = (_sc, map_center_edge)
    METRICS[f'map_{_m}_focus_x'] = (_sc, map_box('aoi', 3))
    METRICS[f'map_{_m}_focus_z'] = (_sc, map_box('aoi', 5))
    METRICS[f'map_{_m}_bounds_x'] = (_sc, map_box('bounds', 3))
    METRICS[f'map_{_m}_bounds_z'] = (_sc, map_box('bounds', 5))
    METRICS[f'map_{_m}_items'] = (_sc, map_count('powerup_spawn'))
for _m in ('hockey', 'football'):
    METRICS[f'map_{_m}_goal_x'] = (f'scan_{_m}', goal_size(3))
    METRICS[f'map_{_m}_goal_z'] = (f'scan_{_m}', goal_size(5))
    METRICS[f'map_{_m}_goal_gap'] = (f'scan_{_m}', goal_gap)
METRICS['hockey_run_speed'] = ('hockey_run', top_speed('release'))
METRICS['hockey_run_slide'] = ('hockey_run', slide_after_release)

# Bots: BOT_COUNT bots of one kind against a dummy that never moves (PLAN.md §7).
BOT_KINDS = ('brawler', 'bomber', 'charger', 'sticky', 'impact', 'explodey', 'heavy')
BOT_COUNT = 4
BOT_THROWERS = ('bomber', 'sticky', 'impact')


def _fight_s(run: Run) -> Optional[float]:
    start, end = _ev(run, 'start'), _ev(run, 'end')
    return end - start if start is not None and end is not None and end > start else None


def bot_kill_time(run: Run) -> Optional[float]:
    """Seconds until the dummy dies; runs that hit the 40 s limit count as the limit."""
    return _fight_s(run)


def bot_rate(key: str) -> Metric:
    def m(run: Run) -> Optional[float]:
        dur = _fight_s(run)
        return len(_ev(run, key) or []) / BOT_COUNT / dur * 60.0 if dur else None
    return m


def bot_hit_rate(key: str, kinds: tuple[str, ...]) -> Metric:
    def m(run: Run) -> Optional[float]:
        tries = len(_ev(run, key) or [])
        if tries == 0:
            return None
        hits = sum(1 for h in (_ev(run, 'hits') or []) if h[1] in kinds)
        return min(1.0, hits / tries)
    return m


def bot_distance(run: Run) -> Optional[float]:
    start, end = _ev(run, 'start'), _ev(run, 'end')
    target = _s(run, 'b')
    if start is None or end is None or not target:
        return None
    dists = []
    for i in range(BOT_COUNT):
        for r in _window(_s(run, f'a{i}'), start, end):
            t = _at(target, r[T])
            if t is not None:
                dists.append(math.hypot(r[X] - t[X], r[Z] - t[Z]))
    return statistics.mean(dists) if dists else None


def bot_fraction(key: str) -> Metric:
    def m(run: Run) -> Optional[float]:
        v = _ev(run, key)
        return float(v) / BOT_COUNT if v is not None else None
    return m


def bot_param(kind: str, key: str) -> Metric:
    def m(run: Run) -> Optional[float]:
        v = ((_ev(run, 'params') or {}).get(kind) or {}).get(key)
        return float(v) if v is not None else None
    return m


BOT_PARAMS = ('punch', 'throw', 'throw_min', 'throw_max', 'throw_rate', 'bombs', 'runs')
for _k in BOT_KINDS:
    _sc = f'bots_{_k}'
    METRICS[f'bot_{_k}_kill_time'] = (_sc, bot_kill_time)
    METRICS[f'bot_{_k}_killed'] = (_sc, event_value('killed'))
    METRICS[f'bot_{_k}_punch_rate'] = (_sc, bot_rate('punches'))
    METRICS[f'bot_{_k}_punch_hit'] = (_sc, bot_hit_rate('punches', ('punch',)))
    METRICS[f'bot_{_k}_distance'] = (_sc, bot_distance)
    METRICS[f'bot_{_k}_fell'] = (_sc, bot_fraction('bots_fell'))
    if _k in BOT_THROWERS:
        METRICS[f'bot_{_k}_bomb_rate'] = (_sc, bot_rate('bombs'))
        METRICS[f'bot_{_k}_bomb_hit'] = (_sc, bot_hit_rate('bombs', ('explosion', 'impact')))
    for _p in BOT_PARAMS:
        if _p.startswith('throw') or _p == 'bombs':
            if _k not in BOT_THROWERS:
                continue
        METRICS[f'bot_{_k}_p_{_p}'] = ('bot_params', bot_param(_k, _p))


# ------------------------------------------------------------------ M4 (T-498): mode rules
def rule_value(key: str) -> Metric:
    def m(run: Run) -> Optional[float]:
        v = (_ev(run, 'rules') or {}).get(key)
        return float(v) if v is not None else None
    return m


RULE_KEYS: dict[str, tuple[str, str, str]] = {
    # key: (plan task, label, unit)
    'respawn_1': ('T-401', '隊伍 1 人：重生秒數', 's'), 'respawn_2': ('T-401', '隊伍 2 人：重生秒數', 's'),
    'respawn_3': ('T-401', '隊伍 3 人：重生秒數', 's'), 'respawn_4': ('T-401', '隊伍 4+ 人：重生秒數', 's'),
    'dm_kills_per_player': ('T-402', '死鬥：每人擊殺數', '殺'), 'dm_time_limit': ('T-402', '死鬥：時限（0 無）', 's'),
    'dm_allow_negative': ('T-402', '死鬥：允許負分', '0/1'), 'dm_suicide_delta': ('T-402', '混戰自殺分數變化', '分'),
    'dm_suicide_floor': ('T-402', '混戰自殺扣分下限', '分'), 'elim_lives': ('T-402', '淘汰：每人命數', '命'),
    'elim_time_limit': ('T-402', '淘汰：時限（0 無）', 's'), 'elim_solo': ('T-402', '團隊淘汰：單人上場', '0/1'),
    'elim_balance': ('T-402', '團隊淘汰：平衡總命數', '0/1'),
    'ctf_score': ('T-403', '搶旗：勝利分數', '分'), 'ctf_idle_return': ('T-403', '搶旗：閒置歸位', 's'),
    'ctf_touch_return': ('T-403', '搶旗：碰觸歸位', 's'), 'ctf_time_limit': ('T-403', '搶旗：時限（0 無）', 's'),
    'ka_hold': ('T-403', 'Keep Away：累積秒數', 's'), 'ka_flag_reset': ('T-403', 'Keep Away：旗子無人重置', 's'),
    'koth_hold': ('T-404', '山丘：累積秒數', 's'), 'meteor_interval': ('T-404', '流星雨：起始間隔', 's'),
    'meteor_factor': ('T-404', '流星雨：間隔倍率', '×'), 'meteor_period': ('T-404', '流星雨：加速週期（1–2 人）', 's'),
    'meteor_period_crowd': ('T-404', '流星雨：加速週期（3+ 人）', 's'),
    'football_score': ('T-405', '足球：勝利分數', '分'), 'football_touchdown': ('T-405', '足球：達陣分', '分'),
    'hockey_score': ('T-405', '冰球：勝利分數', '分'), 'hockey_goal': ('T-405', '冰球：進球分', '分'),
    'runaround_lives': ('T-406', 'Runaround：防線命數', '命'),
}
COOP_PRESETS = {'onslaught_rookie': 'Onslaught Rookie', 'onslaught_pro': 'Onslaught Pro',
                'onslaught_uber': 'Onslaught Uber', 'runaround_rookie': 'Runaround Rookie',
                'runaround_pro': 'Runaround Pro', 'runaround_uber': 'Runaround Uber'}
for _p, _zh in COOP_PRESETS.items():
    for _n in range(1, 5):
        RULE_KEYS[f'coop_{_p}_p{_n}_bots'] = ('T-406', f'{_zh}：{_n} 人全 6 波兵數', '隻')
    for _w in range(1, 7):
        RULE_KEYS[f'coop_{_p}_w{_w}_bots'] = ('T-406', f'{_zh}：4 人第 {_w} 波兵數', '隻')
        RULE_KEYS[f'coop_{_p}_w{_w}_points'] = ('T-406', f'{_zh}：4 人第 {_w} 波分值合計（兵種）', '分')
for _key in RULE_KEYS:
    METRICS[f'rule_{_key}'] = ('mode_rules', rule_value(_key))


# ------------------------------------------------------------------ M6 (T-698): camera, juice, effects, sound
def av_value(key: str) -> Metric:
    def m(run: Run) -> Optional[float]:
        v = (_ev(run, 'av') or {}).get(key)
        return float(v) if v is not None else None
    return m


# key: (plan task, label, unit, class, tolerance %, tolerance abs)
AV_KEYS: dict[str, tuple[str, str, str, str, float, float]] = {
    'fov_x': ('T-601', '鏡頭基礎水平視角', '°', 'A', 0.0, 0.01),
    'fov_y': ('T-601', '鏡頭基礎垂直視角', '°', 'A', 0.0, 0.01),
    'zoom_ratio': ('T-601', '鏡頭外擴比內收快幾倍', '×', 'B', 0.15, 0.0),
    'zoom_out_half_s': ('T-601', '鏡頭外擴半衰期', 's', 'C', 0.0, 0.0),
    'zoom_in_half_s': ('T-601', '鏡頭內收半衰期', 's', 'C', 0.0, 0.0),
    'screen_height_1': ('T-601', '1 人時角色佔畫面高度（1280×720）', '%', 'info', 0.0, 0.0),
    'screen_height_2': ('T-601', '2 人時角色佔畫面高度', '%', 'info', 0.0, 0.0),
    'screen_height_4': ('T-601', '4 人分散時角色佔畫面高度', '%', 'info', 0.0, 0.0),
    'screen_height_8': ('T-601', '8 人分散時角色佔畫面高度', '%', 'info', 0.0, 0.0),
    'epic_speed': ('T-602', 'Epic 遊戲速度', '×', 'A', 0.0, 0.001),
    'epic_pitch': ('T-602', 'Epic 聲音音高', '×', 'A', 0.0, 0.001),
    'epic_music_pitch': ('T-605', 'Epic 時配樂的實際音高', '×', 'A', 0.0, 0.001),
    'epic_announcer_pitch': ('T-605', 'Epic 時播報員的實際音高', '×', 'A', 0.0, 0.001),
    'shake_normal': ('T-602', '普通爆炸震動強度', '', 'A', 0.0, 0.001),
    'shake_tnt': ('T-602', 'TNT 爆炸震動強度', '', 'A', 0.0, 0.001),
    'hitstop_s': ('T-602', '命中停頓（原版沒有，D 類可關閉）', 's', 'A', 0.0, 0.001),
    'blast_brightest_s': ('T-603', '爆炸最亮的時間點（scl 0.75）', 's', 'B', 0.15, 1.0 / 60.0),
    'blast_flash_end_s': ('T-603', '爆炸火光持續時間（scl 0.75）', 's', 'B', 0.15, 1.0 / 60.0),
    'blast_smoke_end_s': ('T-603', '爆炸煙團散去時間', 's', 'B', 0.15, 1.0 / 60.0),
    'blast_flash_radius': ('T-603', '火光最大範圍／爆炸半徑', '×', 'B', 0.15, 0.0),
    'blast_spark_delay_s': ('T-603', '火花噴出延遲', 's', 'B', 0.15, 1.0 / 60.0),
    'blast_tnt_light_radius': ('T-603', 'TNT 火光範圍倍率', '×', 'A', 0.0, 0.01),
    'blast_tnt_scl': ('T-603', 'TNT 火光時間倍率', '×', 'A', 0.0, 0.01),
    'punch_sound_normal_share': ('T-604', '中拳音效門檻（佔滿血）', '', 'A', 0.0, 0.001),
    'punch_sound_strong_share': ('T-604', '重拳音效門檻（佔滿血）', '', 'A', 0.0, 0.001),
    'vol_punch_to_blast': ('T-604', '拳擊音量／爆炸音量', '×', 'A', 0.0, 0.01),
    'vol_weak_to_strong': ('T-604', '輕拳音量／重拳音量', '×', 'A', 0.0, 0.01),
    'hit_sound_frames': ('T-604', '命中到出聲', '幀', 'A', 0.0, 1.0),
}
for _key in AV_KEYS:
    METRICS[f'av_{_key}'] = ('av_rules', av_value(_key))


def load(paths: Iterable[str]) -> dict[str, Any]:
    runs: list[Run] = []
    meta: dict[str, Any] = {}
    for path in paths:
        with open(path, encoding='utf-8') as f:
            data = json.load(f)
        runs.extend(data['runs'])
        meta = {k: v for k, v in data.items() if k != 'runs'}
    meta['runs'] = runs
    return meta


def evaluate(runs: list[Run]) -> dict[str, dict[str, Any]]:
    """Median and spread of every metric over all repetitions."""
    by_sc: dict[str, list[Run]] = {}
    for run in runs:
        by_sc.setdefault(run['scenario'], []).append(run)
    out: dict[str, dict[str, Any]] = {}
    for mid, (sc, fn) in METRICS.items():
        vals: list[float] = []
        for run in by_sc.get(sc, []):
            if run['events'].get('error'):
                continue
            try:
                v = fn(run)
            except (ValueError, ZeroDivisionError, TypeError, KeyError):
                v = None
            if v is not None and math.isfinite(v):
                vals.append(float(v))
        if vals:
            out[mid] = {
                'median': round(statistics.median(vals), 4),
                'min': round(min(vals), 4), 'max': round(max(vals), 4),
                'n': len(vals)}
        else:
            out[mid] = {'median': None, 'min': None, 'max': None,
                        'n': 0, 'runs': len(by_sc.get(sc, []))}
    return out


if __name__ == '__main__':
    import sys
    res = evaluate(load(sys.argv[1:])['runs'])
    for k, v in res.items():
        print(f"{k:32s} {v['median']!s:>10} [{v['min']}, {v['max']}] n={v['n']}")
