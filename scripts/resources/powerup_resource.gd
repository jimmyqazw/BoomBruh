class_name PowerupResource
extends Resource
## One powerup box: spawn weight, how long it lasts, and what it changes (read by StatusComponent).
## Fields that do not apply to an effect stay at their neutral defaults.

@export var powerup_id: StringName = &"shield"
## gloves, shield, triple_bombs, bomb_type, land_mines, health, curse, speed (project extension)
@export var status_effect: StringName = &"shield"
@export var pickup_scene: PackedScene
## Timed effects: 0 means it lasts until something removes it.
@export var duration_seconds: float = 0.0
## A warning starts this many seconds before the effect ends (original: at 18 of 20 s).
@export var warning_seconds: float = 2.0
## Generic strength for project extensions (speed boots: speed multiplier).
@export var magnitude: float = 1.0
@export var spawn_weight: float = 1.0
@export var stack_limit: int = 1

@export_group("Gloves")
## Multiplies punch damage and push (original punch power 1.2 → 1.4).
@export var punch_multiplier: float = 1.0
## Replaces the punch cooldown while active (original 0.4 → 0.3 s). Negative keeps the base value.
@export var punch_cooldown_seconds: float = -1.0

@export_group("Bombs")
## Bombs a player may have in play at once (original triple bombs: 1 → 3).
@export var bomb_capacity: int = 0
## Bomb that replaces the standard one for future spawns (ice, sticky, impact, land mine).
@export var bomb_scene: PackedScene
## Extra charges of bomb_scene that are used before the standard bomb (land mines: 3).
@export var charges: int = 0

@export_group("Shield")
## Shield points in percent of max health (original 650 of 1000).
@export var shield_percent: float = 0.0
## Decay in percent of max health per second (original 10 of 1000 every 0.5 s).
@export var shield_decay_percent_per_second: float = 0.0
## When the shield breaks, this much more damage (percent of max health) is still absorbed.
@export var shield_break_buffer_percent: float = 0.0

@export_group("Health and curse")
## Heal in percent of max health. Health packs also lift a curse.
@export var heal_percent: float = 0.0
@export var curse_seconds: float = 0.0
@export var curse_blast: WeaponResource


func is_valid() -> bool:
	for value: float in [duration_seconds, warning_seconds, magnitude, spawn_weight, punch_multiplier,
			shield_percent, shield_decay_percent_per_second, shield_break_buffer_percent, heal_percent, curse_seconds]:
		if not is_finite(value) or value < 0.0:
			return false
	return not powerup_id.is_empty() and not status_effect.is_empty() and stack_limit > 0 \
		and bomb_capacity >= 0 and charges >= 0 and is_finite(punch_cooldown_seconds)
