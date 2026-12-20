class_name FeelConfig
extends Resource
## Graybox movement, impacts, and camera tuning in meters and seconds.

@export_group("Movement")
@export var walk_speed: float = 2.3
@export var run_speed: float = 6.5
## Deceleration with the stick released, measured on the body. AI uses it to judge stopping distance.
@export var brake_acceleration: float = 12.0
@export var jump_height: float = 0.45
@export var jump_cooldown: float = 0.25

@export_group("Punch")
## How far past the shoulder the fist is aimed (spaz_pose.cc:520).
@export var punch_extension: float = 0.7
@export var punch_radius: float = 0.25
@export var punch_windup_seconds: float = 0.08
@export var punch_hit_seconds: float = 0.2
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
## Grip of the ball on floors in the ice_surfaces group (Hockey). Lower slides further.
@export_range(0.0, 1.0) var ice_friction: float = 0.11

@export_group("Impacts")
@export var hitstop_duration: float = 0.035

@export_group("Camera")
@export var camera_shake_max: float = 0.15
@export var padding_margin: float = 1.0


func is_valid() -> bool:
	for value: float in [
		walk_speed, run_speed, brake_acceleration,
		jump_height, jump_cooldown, punch_extension, punch_radius,
		punch_windup_seconds, punch_hit_seconds, punch_duration_seconds, punch_cooldown_seconds,
		punch_damage, punch_run_damage, punch_full_speed, punch_speed_exponent, punch_base_impulse, punch_run_impulse, punch_base_stun, punch_run_stun,
		grab_radius, throw_speed, bomb_throw_elevation, idle_throw_speed, idle_throw_elevation,
		character_throw_elevation, throw_velocity_inherit_ratio, quick_throw_seconds, quick_throw_min_ratio, quick_throw_lift_speed,
		back_throw_speed, back_throw_elevation, carry_run_ratio, held_punch_knockout_seconds,
		hitstop_duration, camera_shake_max, padding_margin,
	]:
		if not is_finite(value) or value < 0.0:
			return false
	return run_speed >= walk_speed and held_escape_presses >= 1 \
		and bomb_throw_elevation <= 89.0 and character_throw_elevation <= 89.0


## How far the ball joint stretches down to jump (the original uses 0.3, N:3284). The rise grows
## with the square of the stretch.
func jump_push() -> float:
	return clampf(0.3 * sqrt(maxf(jump_height, 0.0) / 0.45), 0.0, 1.0) if is_finite(jump_height) else 0.0
