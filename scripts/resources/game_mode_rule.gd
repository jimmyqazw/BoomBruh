class_name GameModeRule
extends Resource
## Default round parameters. Mode-specific resources may extend these rules.

@export var mode_id: StringName = &"deathmatch"
@export var minimum_players: int = 2
@export var maximum_players: int = 8
@export var round_seconds: float = 180.0
@export var target_score: int = 5
@export var team_mode: bool = false
@export var friendly_fire: bool = false


func is_valid() -> bool:
	return (
		not mode_id.is_empty()
		and minimum_players > 0 and maximum_players >= minimum_players
		and is_finite(round_seconds) and round_seconds > 0.0
		and target_score > 0
	)


func has_winning_score(score: int) -> bool:
	return target_score > 0 and score >= target_score
