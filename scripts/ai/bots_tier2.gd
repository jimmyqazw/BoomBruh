class_name Tier2BotProfile
extends Tier1BotProfile

@export var health_multiplier: float = 1.0
@export var innate_gloves: PowerupResource
@export var spawn_effect: PowerupResource
@export var rush: bool = false
@export_range(0.0, 1.0) var max_move_strength: float = 1.0

func prepare(actor: CharacterBody3D) -> void:
	super.prepare(actor)
	var health := actor.get_node("Health") as HealthComponent
	if health_multiplier != 1.0 and is_finite(health_multiplier):
		var stats := health.character_config.duplicate() as CharacterConfig
		stats.max_health *= clampf(health_multiplier, 1.0, 10.0)
		health.character_config = stats
	var status := actor.get_node("Status") as StatusComponent
	status.base_gloves = innate_gloves

func equip(actor: CharacterBody3D) -> void:
	if spawn_effect != null:
		var status := actor.get_node("Status") as StatusComponent
		status.apply_powerup(spawn_effect)

func decide(brain: AIBrain, offset: Vector2) -> void:
	if rush:
		brain.approach(offset, move_strength, true)
		brain.try_punch(offset.length(), punch_chance)
		return
	super.decide(brain, offset)

func walking_input(brain: AIBrain) -> float:
	return brain.rng.randf_range(move_strength, max_move_strength)
