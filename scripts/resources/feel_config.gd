class_name FeelConfig
extends Resource
## Graybox movement, impacts, and camera tuning in meters and seconds.

@export_group("Movement")
@export var walk_speed: float = 2.3
@export var run_speed: float = 6.5
## Start-up acceleration up to walk speed (also the first stage of a run start).
@export var walk_acceleration: float = 18.0
## Second stage of a run start: from walk speed up to run speed (original two-stage start).
@export var run_acceleration: float = 12.0
## While running faster than walk speed, the velocity heading turns toward the stick at this rate
## (rad/s) instead of braking through zero, so hard turns carve an arc (original sharp turns).
## 0 turns instantly.
@export var turn_rate: float = 0.0
## After landing from a fall, the ground acceleration toward the stick is at least this for
## landing_boost_seconds (original landing burst: 0 → 3 m/s within 0.1 s). 0 disables it.
@export var landing_acceleration: float = 0.0
@export var landing_boost_seconds: float = 0.12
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
## Damage standing still; rises to punch_run_damage at punch_full_speed along (v / full)^exponent.
@export var punch_damage: float = 4.6
@export var punch_run_damage: float = 59.9
@export var punch_full_speed: float = 5.4
@export var punch_speed_exponent: float = 2.26
@export var punch_base_impulse: float = 4.0
@export var punch_run_impulse: float = 12.0
@export var punch_base_stun: float = 25.0
@export var punch_run_stun: float = 55.0

@export_group("Carry")
@export var grab_radius: float = 0.70
## Throw with a direction held (stick fully pushed).
@export var throw_speed: float = 10.0
@export_range(0.0, 89.0) var bomb_throw_elevation: float = 45.0
## Throw with no direction held; partial stick input blends between the two.
@export var idle_throw_speed: float = 10.0
@export_range(0.0, 89.0) var idle_throw_elevation: float = 45.0
@export_range(0.0, 89.0) var character_throw_elevation: float = 45.0
@export var throw_velocity_inherit_ratio: float = 1.0
## Throwing soon after picking up keeps only part of the horizontal speed.
@export var quick_throw_seconds: float = 0.5
@export_range(0.0, 1.0) var quick_throw_min_ratio: float = 0.4
## Upward speed a just-picked-up object still has (the original pick-up lifts it); fades over quick_throw_seconds.
@export var quick_throw_lift_speed: float = 0.0
## Holding the bomb button and throwing with another button lobs lightly backwards.
@export var back_throw_speed: float = 0.45
@export_range(0.0, 89.0) var back_throw_elevation: float = 15.0
## Carrying something limits the run input to this share (the original disables running).
@export_range(0.0, 1.0) var carry_run_ratio: float = 0.0
## A held character that is awake (its grab knockout over) breaks free after this many presses of
## jump, run, grab or bomb (PO 2026-12-18; the original only takes its balance, PY spaz_node kPickedUp).
@export_range(1, 50) var held_escape_presses: int = 5
## A held character's punch hits its holder, who drops it and is knocked out this long.
@export var held_punch_knockout_seconds: float = 1.0

@export_group("Ice")
## Floors in the ice_surfaces group (Hockey): share of normal braking and turning grip, and of
## normal speeding up. Original ice keeps most of its push but hardly brakes (T-398). A floor's
## ground_traction / ground_drive metadata overrides these.
@export_range(0.01, 1.0) var ice_traction: float = 0.23
@export_range(0.01, 1.0) var ice_drive: float = 0.85

@export_group("Impacts")
@export var hitstop_duration: float = 0.035

@export_group("Camera")
@export var camera_shake_max: float = 0.15
@export var padding_margin: float = 1.0


func is_valid() -> bool:
	for value: float in [
		walk_speed, run_speed, walk_acceleration, run_acceleration, turn_rate, landing_acceleration,
		landing_boost_seconds, brake_acceleration, turn_damping,
		jump_height, jump_cooldown, air_control_ratio, punch_reach, punch_radius,
		punch_windup_seconds, punch_hit_seconds, punch_duration_seconds, punch_cooldown_seconds,
		punch_damage, punch_run_damage, punch_full_speed, punch_speed_exponent, punch_base_impulse, punch_run_impulse, punch_base_stun, punch_run_stun,
		grab_radius, throw_speed, bomb_throw_elevation, idle_throw_speed, idle_throw_elevation,
		character_throw_elevation, throw_velocity_inherit_ratio, quick_throw_seconds, quick_throw_min_ratio, quick_throw_lift_speed,
		back_throw_speed, back_throw_elevation, carry_run_ratio, held_punch_knockout_seconds,
		hitstop_duration, camera_shake_max, padding_margin,
	]:
		if not is_finite(value) or value < 0.0:
			return false
	return run_speed >= walk_speed and air_control_ratio <= 1.0 and held_escape_presses >= 1 \
		and bomb_throw_elevation <= 89.0 and character_throw_elevation <= 89.0


func jump_speed(gravity: float) -> float:
	if not is_finite(gravity) or gravity <= 0.0 or not is_finite(jump_height) or jump_height <= 0.0:
		return 0.0
	var speed_squared: float = 2.0 * gravity * jump_height
	return sqrt(speed_squared) if is_finite(speed_squared) else 0.0
