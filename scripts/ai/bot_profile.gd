class_name BotProfile
extends Resource
## Shared, immutable tactics. Timers and decisions belong to each brain.

@export_range(0.0, 1.0) var move_strength: float = 1.0
@export_range(0.0, 1.0) var punch_chance: float = 0.9
## Melee approach runs while farther than this (original run_dist_min); negative never runs.
@export var run_min_distance: float = -1.0

## Called before the character enters the tree, so components can read spawn stats.
func prepare(_actor: CharacterBody3D) -> void:
	pass

func equip(_actor: CharacterBody3D) -> void:
	pass

func decide(brain: AIBrain, offset: Vector2) -> void:
	var distance: float = offset.length()
	brain.approach(offset, move_strength, run_min_distance >= 0.0 and distance > run_min_distance)
	brain.try_punch(distance, punch_chance)
