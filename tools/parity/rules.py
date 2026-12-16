"""M4 mode rules from the BombSquad 1.8.11 source (T-498, PLAN.md §8 class A).

The rule values are written in the original source, so they are read from it statically instead of
being measured: game setting defaults (``bs.IntSetting(..., default=...)``), the respawn table, flag
and meteor timings, touchdown points, Runaround lives and the co-op wave tables (``waves.py``).
The output is a trace in the bs_probe format with one ``mode_rules`` run, so ``compare.py
--build-baseline`` and ``metrics.py`` treat it like any other measurement.

    python3 tools/parity/rules.py --out /tmp/bs_rules.json [--source <ba_data/python>]
    python3 tools/parity/compare.py --build-baseline /tmp/bs_rules.json

The project side is the ``mode_rules`` scenario of tests/parity/parity_audit.gd.
"""
from __future__ import annotations

import argparse
import ast
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import waves  # noqa: E402

DEFAULT_SOURCE = Path.home() / 'Desktop/games/bs-server/BombSquad_Server_Mac_Arm64_1.8.11/dist/ba_data/python'
VERSION, BUILD = '1.8.11', 23106
# Project preset -> (file, original preset, forced lane). Runaround Rookie is the project's
# entry level: the original Pro Easy waves on the safe lane (DESIGN_ACTIVE.md §4.4).
COOP = {'onslaught_rookie': ('onslaught', 'ROOKIE', None), 'onslaught_pro': ('onslaught', 'PRO', None),
        'onslaught_uber': ('onslaught', 'UBER', None), 'runaround_rookie': ('runaround', 'PRO_EASY', 3),
        'runaround_pro': ('runaround', 'PRO', None), 'runaround_uber': ('runaround', 'UBER', None)}
COOP_KEYS = ('bots', 'points')


def settings(path: Path) -> dict[str, object]:
    """Default of every ``*Setting('Name', default=...)`` in a game file."""
    out: dict[str, object] = {}
    for node in ast.walk(ast.parse(path.read_text())):
        if isinstance(node, ast.Call) and getattr(node.func, 'attr', getattr(node.func, 'id', '')).endswith('Setting'):
            if node.args and isinstance(node.args[0], ast.Constant):
                for kw in node.keywords:
                    if kw.arg == 'default':
                        out[str(node.args[0].value)] = ast.literal_eval(kw.value)
    return out


def number(path: Path, pattern: str, group: int = 1) -> float:
    match = re.search(pattern, path.read_text())
    if match is None:
        raise SystemExit(f'{path.name}: pattern not found: {pattern}')
    return float(match.group(group))


def points_mult(spazbot: Path) -> dict[str, int]:
    """points_mult per bot class, following inheritance (default 1 from Spaz)."""
    classes: dict[str, tuple[list[str], dict[str, object]]] = {}
    for node in ast.parse(spazbot.read_text()).body:
        if isinstance(node, ast.ClassDef):
            attrs = {}
            for st in node.body:
                if isinstance(st, ast.Assign) and isinstance(st.targets[0], ast.Name):
                    try:
                        attrs[st.targets[0].id] = ast.literal_eval(st.value)
                    except ValueError:
                        pass
            classes[node.name] = ([b.id for b in node.bases if isinstance(b, ast.Name)], attrs)

    def lookup(name: str) -> int:
        bases, attrs = classes.get(name, ([], {}))
        if 'points_mult' in attrs:
            return int(attrs['points_mult'])
        return next((lookup(b) for b in bases if b in classes), 1)
    return {name: lookup(name) for name in classes}


def coop(game_dir: Path, mults: dict[str, int]) -> dict[str, float]:
    waves.GAME = game_dir
    out: dict[str, float] = {}
    for preset, (kind, original, lane) in COOP.items():
        table = waves.table(kind, original, lane)
        for players, wave_list in table.items():
            out[f'coop_{preset}_p{players}_bots'] = sum(1 for w in wave_list for e in w if 'bot' in e)
        for index, wave in enumerate(table['4'], start=1):
            out[f'coop_{preset}_w{index}_bots'] = sum(1 for e in wave if 'bot' in e)
            out[f'coop_{preset}_w{index}_points'] = sum(mults[e['bot']] for e in wave if 'bot' in e)
    return out


def original_rules(root: Path) -> dict[str, float]:
    game = root / 'bascenev1lib/game'
    activity = (root / 'bascenev1/_gameactivity.py').read_text()
    respawn = [float(v) for v in re.findall(r'respawn_time = (\d+\.\d+)', activity)[:4]]
    dm, elim = settings(game / 'deathmatch.py'), settings(game / 'elimination.py')
    ctf, ka, koth = settings(game / 'capturetheflag.py'), settings(game / 'keepaway.py'), settings(game / 'kingofthehill.py')
    football, hockey = settings(game / 'football.py'), settings(game / 'hockey.py')
    meteor = game / 'meteorshower.py'
    rules = {
        **{f'respawn_{i + 1}': v for i, v in enumerate(respawn)},
        'dm_kills_per_player': dm['Kills to Win Per Player'], 'dm_time_limit': dm['Time Limit'],
        'dm_allow_negative': int(bool(dm['Allow Negative Scores'])),
        'dm_suicide_delta': -number(game / 'deathmatch.py', r'player\.team\.score - (\d+)'),
        'dm_suicide_floor': number(game / 'deathmatch.py', r'new_score = max\((\d+), new_score\)'),
        'elim_lives': elim['Lives Per Player'], 'elim_time_limit': elim['Time Limit'],
        'elim_solo': int(bool(elim['Solo Mode'])), 'elim_balance': int(bool(elim['Balance Total Lives'])),
        'ctf_score': ctf['Score to Win'], 'ctf_idle_return': ctf['Flag Idle Return Time'],
        'ctf_touch_return': ctf['Flag Touch Return Time'], 'ctf_time_limit': ctf['Time Limit'],
        'ka_hold': ka['Hold Time'], 'ka_flag_reset': number(game / 'keepaway.py', r'dropped_timeout=(\d+)'),
        'koth_hold': koth['Hold Time'],
        'meteor_interval': number(meteor, r'self\._meteor_time = (\d+\.\d+)'),
        'meteor_factor': number(meteor, r'self\._meteor_time \* (\d+\.\d+)'),
        'meteor_period': number(meteor, r'delay = \d+\.\d+ if len\(self\.players\) > 2 else (\d+\.\d+)'),
        'meteor_period_crowd': number(meteor, r'delay = (\d+\.\d+) if len\(self\.players\) > 2'),
        'football_score': football['Score to Win'], 'football_touchdown': number(game / 'football.py', r'team\.score \+= (\d+)'),
        'hockey_score': hockey['Score to Win'], 'hockey_goal': number(game / 'hockey.py', r'team\.score \+= (\d+)'),
        'runaround_lives': number(game / 'runaround.py', r'self\._start_lives = (\d+)'),
    }
    rules.update(coop(game, points_mult(root / 'bascenev1lib/actor/spazbot.py')))
    return {k: float(v) for k, v in rules.items()}


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--out', required=True)
    parser.add_argument('--source', default=str(DEFAULT_SOURCE))
    args = parser.parse_args(argv)
    rules = original_rules(Path(args.source))
    data = {'format': 1, 'source': 'bombsquad-source', 'version': VERSION, 'build': BUILD, 'sample_s': 0.0,
            'runs': [{'scenario': 'mode_rules', 'rep': 0, 'samples': {}, 'events': {'rules': rules}}]}
    Path(args.out).write_text(json.dumps(data, indent=1) + '\n')
    print(f'RULES wrote {len(rules)} values to {args.out}')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
