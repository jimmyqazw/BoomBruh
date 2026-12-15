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
