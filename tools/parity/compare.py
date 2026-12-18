#!/usr/bin/env python3
"""Parity comparison (T-200): original BombSquad vs this project.

Build or refresh the baseline from probe traces (keeps po_target / waived)::

    python3 tools/parity/compare.py --build-baseline bs_0.json bs_1.json ...

Compare a project audit run with the baseline (exit 1 on any FAIL)::

    python3 tools/parity/compare.py --project project.json [--markdown]

Judging (docs/parity/PLAN.md §1): A = rule value, B = result within the
tolerance, C = feel (PO), M = measure-only item from §5, info = context only.
The target is ``po_target`` when the PO set one, otherwise the original value.
Items changed by the PO in the feel lab (config/po_feel.json) report PO_TUNED, never FAIL.
"""

from __future__ import annotations

import argparse
import datetime
import json
import os
import sys
from typing import Any, Optional

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import metrics  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BASELINE = os.path.join(ROOT, 'tests', 'parity', 'baseline.json')
PO_FEEL = os.path.join(ROOT, 'config', 'po_feel.json')
# Feel-lab slider -> prefixes of the measurements it changes. A difference on these items is the
# PO's choice (config/po_feel.json), so it reports PO_TUNED instead of FAIL.
_BLASTS = ('blast_', 'bt_', 'chain_')
PO_AFFECTS: dict[str, tuple[str, ...]] = {
    'walk_speed': ('walk_', 'carry_run', 'punch_walk', 'drop_recover'),
    'walk_acceleration': ('walk_', 'carry_run', 'punch_walk', 'drop_recover', 'air_control'),
    'run_speed': ('run_', 'reverse_', 'turn90_', 'punch_run', 'throw_run', 'drop_recover'),
    'run_acceleration': ('run_', 'reverse_', 'turn90_', 'punch_run', 'throw_run', 'drop_recover'),
    'turn_rate': ('reverse_', 'turn90_'),
    'grab_radius': ('grab_',),
    'brake_acceleration': ('walk_slide', 'run_slide'),
    'turn_damping': (),  # facing only since T-298; sharp turns follow turn_rate
    'gravity': ('gravity', 'jump_', 'run_jump', 'air_control', 'throw_', 'drop_recover', 'fall_',
                *_BLASTS),
    'jump_height': ('jump_', 'run_jump', 'air_control'),
    'air_control_ratio': ('air_control', 'run_jump'),
    'throw_speed': ('throw_',),
    'bomb_throw_elevation': ('throw_',),
    'throw_velocity_inherit_ratio': ('throw_',),
    'explosion_impulse': _BLASTS, 'upward_lift': _BLASTS, 'damage': _BLASTS, 'explosion_radius': _BLASTS,
    'knockout_damage_percent': (*_BLASTS, 'punch_'),
    'max_knockout_seconds': (*_BLASTS, 'punch_'),
    'punch_run_impulse': ('punch_',), 'punch_run_damage': ('punch_',), 'punch_damage': ('punch_',),
    'ice_traction': ('hockey_run',), 'ice_drive': ('hockey_run',),
}
STEP = 1.0 / 60.0
PCT = 'pp'  # percentage points of max health

# id -> (plan item, label, unit, class, tol_pct, tol_abs, source reference)
Catalog = "dict[str, tuple[str, str, str, str, float, float, str]]"
CATALOG: Catalog = {
    'stand_height': ('0', '站立身高（腳底到頭頂）', 'm', 'B', 0.05, 0.0,
                     'tools/bacommon/characterrig.py:37-84'),
    'bomb_diameter': ('0', '標準炸彈直徑', 'm', 'B', 0.05, 0.0, 'PY/actor/bomb.py'),
    'gravity': ('1', '重力', 'm/s²', 'B', 0.05, 0.0, 'CC/dynamics/dynamics.cc'),
}
for _f in metrics.BLAST_FRACTIONS:
    _b = f'blast_{_f:02d}'
    _r = 'CC/dynamics/rigid_body.cc, PY/actor/bomb.py'
    CATALOG.update({
        f'{_b}_distance': ('2', f'炸彈 {_f}% 半徑：實際距離', 'm', 'info', 0.0, 0.0, _r),
        f'{_b}_launch_h': ('2', f'炸彈 {_f}% 半徑：水平擊飛速度', 'm/s', 'B', 0.15, 0.3, _r),
        f'{_b}_launch_v': ('2', f'炸彈 {_f}% 半徑：向上擊飛速度', 'm/s', 'B', 0.15, 0.3, _r),
        f'{_b}_flight_h': ('3', f'炸彈 {_f}% 半徑：飛行水平距離', 'm', 'B', 0.15, 0.1, _r),
        f'{_b}_flight_v': ('3', f'炸彈 {_f}% 半徑：飛行最高點', 'm', 'B', 0.15, 0.1, _r),
        f'{_b}_damage': ('4', f'炸彈 {_f}% 半徑：傷害', PCT, 'B', 0.15, 2.0, _r),
        f'{_b}_total_damage': ('4', f'炸彈 {_f}% 半徑：含落地總傷害', PCT, 'info', 0.0, 0.0, _r),
        f'{_b}_ko': ('5', f'炸彈 {_f}% 半徑：是否倒地', '0/1', 'A', 0.0, 0.5, _r),
        f'{_b}_ko_time': ('8', f'炸彈 {_f}% 半徑：倒地時間', 's', 'B', 0.15, STEP, _r),
    })
for _p, _zh in (('stand', '原地'), ('walk', '走路'), ('run', '全速')):
    _b = f'punch_{_p}'
    _r = 'PY/actor/spaz.py'
    CATALOG.update({
        f'{_b}_speed': ('6', f'{_zh}拳：出拳時速度', 'm/s', 'info', 0.0, 0.0, _r),
        f'{_b}_damage': ('6', f'{_zh}拳：傷害', PCT, 'B', 0.15, 2.0, _r),
        f'{_b}_launch_h': ('6', f'{_zh}拳：對手水平擊退速度', 'm/s', 'B', 0.15, 0.3, _r),
        f'{_b}_ko': ('7', f'{_zh}拳：是否倒地', '0/1', 'A', 0.0, 0.5, _r),
        f'{_b}_ko_time': ('8', f'{_zh}拳：倒地時間', 's', 'B', 0.15, STEP, _r),
    })
for _t, _zh, _item in (('stand', '站立不推方向', '9'), ('aim', '站立推方向', '9'),
                       ('run', '跑步中', '9'), ('quick', '拿起 0.1 秒就丟', '10'),
                       ('back', '按住炸彈鍵改用抓鍵丟', '11')):
    _b = f'throw_{_t}'
    _r = 'CC/node/spaz_node.cc:1610-1660,3425-3510'
    CATALOG.update({
        f'{_b}_vh': (_item, f'{_zh}投擲：水平初速', 'm/s', 'B', 0.15, 0.3, _r),
        f'{_b}_vv': (_item, f'{_zh}投擲：向上初速', 'm/s', 'B', 0.15, 0.3, _r),
        f'{_b}_angle': (_item, f'{_zh}投擲：仰角', '°', 'B', 0.15, 3.0, _r),
        f'{_b}_landing': (_item, f'{_zh}投擲：第一次落地距離'
                          + ('（負值＝往後）' if _t == 'back' else ''), 'm', 'B', 0.15, 0.2, _r),
    })
CATALOG.update({
    'throw_run_speed': ('12', '跑步投擲時角色速度', 'm/s', 'info', 0.0, 0.0,
                        'CC/node/spaz_node.cc:2093-2111'),
    'carry_run_speed': ('12', '持物時按跑的最高速度', 'm/s', 'B', 0.15, 0.1,
                        'CC/node/spaz_node.cc:2093-2111'),
    'spawn_protect_damage': ('13', '出生 0.3 秒時被炸的傷害', PCT, 'A', 0.0, 1.0,
                             'PY/actor/spaz.py:167-180'),
    'grab_awake': ('14', '能否抓起清醒的人', '0/1', 'A', 0.0, 0.5, 'PY/actor/spaz.py:1291'),
    'impact_8_damage': ('15', '8 m/s 炸彈砸頭：傷害', PCT, 'B', 0.15, 2.0, 'PY/actor/spaz.py _hit_self'),
    'impact_8_ko': ('15', '8 m/s 炸彈砸頭：是否倒地', '0/1', 'A', 0.0, 0.5, 'PY/actor/spaz.py _hit_self'),
    'impact_14_damage': ('15', '14 m/s 炸彈砸頭：傷害', PCT, 'B', 0.15, 2.0, 'PY/actor/spaz.py _hit_self'),
    'impact_14_ko': ('15', '14 m/s 炸彈砸頭：是否倒地', '0/1', 'A', 0.0, 0.5, 'PY/actor/spaz.py _hit_self'),
    'fall_damage': ('15', '倒地從 6 m 摔落的傷害', PCT, 'A', 0.0, 1.0, 'CC/node/spaz_node.cc:2440-2462'),
    'walk_speed': ('M', '步行極速', 'm/s', 'B', 0.15, 0.1, 'measured'),
    'walk_t90': ('M', '步行 0→90% 極速時間', 's', 'B', 0.15, STEP, 'measured'),
    'walk_slide': ('M', '步行放手滑行距離', 'm', 'B', 0.15, 0.05, 'measured'),
    'run_speed': ('M', '奔跑 4 秒內最高速度', 'm/s', 'B', 0.15, 0.1, 'measured'),
    'run_t90': ('M', '奔跑 0→90% 最高速度時間', 's', 'B', 0.15, STEP, 'measured'),
    'run_slide': ('M', '奔跑放手滑行距離', 'm', 'B', 0.15, 0.05, 'measured'),
    'reverse_overshoot': ('M', '全速 180° 反向多衝的距離', 'm', 'B', 0.15, 0.05, 'measured'),
    'reverse_t90': ('M', '180° 反向回到 90% 速度的時間', 's', 'B', 0.15, STEP, 'measured'),
    'turn90_overshoot': ('M', '全速 90° 轉向多衝的距離', 'm', 'B', 0.15, 0.05, 'measured'),
    'turn90_t90': ('M', '90° 轉向達到 90% 速度的時間', 's', 'B', 0.15, STEP, 'measured'),
    'jump_height': ('M', '原地跳最高點', 'm', 'B', 0.15, 0.02, 'measured'),
    'jump_airtime': ('M', '原地跳滯空', 's', 'B', 0.15, STEP, 'measured'),
    'run_jump_height': ('M', '跑跳最高點', 'm', 'B', 0.15, 0.02, 'measured'),
    'run_jump_airtime': ('M', '跑跳滯空', 's', 'B', 0.15, STEP, 'measured'),
    'run_jump_distance': ('M', '跑跳水平距離', 'm', 'B', 0.15, 0.05, 'measured'),
    'air_control_distance': ('M', '起跳後才推方向的空中位移', 'm', 'B', 0.15, 0.05, 'measured'),
    'grab_reach': ('M', '抓倒地者的最遠距離（中心距）', 'm', 'B', 0.15, 0.1, 'measured'),
    'drop_recover': ('M', '跑著從 2 m 落地到恢復 2 m/s 的時間', 's', 'B', 0.15, STEP, 'measured'),
})
_ZH_TYPES = {'ice': ('冰凍彈', 'T-202'), 'sticky': ('黏性彈', 'T-203'),
             'impact': ('觸發彈', 'T-204'), 'mine': ('地雷', 'T-204')}
for _f in metrics.BLAST_FRACTIONS:
    for _t, (_zh, _task) in _ZH_TYPES.items():
        _b = f'bt_{_t}_{_f:02d}'
        _r = 'PY/actor/bomb.py'
        CATALOG.update({
            f'{_b}_distance': (_task, f'{_zh} {_f}% 半徑：實際距離', 'm', 'info', 0.0, 0.0, _r),
            f'{_b}_damage': (_task, f'{_zh} {_f}% 半徑：傷害', PCT, 'B', 0.15, 2.0, _r),
            f'{_b}_ko': (_task, f'{_zh} {_f}% 半徑：是否倒地', '0/1', 'A', 0.0, 0.5, _r),
            f'{_b}_launch_h': (_task, f'{_zh} {_f}% 半徑：水平擊飛速度', 'm/s', 'B', 0.15, 0.3, _r),
            f'{_b}_launch_v': (_task, f'{_zh} {_f}% 半徑：向上擊飛速度', 'm/s', 'B', 0.15, 0.3, _r),
            f'{_b}_flight_h': (_task, f'{_zh} {_f}% 半徑：飛行水平距離', 'm', 'B', 0.15, 0.1, _r),
            f'{_b}_flight_v': (_task, f'{_zh} {_f}% 半徑：飛行最高點', 'm', 'B', 0.15, 0.1, _r),
        })
CATALOG.update({
    'chain_10_total': ('T-206', '10 顆間隔 1.5 m 的連鎖總時間', 's', 'B', 0.15, 0.05, 'PY/actor/bomb.py'),
    'chain_10_links': ('T-206', '2.5 秒內被連鎖引爆的顆數', '顆', 'B', 0.0, 1.0, 'PY/actor/bomb.py'),
})

# ------------------------------------------------------------------ M3 (T-398, PLAN.md §7)
_MAPS = {'shroom': ('Doom Shroom', 'T-304'), 'bridgit': ('Bridgit', 'T-304'),
         'hockey': ('Hockey', 'T-305'), 'football': ('Football', 'T-305'),
         'crag': ('Crag Castle', 'T-306'), 'rampage': ('Rampage', 'T-306')}
CELL = 0.25  # map scan grid step on both sides: one cell of slack
for _m, (_zh, _task) in _MAPS.items():
    _r = f'PY/mapdata/{_m}.py + bs_probe scan'
    CATALOG.update({
        f'map_{_m}_area': (_task, f'{_zh}：可站面積', 'm²', 'B', 0.15, 0.0, _r),
        f'map_{_m}_span_x': (_task, f'{_zh}：可站範圍 X', 'm', 'B', 0.15, CELL, _r),
        f'map_{_m}_span_z': (_task, f'{_zh}：可站範圍 Z', 'm', 'B', 0.15, CELL, _r),
        f'map_{_m}_height': (_task, f'{_zh}：高低差（2–98%）', 'm', 'B', 0.15, CELL, _r),
        f'map_{_m}_narrowest': (_task, f'{_zh}：兩隊出生點間最窄通道', 'm', 'B', 0.15, CELL, _r),
        f'map_{_m}_spawn_gap': (_task, f'{_zh}：兩隊出生點間距', 'm', 'B', 0.15, CELL, _r),
        f'map_{_m}_spawn_edge': (_task, f'{_zh}：出生點到最近邊緣', 'm', 'B', 0.15, CELL, _r),
        f'map_{_m}_center_edge': (_task, f'{_zh}：場中央到最近邊緣', 'm', 'B', 0.15, CELL, _r),
        f'map_{_m}_focus_x': (_task, f'{_zh}：鏡頭範圍 X', 'm', 'A', 0.01, 0.0, _r),
        f'map_{_m}_focus_z': (_task, f'{_zh}：鏡頭範圍 Z', 'm', 'A', 0.01, 0.0, _r),
        f'map_{_m}_bounds_x': (_task, f'{_zh}：場外範圍 X', 'm', 'A', 0.01, 0.0, _r),
        f'map_{_m}_bounds_z': (_task, f'{_zh}：場外範圍 Z', 'm', 'A', 0.01, 0.0, _r),
        f'map_{_m}_items': (_task, f'{_zh}：道具點數', '個', 'A', 0.0, 0.0, _r),
    })
for _m in ('hockey', 'football'):
    _zh, _task = _MAPS[_m]
    _r = f'PY/mapdata/{_m}.py'
    CATALOG.update({
        f'map_{_m}_goal_x': (_task, f'{_zh}：球門區 X 厚', 'm', 'A', 0.05, 0.0, _r),
        f'map_{_m}_goal_z': (_task, f'{_zh}：球門區 Z 寬', 'm', 'A', 0.05, 0.0, _r),
        f'map_{_m}_goal_gap': (_task, f'{_zh}：兩球門區距離', 'm', 'B', 0.15, CELL, _r),
    })
CATALOG.update({
    'hockey_run_speed': ('T-305', 'Hockey 冰面跑 2.5 秒的速度', 'm/s', 'B', 0.15, 0.1, 'measured'),
    'hockey_run_slide': ('T-305', 'Hockey 冰面放手後滑行距離', 'm', 'B', 0.15, 0.1, 'measured'),
})
_BOTS = {'brawler': ('拳擊手', 'T-302'), 'bomber': ('炸彈兵', 'T-302'), 'charger': ('衝鋒兵', 'T-302'),
         'sticky': ('黏性彈兵', 'T-303'), 'impact': ('觸發彈兵', 'T-303'),
         'explodey': ('自爆兵', 'T-303'), 'heavy': ('重裝兵', 'T-303')}
_BOT_PARAM_ZH = {'punch': ('出拳機率', ''), 'throw': ('投擲機率', ''), 'throw_min': ('投擲最近距離', 'm'),
                 'throw_max': ('投擲最遠距離', 'm'), 'throw_rate': ('投擲倍率', ''),
                 'bombs': ('炸彈數', '顆'), 'runs': ('會跑（0/1）', '0/1')}
for _k, (_zh, _task) in _BOTS.items():
    _r = 'PY/actor/spazbot.py'
    _pre = f'{_zh}×4 對站立木樁'
    CATALOG.update({
        f'bot_{_k}_kill_time': (_task, f'{_pre}：擊殺秒數', 's', 'B', 0.15, 1.0, _r),
        f'bot_{_k}_killed': (_task, f'{_pre}：40 秒內擊殺（0/1）', '0/1', 'B', 0.0, 0.0, _r),
        f'bot_{_k}_punch_rate': (_task, f'{_pre}：每隻每分鐘出拳', '次', 'B', 0.15, 3.0, _r),
        f'bot_{_k}_punch_hit': (_task, f'{_pre}：出拳命中率', '', 'B', 0.15, 0.1, _r),
        f'bot_{_k}_distance': (_task, f'{_pre}：與木樁平均距離', 'm', 'B', 0.15, 0.5, _r),
        f'bot_{_k}_fell': (_task, f'{_pre}：自己掉下去的比例', '', 'B', 0.0, 0.0, _r),
    })
    if _k in metrics.BOT_THROWERS:
        CATALOG.update({
            f'bot_{_k}_bomb_rate': (_task, f'{_pre}：每隻每分鐘丟彈', '顆', 'B', 0.15, 3.0, _r),
            f'bot_{_k}_bomb_hit': (_task, f'{_pre}：炸彈命中率', '', 'B', 0.15, 0.1, _r),
        })
    for _p, (_pzh, _unit) in _BOT_PARAM_ZH.items():
        if f'bot_{_k}_p_{_p}' in metrics.METRICS:
            CATALOG[f'bot_{_k}_p_{_p}'] = (_task, f'{_zh}：{_pzh}', _unit, 'A', 0.0, 0.001, _r)
# ------------------------------------------------------------------ M4 (T-498, PLAN.md §8)
for _key, (_task, _label, _unit) in metrics.RULE_KEYS.items():
    _r = 'PY/game/*.py, PY/bascenev1/_gameactivity.py (tools/parity/rules.py)'
    CATALOG[f'rule_{_key}'] = (_task, _label, _unit, 'A', 0.0, 0.001, _r)
# ------------------------------------------------------------------ M6 (T-698, PLAN.md §10)
for _key, (_task, _label, _unit, _cls, _pct, _abs) in metrics.AV_KEYS.items():
    _r = 'CC game_camera.cc / globals_node.cc, PY/actor/bomb.py, spaz.py (tools/parity/rules.py original_av)'
    CATALOG[f'av_{_key}'] = (_task, _label, _unit, _cls, _pct, _abs, _r)
CLASS_ORDER = {'A': 0, 'B': 1, 'C': 2, 'M': 3, 'info': 4}
MILESTONES = (('T-6', 'M6'), ('T-4', 'M4'), ('T-3', 'M3'), ('T-2', 'M2'))


def _milestone(plan: str) -> str:
    return next((m for prefix, m in MILESTONES if plan.startswith(prefix)), 'M1')


def _load_json(path: str) -> dict[str, Any]:
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def build_baseline(paths: list[str], out: str) -> dict[str, Any]:
    data = metrics.load(paths)
    results = metrics.evaluate(data['runs'])
    old: dict[str, Any] = {}
    if os.path.exists(out):
        old = {i['id']: i for i in _load_json(out).get('items', [])}
    version = f"BombSquad {data.get('version')} build {data.get('build')}"
    items = []
    for mid, (plan, label, unit, cls, tol_pct, tol_abs, ref) in CATALOG.items():
        r = results.get(mid, {})
        prev = old.get(mid, {})
        item = {
            'id': mid, 'milestone': _milestone(plan),
            'plan_item': plan, 'label': label,
            'original': r.get('median'), 'unit': unit, 'class': cls,
            'tolerance_pct': tol_pct, 'tolerance_abs': round(tol_abs, 4),
            'source': (f'BombSquad {data.get("version")} source (tools/parity/rules.py)'
                       if data.get('source') == 'bombsquad-source'
                       else f'bs_probe {version} headless, median of {r.get("n", 0)}'),
            'source_ref': ref, 'spread': [r.get('min'), r.get('max')], 'n': r.get('n', 0),
            'po_target': prev.get('po_target'), 'po_confirmed': prev.get('po_confirmed'),
            'waived': prev.get('waived'),
        }
        # Traces given for new items only: earlier items keep their measured values (T-398).
        if not r.get('n') and prev.get('original') is not None:
            for key in ('original', 'source', 'spread', 'n'):
                item[key] = prev[key]
        items.append(item)
    baseline = {
        'format': 1, 'plan': 'docs/parity/PLAN.md',
        'measured_on': datetime.date.today().isoformat(),
        'original_version': version, 'items': items,
    }
    with open(out, 'w', encoding='utf-8') as f:
        json.dump(baseline, f, ensure_ascii=False, indent=1)
        f.write('\n')
    return baseline


def _target(item: dict[str, Any]) -> Optional[float]:
    po = item.get('po_target')
    if isinstance(po, dict) and po.get('value') is not None:
        return float(po['value'])
    return item.get('original')


# The original's horizontal knock speed scatters widely between identical runs (bomb 10%: 3.1–12.2
# m/s over 20 runs), so its median is no target. These items pass anywhere inside the measured
# range, widened by tolerance_abs (T-298). A PO target still overrides this.
SPREAD_JUDGED_SUFFIXES = ('_launch_h',)


def _spread_judged(item: dict[str, Any]) -> bool:
    spread = item.get('spread') or [None, None]
    # Bot fights are random too (bomber kill time 3.5–23 s over 20 runs): judged the same way.
    bot_result = item['id'].startswith('bot_') and '_p_' not in item['id']
    return ((item['id'].endswith(SPREAD_JUDGED_SUFFIXES) or bot_result)
            and not isinstance(item.get('po_target'), dict)
            and None not in spread and item.get('n', 0) >= 10)


def _po_prefixes() -> tuple[str, ...]:
    if not os.path.exists(PO_FEEL):
        return ()
    tuned = _load_json(PO_FEEL).get('tuned', {})
    return tuple(p for key in tuned for p in PO_AFFECTS.get(key, ()))


def judge(item: dict[str, Any], project: Optional[float]) -> str:
    if item.get('waived'):
        return 'WAIVED'
    target = _target(item)
    if item['class'] == 'info':
        return 'INFO'
    if target is None or project is None:
        return 'NO_DATA'
    if item['class'] == 'C':
        return 'PO'
    if _spread_judged(item):
        low, high = item['spread']
        slack = item['tolerance_abs']
        return 'PASS' if low - slack - 1e-9 <= project <= high + slack + 1e-9 else 'FAIL'
    limit = max(item['tolerance_pct'] * abs(target), item['tolerance_abs'])
    return 'PASS' if abs(project - target) <= limit + 1e-9 else 'FAIL'


def compare(baseline: dict[str, Any], project_paths: list[str]) -> list[dict[str, Any]]:
    results = metrics.evaluate(metrics.load(project_paths)['runs'])
    rows = []
    po_prefixes = _po_prefixes()
    for item in baseline['items']:
        p = results.get(item['id'], {}).get('median')
        target = _target(item)
        err = None
        if p is not None and target not in (None, 0):
            err = (p - target) / abs(target) * 100.0
        po = item.get('po_confirmed')
        verdict = judge(item, p)
        if verdict == 'FAIL' and po_prefixes and item['id'].startswith(po_prefixes):
            verdict = 'PO_TUNED'
        rows.append({
            'id': item['id'], 'plan': item['plan_item'], 'label': item['label'],
            'unit': item['unit'], 'class': item['class'], 'original': item.get('original'),
            'target': target, 'project': p, 'error_pct': err,
            'verdict': verdict,
            'po': '已微調' if po_prefixes and item['id'].startswith(po_prefixes) else (po or '-'),
        })
    return rows


def _fmt(v: Optional[float]) -> str:
    if v is None:
        return '—'
    return f'{v:.3g}' if abs(v) < 100 else f'{v:.0f}'


def render(rows: list[dict[str, Any]], markdown: bool) -> str:
    head = ['#', '項目', '原版', '目標', '專案', '誤差', '判定', 'PO']
    lines = []
    if markdown:
        lines.append('| ' + ' | '.join(head) + ' |')
        lines.append('| ' + ' | '.join([':---'] * len(head)) + ' |')
    else:
        lines.append(f"{'#':>3} {'項目':<30} {'原版':>8} {'目標':>8} {'專案':>8} {'誤差':>8} {'判定':<7} PO")
    for r in rows:
        err = '—' if r['error_pct'] is None else f"{r['error_pct']:+.0f}%"
        label = f"{r['label']}（{r['unit']}）"
        cells = [r['plan'], label, _fmt(r['original']), _fmt(r['target']),
                 _fmt(r['project']), err, r['verdict'], r['po']]
        if markdown:
            lines.append('| ' + ' | '.join(cells) + ' |')
        else:
            lines.append(f"{cells[0]:>3} {cells[1]:<30} {cells[2]:>8} {cells[3]:>8} "
                         f"{cells[4]:>8} {cells[5]:>8} {cells[6]:<7} {cells[7]}")
    counts: dict[str, int] = {}
    for r in rows:
        counts[r['verdict']] = counts.get(r['verdict'], 0) + 1
    lines.append('')
    lines.append('合計：' + '、'.join(f'{k} {v}' for k, v in sorted(counts.items())))
    return '\n'.join(lines)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('--baseline', default=BASELINE)
    ap.add_argument('--build-baseline', nargs='+', metavar='BS_TRACE')
    ap.add_argument('--project', nargs='+', metavar='PROJECT_TRACE')
    ap.add_argument('--markdown', action='store_true')
    ap.add_argument('--milestone', default=None, help='only items of this milestone')
    args = ap.parse_args(argv)
    if args.build_baseline:
        b = build_baseline(args.build_baseline, args.baseline)
        missing = [i['id'] for i in b['items'] if i['original'] is None]
        print(f"baseline: {len(b['items'])} items -> {args.baseline}")
        if missing:
            print('no original data: ' + ', '.join(missing))
            return 1
        if not args.project:
            return 0
    if not args.project:
        ap.error('--project or --build-baseline is required')
    baseline = _load_json(args.baseline)
    if args.milestone:
        baseline['items'] = [i for i in baseline['items'] if i['milestone'] == args.milestone]
    rows = compare(baseline, args.project)
    rows.sort(key=lambda r: (int(r['plan']) if r['plan'].isdigit() else 99,
                             CLASS_ORDER.get(r['class'], 9)))
    print(render(rows, args.markdown))
    return 1 if any(r['verdict'] in ('FAIL', 'NO_DATA') for r in rows) else 0


if __name__ == '__main__':
    try:
        sys.exit(main(sys.argv[1:]))
    except (OSError, ValueError, KeyError) as exc:
        print(f'compare.py: {exc}', file=sys.stderr)
        sys.exit(2)
