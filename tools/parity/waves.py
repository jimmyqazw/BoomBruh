"""Original co-op wave tables (onslaught.py / runaround.py on_begin, BombSquad 1.8.11).

The wave lists are evaluated from the source with stub classes for each player count (1-4), so
conditions such as `if player_count > 2` and `if hard` resolve as in the game. Used by
waves_config.py (config/waves/) and rules.py (parity items).

    python3 tools/parity/waves.py onslaught PRO
"""
import ast, json, math, sys, types
from pathlib import Path

GAME = Path.home() / 'Desktop/games/bs-server/BombSquad_Server_Mac_Arm64_1.8.11/dist/ba_data/python/bascenev1lib/game'


class Stub:
    def __init__(self, kind, *args, **kw):
        self.kind, self.args, self.kw = kind, args, kw


def enum_values(tree, name):
    for node in tree.body:
        if isinstance(node, ast.ClassDef) and node.name == name:
            out = {}
            for st in node.body:
                if isinstance(st, ast.Assign) and isinstance(st.value, ast.Constant):
                    out[st.targets[0].id] = st.value.value
            return out
    return {}


def waves_assignments(tree):
    """(test source, list-expression) for every `self._waves = [...]` in on_begin."""
    found = []
    for node in ast.walk(tree):
        if isinstance(node, ast.FunctionDef) and node.name == 'on_begin':
            def visit(stmts, test):
                for st in stmts:
                    if isinstance(st, ast.If):
                        visit(st.body, ast.unparse(st.test))
                        visit(st.orelse, test if not st.orelse or not isinstance(st.orelse[0], ast.If) else test)
                    elif isinstance(st, ast.Assign) and ast.unparse(st.targets[0]) == 'self._waves' \
                            and isinstance(st.value, ast.List) and st.value.elts:
                        found.append((test, st.value))
            visit(node.body, '')
    return found


def evaluate(path, preset, player_count):
    tree = ast.parse(path.read_text())
    presets = enum_values(tree, 'Preset')
    points = enum_values(tree, 'Point')
    Preset = types.SimpleNamespace(**{k: k for k in presets})
    Point = types.SimpleNamespace(**{k: v for k, v in points.items()})
    self_ = types.SimpleNamespace(_preset=preset)
    hard = preset not in {'PRO_EASY', 'UBER_EASY', 'TRAINING_EASY', 'ROOKIE_EASY'}

    class Names(dict):
        def __missing__(self, key):
            return key  # bot classes evaluate to their names

    ns = Names(Wave=lambda *a, **k: Stub('wave', *a, **k), Spawn=lambda *a, **k: Stub('spawn', *a, **k),
               Delay=lambda *a, **k: Stub('delay', *a, **k), Spacing=lambda *a, **k: Stub('spacing', *a, **k),
               Preset=Preset, Point=Point, self=self_, player_count=player_count, hard=hard)
    for test, expr in waves_assignments(tree):
        if eval(compile(ast.Expression(ast.parse(test, mode='eval').body), 'test', 'eval'), {}, ns):
            return eval(compile(ast.Expression(expr), str(path), 'eval'), {}, ns)
    raise SystemExit(f'no waves for {preset}')


def onslaught_entries(wave):
    out = []
    angle = wave.kw.get('base_angle', wave.args[1] if len(wave.args) > 1 else 0.0)
    for info in wave.kw.get('entries', wave.args[0] if wave.args else []):
        if info is None:
            continue
        if info.kind == 'delay':
            out.append({'delay': float(info.kw.get('duration', info.args[0] if info.args else 0))})
            continue
        if info.kind == 'spacing':
            angle += info.kw.get('spacing', info.args[0] if info.args else 5.0)
            continue
        bot = info.args[0] if info.args else info.kw['bottype']
        point = info.kw.get('point', info.args[1] if len(info.args) > 1 else None)
        if point is not None:
            out.append({'bot': bot, 'point': point})
        else:
            spacing = info.kw.get('spacing', info.args[2] if len(info.args) > 2 else 5.0)
            angle += spacing * 0.5
            out.append({'bot': bot, 'angle': round(angle, 3)})
            angle += spacing * 0.5
    return out


def runaround_entries(wave, force_path=None):
    out = []
    for info in wave.kw.get('entries', wave.args[0] if wave.args else []):
        if info is None:
            continue
        if info.kind == 'spacing':
            out.append({'spacing': float(info.kw.get('duration', info.args[0] if info.args else 0))})
            continue
        bot = info.args[0] if info.args else info.kw['type']
        entry = {'bot': bot, 'path': int(info.kw.get('path', 0))}
        point = info.kw.get('point')
        if point is not None:
            entry['point'] = point
        elif force_path:
            entry['path'] = force_path
        out.append(entry)
    return out


def table(kind, preset, force_path=None):
    path = GAME / ('onslaught.py' if kind == 'onslaught' else 'runaround.py')
    result = {}
    for players in (1, 2, 3, 4):
        waves = evaluate(path, preset, players)
        result[str(players)] = [onslaught_entries(w) if kind == 'onslaught' else runaround_entries(w, force_path)
                                for w in waves]
    return result


if __name__ == '__main__':
    kind, preset = sys.argv[1], sys.argv[2]
    print(json.dumps(table(kind, preset, int(sys.argv[3]) if len(sys.argv) > 3 else None), indent=1))
