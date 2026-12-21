class_name WeaponResource
extends Resource
## Data and bounded distance falloff for an explosive weapon.

const MAX_IMPULSE: float = 120.0
const MIN_DIRECTION_DISTANCE_SQUARED: float = 0.0001

@export var weapon_id: StringName = &"basic_bomb"
@export var model_scene: PackedScene
@export var fuse_seconds: float = 3.0
@export var explosion_radius: float = 2.0
## Launch speed scale at the centre. Falls off as (1 - d/R)^impulse_falloff_power.
@export var explosion_impulse: float = 25.0
@export var impulse_falloff_power: float = 1.3
## The original game halves horizontal blast push and boosts the vertical part.
@export var horizontal_scale: float = 0.45
@export var vertical_scale: float = 1.45
## Added to the vertical part of the unit direction before vertical_scale.
@export_range(0.0, 1.0) var upward_lift: float = 0.15
## Damage at the centre in health points. Falls off as (1 - (d/R)^power)^shape.
@export var damage: float = 100.0
@export var damage_falloff_power: float = 1.9
@export var damage_falloff_shape: float = 1.35
@export var stun_amount: float = 30.0
@export var status_effect: StringName = &""


func is_valid() -> bool:
	for value: float in [fuse_seconds, explosion_radius, explosion_impulse, impulse_falloff_power,
			horizontal_scale, vertical_scale, upward_lift, damage, damage_falloff_power, damage_falloff_shape,
			stun_amount]:
		if not is_finite(value) or value < 0.0:
			return false
	return not weapon_id.is_empty() and explosion_radius > 0.0 and upward_lift <= 1.0


## Fraction of the centre damage at this distance (0 outside the radius).
func damage_falloff(distance: float) -> float:
	if not is_finite(distance) or not is_finite(explosion_radius) or explosion_radius <= 0.0:
		return 0.0
	var x: float = clampf(distance / explosion_radius, 0.0, 1.0)
	var power: float = clampf(damage_falloff_power, 0.05, 8.0) if is_finite(damage_falloff_power) else 1.0
	var shape: float = clampf(damage_falloff_shape, 0.05, 8.0) if is_finite(damage_falloff_shape) else 1.0
	return clampf(pow(1.0 - pow(x, power), shape), 0.0, 1.0)


func calculate_explosion_impulse(origin: Vector3, target: Vector3) -> Vector3:
	if not origin.is_finite() or not target.is_finite():
		return Vector3.ZERO
	if not is_finite(explosion_radius) or explosion_radius <= 0.0 or not is_finite(explosion_impulse):
		return Vector3.ZERO
	var offset: Vector3 = target - origin
	var distance_squared: float = offset.length_squared()
	if not is_finite(distance_squared):
		return Vector3.ZERO
	var distance: float = sqrt(distance_squared)
	if distance >= explosion_radius:
		return Vector3.ZERO
	var power: float = clampf(impulse_falloff_power, 0.05, 8.0) if is_finite(impulse_falloff_power) else 1.0
	var falloff: float = pow(clampf(1.0 - distance / explosion_radius, 0.0, 1.0), power)
	var magnitude: float = clampf(explosion_impulse, 0.0, MAX_IMPULSE) * falloff
	var direction: Vector3 = Vector3.UP
	if distance_squared >= MIN_DIRECTION_DISTANCE_SQUARED:
		direction = offset / distance
	var lift: float = clampf(upward_lift, 0.0, 1.0) if is_finite(upward_lift) else 0.0
	var horizontal: float = clampf(horizontal_scale, 0.0, 10.0) if is_finite(horizontal_scale) else 1.0
	var vertical: float = clampf(vertical_scale, 0.0, 10.0) if is_finite(vertical_scale) else 1.0
	var velocity: Vector3 = Vector3(direction.x * horizontal, (direction.y + lift) * vertical, direction.z * horizontal)
	return (velocity * magnitude).limit_length(MAX_IMPULSE) if velocity.is_finite() else Vector3.ZERO
