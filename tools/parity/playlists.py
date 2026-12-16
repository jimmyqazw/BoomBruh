"""Writes config/playlists/default_*.json (T-407) from bascenev1/_playlist.py (BombSquad 1.8.11).

    python3 tools/parity/playlists.py
"""
import ast, json
from pathlib import Path
SRC = Path.home() / 'Desktop/games/bs-server/BombSquad_Server_Mac_Arm64_1.8.11/dist/ba_data/python/bascenev1/_playlist.py'
OUT = Path(__file__).resolve().parents[2] / 'config/playlists'
MODES = {'DeathMatchGame': ('deathmatch', 'team_deathmatch'), 'EliminationGame': ('elimination', 'team_elimination'),
         'CTFGame': ('ctf', 'ctf'), 'HockeyGame': ('hockey', 'hockey'), 'FootballTeamGame': ('football', 'football'),
         'KeepAwayGame': ('keep_away', 'keep_away'), 'KingOfTheHillGame': ('koth', 'koth'),
         'MeteorShowerGame': ('meteor', 'meteor')}
MAPS = {'Doom Shroom': 'shroom', 'Bridgit': 'bridgit', 'Hockey Stadium': 'hockey', 'Football Stadium': 'football',
        'Crag Castle': 'crag', 'Rampage': 'rampage'}
# Maps the project does not have yet: the closest existing arena in size and style.
SUBSTITUTES = {'Roundabout': 'shroom', 'Monkey Face': 'crag', 'Tip Top': 'crag', 'Zigzag': 'bridgit',
               'Happy Thoughts': 'shroom', 'The Pad': 'shroom', 'Step Right Up': 'crag', 'Lake Frigid': 'hockey',
               'Big G': 'football'}
FIELDS = {'Kills to Win Per Player': ('options', 'kills_per_player', int), 'Time Limit': ('rule', 'time_limit_seconds', float),
          'Respawn Times': ('rule', 'respawn_multiplier', float), 'Epic Mode': ('options', 'epic', bool),
          'Lives Per Player': ('rule', 'lives', int), 'Hold Time': ('rule', 'target_score', int),
          'Score to Win': ('rule', 'target_score', int), 'Flag Idle Return Time': ('options', 'flag_idle_return_time', float),
          'Flag Touch Return Time': ('options', 'flag_touch_return_time', float),
          'Balance Total Lives': ('options', 'balance_total_lives', bool), 'Solo Mode': ('options', 'solo_mode', bool)}


def defaults():
    out = {}
    for f in ast.parse(SRC.read_text()).body:
        if isinstance(f, ast.FunctionDef) and f.name.startswith('get_default'):
            for n in ast.walk(f):
                if isinstance(n, ast.Return) and isinstance(n.value, ast.List):
                    out['teams' if 'teams' in f.name else 'ffa'] = ast.literal_eval(n.value)
    return out


def convert(kind, entries):
    games, skipped = [], []
    for e in entries:
        gtype = e['type'].split('.')[-1]
        settings = dict(e['settings'])
        original_map = settings.pop('map')
        if gtype not in MODES:
            skipped.append(f'{gtype}@{original_map}')
            continue
        game = {'mode': 'res://config/modes/%s.tres' % MODES[gtype][1 if kind == 'teams' else 0],
                'arena': MAPS.get(original_map) or SUBSTITUTES[original_map], 'team_mode': kind == 'teams',
                'rule': {}, 'options': {}}
        if original_map not in MAPS:
            game['original_map'] = original_map
        for key, value in settings.items():
            where, name, cast = FIELDS[key]
            game[where][name] = cast(value)
        games.append(game)
    return {'source': f'bascenev1/_playlist.py get_default_{"teams" if kind == "teams" else "free_for_all"}_playlist (BombSquad 1.8.11)',
            'series': 'teams' if kind == 'teams' else 'ffa', 'skipped_types': skipped, 'games': games}


if __name__ == '__main__':
    for kind, entries in defaults().items():
        data = convert(kind, entries)
        (OUT / f'default_{kind}.json').write_text(json.dumps(data, indent=1) + '\n')
        print(kind, len(data['games']), 'games, skipped', len(data['skipped_types']))
