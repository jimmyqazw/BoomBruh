class_name GameModeRule
extends Resource
## One game mode's data: who plays, how a round starts, scores, respawns and ends.
## MatchDirector runs it; `mode_script` (a GameMode) adds the mode's own scoring.
## Mode-specific knobs live in `options` and are read with the typed `option_*` helpers.

const MAX_SECONDS: float = 3600.0
const MAX_PLAYERS: int = 8
const MAX_TEAMS: int = 8
const MAX_LIVES: int = 99
const MAX_SCORE: int = 1_000_000

@export var mode_id: StringName = &"deathmatch"
@export var display_name: String = "Death Match"
## A script extending GameMode. Empty runs the base mode (no scoring, ends on the time limit).
@export var mode_script: Script
@export var minimum_players: int = 2
@export var maximum_players: int = 8
## Shown by the graybox loop only; MatchDirector ends rounds with time_limit_seconds.
@export var round_seconds: float = 180.0
@export var target_score: int = 5
@export var team_mode: bool = false
## Teams in a team game (1 = everyone together, as in co-op). Free-for-all gives each player a team.
@export_range(1, 8) var team_count: int = 2
## The original lets teammates hurt each other; off ignores damage between teammates.
@export var friendly_fire: bool = true

@export_group("Flow")
## Seconds of countdown before players spawn. 0 starts at once, like the original.
@export var start_countdown_seconds: float = 0.0
## 0 means no time limit.
@export var time_limit_seconds: float = 0.0
## Delay between the deciding event and the result, so near-simultaneous scores can tie.
@export var end_delay_seconds: float = 0.5
## Results stay up this long before the next round resets everything.
@export var results_seconds: float = 3.0

@export_group("Respawn")
@export var respawn_enabled: bool = true
## The original's "Respawn Times" option.
@export var respawn_multiplier: float = 1.0
## Seconds for team sizes 1, 2, 3 and 4+ (original _gameactivity.py).
@export var respawn_seconds_by_team_size: PackedFloat32Array = PackedFloat32Array([3.0, 5.0, 6.0, 7.0])
## Lives per player; 0 is unlimited.
@export var lives: int = 0

@export_group("Abilities")
@export var allow_punch: bool = true
@export var allow_bombs: bool = true
@export var allow_grab: bool = true

@export_group("Mode")
## Mode-specific settings, e.g. {"kills_per_player": 5}. Unknown keys are ignored.
@export var options: Dictionary = {}


func is_valid() -> bool:
	return (
		not mode_id.is_empty()
		and minimum_players > 0 and maximum_players >= minimum_players
		and is_finite(round_seconds) and round_seconds > 0.0
		and target_score > 0
	)


func has_winning_score(score: int) -> bool:
	return target_score > 0 and score >= target_score


## Players allowed in one round, 1..8.
func player_cap() -> int:
	return clampi(maximum_players, 1, MAX_PLAYERS)


func teams() -> int:
	return clampi(team_count, 1, MAX_TEAMS)


func countdown() -> float:
	return seconds(start_countdown_seconds)


func time_limit() -> float:
	return seconds(time_limit_seconds)


func end_delay() -> float:
	return seconds(end_delay_seconds)


func results_delay() -> float:
	return seconds(results_seconds)


func lives_per_player() -> int:
	return clampi(lives, 0, MAX_LIVES)


## Standard respawn time: by team size, times the multiplier, at least 1 s, whole seconds.
func respawn_seconds(team_size: int) -> float:
	var table: PackedFloat32Array = respawn_seconds_by_team_size
	var base: float = 3.0
	if not table.is_empty():
		base = table[clampi(team_size - 1, 0, table.size() - 1)]
	var factor: float = respawn_multiplier if is_finite(respawn_multiplier) else 1.0
	var value: float = base * clampf(factor, 0.0, 100.0)
	if not is_finite(value):
		value = 3.0
	return clampf(roundf(maxf(value, 1.0)), 1.0, 60.0)


func option_float(key: StringName, fallback: float, low: float = -MAX_SECONDS, high: float = MAX_SECONDS) -> float:
	var value: Variant = options.get(key, options.get(String(key), fallback))
	if typeof(value) not in [TYPE_FLOAT, TYPE_INT]:
		return fallback
	var number: float = float(value)
	return clampf(number, low, high) if is_finite(number) else fallback


func option_int(key: StringName, fallback: int, low: int = -MAX_SCORE, high: int = MAX_SCORE) -> int:
	var value: Variant = options.get(key, options.get(String(key), fallback))
	if typeof(value) == TYPE_FLOAT and is_finite(float(value)):
		return clampi(roundi(float(value)), low, high)
	if typeof(value) != TYPE_INT:
		return fallback
	return clampi(int(value), low, high)


func option_bool(key: StringName, fallback: bool) -> bool:
	var value: Variant = options.get(key, options.get(String(key), fallback))
	return bool(value) if typeof(value) in [TYPE_BOOL, TYPE_INT] else fallback


static func seconds(value: float) -> float:
	return clampf(value, 0.0, MAX_SECONDS) if is_finite(value) else 0.0
