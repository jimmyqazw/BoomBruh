class_name CharacterConfig
extends Resource
## Character dimensions and health parameters shared by player and AI components.

@export var character_id: StringName = &"standard"
@export var model_scene: PackedScene
@export var height: float = 1.6
@export var capsule_radius: float = 0.35
@export var mass: float = 1.0
@export var max_health: float = 100.0
@export var stun_threshold: float = 100.0
@export var ragdoll_recovery_seconds: float = 1.0


func is_valid() -> bool:
	for value: float in [height, capsule_radius, mass, max_health, stun_threshold, ragdoll_recovery_seconds]:
		if not is_finite(value) or value <= 0.0:
			return false
	return not character_id.is_empty() and capsule_radius <= height * 0.5


## Creates an independently owned collision shape with the configured dimensions.
func create_capsule_shape() -> CapsuleShape3D:
	if not is_valid():
		return null
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.height = height
	capsule.radius = capsule_radius
	return capsule
