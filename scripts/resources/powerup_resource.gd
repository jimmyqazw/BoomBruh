class_name PowerupResource
extends Resource
## Pickup spawn parameters and the effect identifier consumed by status logic.

@export var powerup_id: StringName = &"shield"
@export var status_effect: StringName = &"shield"
@export var pickup_scene: PackedScene
@export var duration_seconds: float = 8.0
@export var magnitude: float = 50.0
@export var spawn_weight: float = 1.0
@export var stack_limit: int = 1


func is_valid() -> bool:
	for value: float in [duration_seconds, magnitude, spawn_weight]:
		if not is_finite(value) or value < 0.0:
			return false
	return not powerup_id.is_empty() and not status_effect.is_empty() and stack_limit > 0
