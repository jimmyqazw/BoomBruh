class_name WeaponResource
extends Resource
## Data and bounded distance falloff for an explosive weapon.

const MAX_IMPULSE: float = 120.0
const MIN_DIRECTION_DISTANCE_SQUARED: float = 0.0001

@export var weapon_id: StringName = &"basic_bomb"
@export var model_scene: PackedScene
@export var fuse_seconds: float = 3.0
@export var explosion_radius: float = 2.0
@export var explosion_impulse: float = 40.0
@export_range(0.0, 1.0) var upward_lift: float = 0.25
@export var damage: float = 25.0
@export var stun_amount: float = 30.0
@export var status_effect: StringName = &""


func is_valid() -> bool:
	for value: float in [fuse_seconds, explosion_radius, explosion_impulse, upward_lift, damage, stun_amount]:
		if not is_finite(value) or value < 0.0:
			return false
	return not weapon_id.is_empty() and explosion_radius > 0.0 and upward_lift <= 1.0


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
	var falloff: float = clampf(1.0 - distance / explosion_radius, 0.0, 1.0)
	var magnitude: float = clampf(explosion_impulse, 0.0, MAX_IMPULSE) * falloff
	if distance_squared < MIN_DIRECTION_DISTANCE_SQUARED:
		return Vector3.UP * magnitude
	var lift: float = clampf(upward_lift, 0.0, 1.0) if is_finite(upward_lift) else 0.0
	var direction: Vector3 = offset.normalized() + Vector3.UP * lift
	if direction.length_squared() < MIN_DIRECTION_DISTANCE_SQUARED:
		direction = offset
	return direction.normalized() * magnitude
