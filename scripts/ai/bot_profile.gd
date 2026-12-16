class_name BotProfile
extends Resource
## Shared, immutable tactics. Timers and decisions belong to each brain.

@export_range(0.0, 1.0) var move_strength: float = 1.0
@export_range(0.0, 1.0) var punch_chance: float = 0.9

## Called before the character enters the tree, so components can read spawn stats.
func prepare(_actor: CharacterBody3D) -> void:
	pass

func equip(_actor: CharacterBody3D) -> void:
	pass

func decide(brain: AIBrain, offset: Vector2) -> void:
	brain.steer(offset, move_strength)
	brain.try_punch(offset.length(), punch_chance)
