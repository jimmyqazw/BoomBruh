class_name MovementComponent
extends Node
## Drives a CharacterBody3D parent using the selected local player's actions.

const DEFAULT_FEEL: FeelConfig = preload("res://config/feel_config.tres")
const MAX_SPEED: float = 120.0
const MAX_ACCELERATION: float = 120.0
const MAX_STEP_SECONDS: float = 0.05

@export_range(1, 2) var player_slot: int = 1:
	set(value):
		player_slot = clampi(value, 1, 2)
		_set_actions()

@export var feel_config: FeelConfig = DEFAULT_FEEL:
	set(value):
		feel_config = value if is_instance_valid(value) and value.is_valid() else DEFAULT_FEEL

var _body: CharacterBody3D
var _left: StringName
var _right: StringName
var _up: StringName
var _down: StringName
var _run: StringName
var _jump: StringName
var _jump_cooldown_left: float = 0.0
var _jump_started: bool = false
var _drive_staged: bool = false
var _drive_base: Vector2
var _staged_drive: Vector2
var _staged_direction: Vector2


func _ready() -> void:
	_body = get_parent() as CharacterBody3D
	_set_actions()
	set_physics_process(is_instance_valid(_body) and _body.is_inside_tree())


func _set_actions() -> void:
	var prefix: String = "p%d_" % player_slot
	_left = StringName(prefix + "move_left")
	_right = StringName(prefix + "move_right")
	_up = StringName(prefix + "move_up")
	_down = StringName(prefix + "move_down")
	_run = StringName(prefix + "run")
	_jump = StringName(prefix + "jump")


func _input(event: InputEvent) -> void:
	if event.is_echo() or not _can_move():
		return
	if event.is_action_pressed(_jump):
		_try_jump(_gravity())
	if not (event.is_action_pressed(_left) or event.is_action_pressed(_right)
			or event.is_action_pressed(_up) or event.is_action_pressed(_down)
			or event.is_action_pressed(_run)):
		return

	var step: float = _positive_limit(get_physics_process_delta_time(), MAX_STEP_SECONDS)
	var direction: Vector2 = _direction()
	if direction == Vector2.ZERO or step <= 0.0:
		return
	var planar: Vector2 = _planar_velocity()
	if not _drive_staged or not planar.is_equal_approx(_staged_drive):
		_drive_base = planar
	# Commit the response now, with a single acceleration budget for the upcoming step.
	_staged_drive = _drive(_drive_base, direction, _body.is_on_floor() and not _jump_started, step)
	_staged_direction = direction
	_drive_staged = true
	_body.velocity.x = _staged_drive.x
	_body.velocity.z = _staged_drive.y


func _physics_process(delta: float) -> void:
	if not _can_move() or not is_finite(delta) or delta <= 0.0:
		return
	var step: float = minf(delta, MAX_STEP_SECONDS)
	_jump_cooldown_left = maxf(0.0, _jump_cooldown_left - step)
	var gravity: float = _gravity()
	if Input.is_action_just_pressed(_jump):
		_try_jump(gravity)
	var on_ground: bool = _body.is_on_floor() and not _jump_started
	var vertical: float = _body.velocity.y if is_finite(_body.velocity.y) else 0.0
	# Integrate the first step at its midpoint to preserve the configured apex.
	vertical -= gravity * step * (0.5 if _jump_started else 1.0)
	_jump_started = false

	var direction: Vector2 = _direction()
	var planar: Vector2 = _planar_velocity()
	if _drive_staged and planar.is_equal_approx(_staged_drive):
		if direction == Vector2.ZERO:
			direction = _staged_direction
	else:
		planar = _drive(planar, direction, on_ground, step)
	_drive_staged = false

	if direction != Vector2.ZERO:
		var target_yaw: float = atan2(-direction.x, -direction.y)
		var damping: float = _positive_limit(feel_config.turn_damping, MAX_ACCELERATION)
		_body.rotation.y = lerp_angle(_body.rotation.y, target_yaw, 1.0 - exp(-damping * step))
	_body.velocity = Vector3(planar.x, clampf(vertical, -MAX_SPEED, MAX_SPEED), planar.y)
	_body.move_and_slide()


func _can_move() -> bool:
	return is_instance_valid(_body) and _body.is_inside_tree() and not _body.is_queued_for_deletion()


func _gravity() -> float:
	return _positive_limit(-_body.get_gravity().y, MAX_ACCELERATION)


func _direction() -> Vector2:
	if _is_frozen():
		return Vector2.ZERO
	var direction: Vector2 = Input.get_vector(_left, _right, _up, _down)
	return direction if direction.is_finite() else Vector2.ZERO


func _planar_velocity() -> Vector2:
	var planar: Vector2 = Vector2(_body.velocity.x, _body.velocity.z)
	if not planar.is_finite():
		return Vector2.ZERO
	return planar.clamp(Vector2.ONE * -MAX_SPEED, Vector2.ONE * MAX_SPEED).limit_length(MAX_SPEED)


func _drive(planar: Vector2, direction: Vector2, on_ground: bool, step: float) -> Vector2:
	if not on_ground and direction == Vector2.ZERO:
		return planar
	if direction == Vector2.ZERO:
		var brake: float = _positive_limit(feel_config.brake_acceleration, MAX_ACCELERATION)
		return planar.move_toward(Vector2.ZERO, brake * step)
	var run_strength: float = _positive_limit(Input.get_action_strength(_run), 1.0)
	if _is_carrying():
		run_strength = minf(run_strength, _positive_limit(feel_config.carry_run_ratio, 1.0))
	var speed: float = lerpf(feel_config.walk_speed, feel_config.run_speed, run_strength) * _speed_multiplier()
	var acceleration: float = lerpf(feel_config.walk_acceleration, feel_config.run_acceleration, run_strength)
	acceleration = _positive_limit(acceleration, MAX_ACCELERATION)
	if not on_ground:
		acceleration *= _positive_limit(feel_config.air_control_ratio, 1.0)
	return planar.move_toward(direction * _positive_limit(speed, MAX_SPEED), acceleration * step)


func _try_jump(gravity: float) -> void:
	if _is_frozen():
		return
	if _jump_started or _jump_cooldown_left > 0.0 or not _body.is_on_floor():
		return
	var jump_speed: float = clampf(feel_config.jump_speed(gravity), 0.0, MAX_SPEED)
	if jump_speed > 0.0:
		_body.velocity.y = jump_speed
		_jump_started = true
		var cooldown: float = feel_config.jump_cooldown
		_jump_cooldown_left = maxf(0.0, cooldown) if is_finite(cooldown) else DEFAULT_FEEL.jump_cooldown


func _positive_limit(value: float, limit: float) -> float:
	return clampf(value, 0.0, limit) if is_finite(value) else 0.0


func _is_carrying() -> bool:
	var carry: CarryComponent = get_node_or_null("../Carry") as CarryComponent
	return is_instance_valid(carry) and carry.is_inside_tree() and carry.held_body() != null


func _status() -> StatusComponent:
	var status: StatusComponent = get_node_or_null("../Status") as StatusComponent
	return status if is_instance_valid(status) and status.is_inside_tree() else null


func _is_frozen() -> bool:
	var status: StatusComponent = _status()
	return status != null and status.is_frozen()


func _speed_multiplier() -> float:
	var status: StatusComponent = _status()
	return status.speed_multiplier() if status != null else 1.0
