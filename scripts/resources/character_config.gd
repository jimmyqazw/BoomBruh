class_name CharacterConfig
extends Resource
## Character dimensions and health parameters shared by player and AI components.

@export var character_id: StringName = &"standard"
@export var model_scene: PackedScene
@export var height: float = 1.18
@export var capsule_radius: float = 0.30
@export var mass: float = 1.0
@export var max_health: float = 100.0
@export var stun_threshold: float = 100.0
## Stun from light hits adds up (project rule, PLAN §13 D class). It starts draining this long after
## the last hit, then empties a full threshold in stun_decay_seconds (PO 2026-12-18: a short flurry
## of punches knocks the character down, as players expect from BombSquad).
@export var stun_decay_delay_seconds: float = 1.0
@export var stun_decay_seconds: float = 2.0
@export var ragdoll_recovery_seconds: float = 1.0

@export_group("Knockout")
## One hit above this share of max health (percent) knocks the character down (original: 26.4).
@export var knockout_damage_percent: float = 26.4
## Seconds on the ground per percent above the threshold; airborne time counts half.
@export var knockout_seconds_per_percent: float = 0.0379
@export var max_knockout_seconds: float = 1.083
## The original drops the knockout counter in 1/24 s units; shorter results do not knock down.
@export var min_knockout_seconds: float = 0.0417

@export_group("Protection and impacts")
## Spawn invincibility: no damage and cannot be grabbed.
@export var spawn_protection_seconds: float = 1.0
## Head impacts: intensity = (scale * (relative speed - threshold))^2.
@export var impact_speed_threshold: float = 7.2
@export var impact_intensity_scale: float = 0.21
@export var impact_damage_percent_per_intensity: float = 5.0
@export var impact_knockout_seconds_per_intensity: float = 0.146


func is_valid() -> bool:
	for value: float in [height, capsule_radius, mass, max_health, stun_threshold, ragdoll_recovery_seconds,
			stun_decay_seconds]:
		if not is_finite(value) or value <= 0.0:
			return false
	for value: float in [knockout_damage_percent, knockout_seconds_per_percent, max_knockout_seconds,
			min_knockout_seconds, spawn_protection_seconds, impact_speed_threshold, impact_intensity_scale,
			impact_damage_percent_per_intensity, impact_knockout_seconds_per_intensity, stun_decay_delay_seconds]:
		if not is_finite(value) or value < 0.0:
			return false
	return not character_id.is_empty() and capsule_radius <= height * 0.5


## Knockdown seconds for one hit worth damage_percent of max health (0 = stays up).
func knockout_seconds(damage_percent: float) -> float:
	if not is_finite(damage_percent) or damage_percent <= knockout_damage_percent:
		return 0.0
	var seconds: float = minf((damage_percent - knockout_damage_percent) * knockout_seconds_per_percent,
		max_knockout_seconds)
	return seconds if seconds >= min_knockout_seconds else 0.0


func impact_intensity(relative_speed: float) -> float:
	if not is_finite(relative_speed) or relative_speed <= impact_speed_threshold:
		return 0.0
	var root: float = minf(impact_intensity_scale * (relative_speed - impact_speed_threshold), 10.0)
	return root * root


## Creates an independently owned collision shape with the configured dimensions.
func create_capsule_shape() -> CapsuleShape3D:
	if not is_valid():
		return null
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.height = height
	capsule.radius = capsule_radius
	return capsule
