class_name FeelConfig
extends Resource
## Graybox movement, impacts, and camera tuning in meters and seconds.

@export_group("Movement")
@export var walk_speed: float = 2.3
@export var run_speed: float = 6.5
@export var walk_acceleration: float = 18.0
@export var run_acceleration: float = 12.0
## Ground deceleration with no direction input (independent from start-up acceleration).
@export var brake_acceleration: float = 18.0
@export var turn_damping: float = 8.0
@export var jump_height: float = 0.45
@export var jump_cooldown: float = 0.25
@export_range(0.0, 1.0) var air_control_ratio: float = 0.2

@export_group("Punch")
@export var punch_reach: float = 0.63
@export var punch_radius: float = 0.25
@export var punch_windup_seconds: float = 0.08
@export var punch_hit_seconds: float = 0.05
@export var punch_duration_seconds: float = 0.28
@export var punch_cooldown_seconds: float = 0.4
@export var punch_damage: float = 10.0
@export var punch_base_impulse: float = 4.0
@export var punch_run_impulse: float = 12.0
@export var punch_base_stun: float = 25.0
@export var punch_run_stun: float = 55.0

@export_group("Carry")
@export var grab_radius: float = 0.70
@export var throw_speed: float = 10.0
@export_range(0.0, 89.0) var bomb_throw_elevation: float = 45.0
@export_range(0.0, 89.0) var character_throw_elevation: float = 45.0
@export var throw_velocity_inherit_ratio: float = 1.0

@export_group("Impacts")
@export var hitstop_duration: float = 0.035

@export_group("Camera")
@export var camera_shake_max: float = 0.15
@export var padding_margin: float = 1.0


func is_valid() -> bool:
	for value: float in [
		walk_speed, run_speed, walk_acceleration, run_acceleration, brake_acceleration, turn_damping,
		jump_height, jump_cooldown, air_control_ratio, punch_reach, punch_radius,
		punch_windup_seconds, punch_hit_seconds, punch_duration_seconds, punch_cooldown_seconds,
		punch_damage, punch_base_impulse, punch_run_impulse, punch_base_stun, punch_run_stun,
		grab_radius, throw_speed, bomb_throw_elevation, character_throw_elevation, throw_velocity_inherit_ratio,
		hitstop_duration, camera_shake_max, padding_margin,
	]:
		if not is_finite(value) or value < 0.0:
			return false
	return run_speed >= walk_speed and air_control_ratio <= 1.0 \
		and bomb_throw_elevation <= 89.0 and character_throw_elevation <= 89.0


func jump_speed(gravity: float) -> float:
	if not is_finite(gravity) or gravity <= 0.0 or not is_finite(jump_height) or jump_height <= 0.0:
		return 0.0
	var speed_squared: float = 2.0 * gravity * jump_height
	return sqrt(speed_squared) if is_finite(speed_squared) else 0.0
