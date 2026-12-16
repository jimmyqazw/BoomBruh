"""Writes config/waves/*.json (T-406) from the original wave tables (waves.py) and bot classes.

    python3 tools/parity/waves_config.py
"""
import json, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).parent))
import waves as extract

ROOT = Path(__file__).resolve().parents[2] / 'config/waves'
B = 'res://config/bots/'
W = 'res://config/waves/bots/'
# Original class -> project profile, points_mult (spazbot.py), static, Runaround walk speed (runaround.py).
KINDS = {
    'BomberBot': [B + 'tier1_bomber.tres', 1, False, 0.48],
    'BomberBotStaticLite': [W + 'bomber_static_lite.tres', 1, True, 0.48],
    'BomberBotProStatic': [W + 'bomber_pro_static.tres', 2, True, 0.48],
    'BomberBotProShielded': [W + 'bomber_pro_shielded.tres', 3, False, 0.48],
    'BrawlerBot': [B + 'tier1_brawler.tres', 1, False, 0.57],
    'BrawlerBotLite': [W + 'brawler_lite.tres', 1, False, 0.57],
    'BrawlerBotPro': [W + 'brawler_pro.tres', 2, False, 0.57],
    'BrawlerBotProShielded': [B + 'tier2_heavy.tres', 3, False, 0.57],
    'ChargerBot': [B + 'tier1_charger.tres', 2, False, 1.0],
    'ChargerBotProShielded': [W + 'charger_pro_shielded.tres', 4, False, 1.0],
    'TriggerBot': [B + 'tier2_impact.tres', 2, False, 0.73],
    'TriggerBotStatic': [W + 'trigger_static.tres', 2, True, 0.73],
    'TriggerBotPro': [W + 'trigger_pro.tres', 3, False, 0.78],
    'TriggerBotProShielded': [W + 'trigger_pro_shielded.tres', 4, False, 0.78],
    'StickyBot': [B + 'tier2_sticky.tres', 3, False, 0.5],
    'ExplodeyBot': [B + 'tier2_explodey.tres', 4, False, 1.0],
}
COURTYARD = Path.home() / 'Desktop/games/bs-server/BombSquad_Server_Mac_Arm64_1.8.11/dist/ba_data/python/bascenev1lib/mapdata/courtyard.py'


def courtyard_points():
    """Courtyard bot points moved onto Football Stadium: same x, z shifted so the yard is centred."""
    ns = {'points': {}, 'boxes': {}}
    exec(COURTYARD.read_text(), ns)
    out = {}
    for name, value in ns['points'].items():
        if name.startswith('bot_spawn_'):
            out[name] = [round(value[0], 3), 0.64, round(value[2] + 2.31, 3)]
    return out


def onslaught(preset, arena, layout, extra):
    data = {
        'source': f'onslaught.py (BombSquad 1.8.11) preset {preset.lower()}',
        'variant': 'onslaught', 'arena': arena, **layout, **extra,
        'waves_by_players': extract.table('onslaught', preset),
    }
    return data


def runaround(preset, extra, force_path=None):
    return {
        'source': f'runaround.py (BombSquad 1.8.11) preset {preset.lower()}' + (', single lane (project rookie)' if force_path else ''),
        'variant': 'runaround', 'arena': 'football',
        # Tower D replaced by Football Stadium: start at the west end, three lanes, exit = east end zone.
        'points': {'bot_spawn_start': [-11.0, 0.64, 0.0], 'bot_spawn_bottom_left': [-7.4, 0.64, 5.0],
                   'bot_spawn_bottom_right': [6.5, 0.64, 5.0]},
        'lanes': {'0': 0.0, '1': -4.0, '2': 0.0, '3': 4.0},
        'exit_x': 11.0, 'player_spawn': [4.0, 0.64, 0.0],
        **extra,
        'waves_by_players': extract.table('runaround', preset, force_path),
    }


files = {
    'bot_kinds.json': {k: {'profile': v[0], 'points': v[1], 'static': v[2], 'walk_speed': v[3]} for k, v in KINDS.items()},
    'onslaught_rookie.json': onslaught('ROOKIE', 'football', {'points': courtyard_points()},
                                       {'tnt': False, 'first_powerup': 'land_mines', 'excluded_powerups': ['curse']}),
    'onslaught_pro.json': onslaught('PRO', 'shroom', {'angle_radius': [8.48, 5.3]},
                                    {'tnt': True, 'first_powerup': None, 'excluded_powerups': ['curse']}),
    'onslaught_uber.json': onslaught('UBER', 'football', {'points': courtyard_points()},
                                     {'tnt': True, 'first_powerup': 'curse', 'excluded_powerups': []}),
    'runaround_rookie.json': runaround('PRO_EASY', {'tnt': True, 'excluded_powerups': ['curse']}, force_path=3),
    'runaround_pro.json': runaround('PRO', {'tnt': True, 'excluded_powerups': ['curse']}),
    'runaround_uber.json': runaround('UBER', {'tnt': True, 'excluded_powerups': []}),
}
if __name__ == '__main__':
    for name, data in files.items():
        (ROOT / name).write_text(json.dumps(data, indent=1, ensure_ascii=False) + '\n')
        print(name)
