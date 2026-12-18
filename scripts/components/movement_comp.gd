class_name MovementComponent
extends Node
## Drives a CharacterBody3D parent from its seat's ControlSource (keyboard, gamepad, touch or AI).

signal control_changed(source: ControlSource)

const DEFAULT_FEEL: FeelConfig = preload("res://config/feel_config.tres")
const MAX_SPEED: float = 120.0
const MAX_ACCELERATION: float = 120.0
const MAX_STEP_SECONDS: float = 0.05
## Falls slower than this at touchdown (steps, small hops off ledges) get no landing burst.
const LANDING_BOOST_MIN_FALL: float = 2.0

## Seat 1..8. Changing it swaps in that seat's InputMap source unless a custom control is set.
@export_range(1, 8) var player_slot: int = 1:
	set(value):
		player_slot = clampi(value, 1, ControlSource.MAX_SEATS)
		if _seat_control:
			_assign_control(ControlSource.for_seat(player_slot), true)

## Replace to drive this character from AI, touch or a replay. Null restores the seat's InputMap.
var control: ControlSource:
	get:
		if _control == null:
			_assign_control(ControlSource.for_seat(player_slot), true)
		return _control
	set(value):
		_assign_control(value if value != null else ControlSource.for_seat(player_slot), value == null)

@export var feel_config: FeelConfig = DEFAULT_FEEL:
	set(value):
		feel_config = value if is_instance_valid(value) and value.is_valid() else DEFAULT_FEEL

var _body: CharacterBody3D
var _control: ControlSource
var _seat_control: bool = true
var _jump_cooldown_left: float = 0.0
var _landing_boost_left: float = 0.0
## Ice floor factors (FeelConfig ice_traction / ice_drive, or the floor's ground_traction /
## ground_drive metadata): traction scales braking and turning, drive scales speeding up. Original
## ice keeps most of its push but hardly brakes: 4.9 m/s after 2.5 s, then a 5 m coast (T-398).
var _ground_traction: float = 1.0
var _ground_drive: float = 1.0
var _jump_started: bool = false
var _drive_staged: bool = false
var _drive_base: Vector2
var _staged_drive: Vector2
var _staged_direction: Vector2
## Characters block each other (ARCHITECTURE_CORE layer 3). Two capsules dropped onto almost the same
## spot (shared spawn pad, teleport) would push each other the same way forever and fly off together,
## so deep overlaps stop colliding until the two have eased apart to touching distance.
const CHARACTER_LAYER: int = 4
const DEEP_OVERLAP_FRACTION: float = 0.5
const SEPARATION_SPEED: float = 2.5
var _overlap_query: PhysicsShapeQueryParameters3D
var _overlap_radius: float = 0.0
var _ghosts: Array[CharacterBody3D] = []


func _ready() -> void:
	_body = get_parent() as CharacterBody3D
	if _control == null:
		_assign_control(ControlSource.for_seat(player_slot), true)
	set_physics_process(is_instance_valid(_body) and _body.is_inside_tree())
	if is_instance_valid(_body):
		for child: Node in _body.get_children():
			var collision := child as CollisionShape3D
			if collision != null and collision.shape is CapsuleShape3D:
				_overlap_radius = (collision.shape as CapsuleShape3D).radius
				_overlap_query = PhysicsShapeQueryParameters3D.new()
				_overlap_query.shape = collision.shape
				_overlap_query.collision_mask = CHARACTER_LAYER
				_overlap_query.exclude = [_body.get_rid()]
				break


func _assign_control(source: ControlSource, from_seat: bool) -> void:
	_seat_control = from_seat
	if source == _control:
		return
	if _control != null and _control.action_pressed.is_connected(_on_control_pressed):
		_control.action_pressed.disconnect(_on_control_pressed)
	_control = source
	_control.action_pressed.connect(_on_control_pressed)
	control_changed.emit(_control)


func _input(event: InputEvent) -> void:
	if event.is_echo() or not _can_move():
		return
	var source: ControlSource = control
	if source.is_event_press(event, ControlSource.JUMP):
		_try_jump(_gravity())
	if source.is_event_press(event, ControlSource.MOVE) or source.is_event_press(event, ControlSource.RUN):
		_stage_drive()


func _on_control_pressed(action: StringName) -> void:
	if not _can_move():
		return
	if action == ControlSource.JUMP:
		_try_jump(_gravity())
	elif action == ControlSource.MOVE or action == ControlSource.RUN:
		_stage_drive()


func _stage_drive() -> void:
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
	_landing_boost_left = maxf(0.0, _landing_boost_left - step)
	var gravity: float = _gravity()
	if control.just_pressed(ControlSource.JUMP):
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
	var was_airborne: bool = not _body.is_on_floor()
	var fall_speed: float = -_body.velocity.y
	_separate_overlaps(step)
	_body.move_and_slide()
	_ground_traction = 1.0
	_ground_drive = 1.0
	if _body.is_on_floor() and get_tree().has_group(&"ice_surfaces"):
		for index: int in _body.get_slide_collision_count():
			var contact: KinematicCollision3D = _body.get_slide_collision(index)
			var floor_body := contact.get_collider() as StaticBody3D
			if is_instance_valid(floor_body) and contact.get_normal().y >= 0.7:
				if floor_body.is_in_group(&"ice_surfaces"):
					_ground_traction = _unit(floor_body.get_meta(&"ground_traction", feel_config.ice_traction))
					_ground_drive = _unit(floor_body.get_meta(&"ground_drive", feel_config.ice_drive))
				break
	if was_airborne and _body.is_on_floor() and fall_speed > 0.0:
		if fall_speed >= LANDING_BOOST_MIN_FALL:
			_landing_boost_left = _positive_limit(feel_config.landing_boost_seconds, 1.0)
		EventBus.publish_landing(_body, fall_speed)


func _separate_overlaps(step: float) -> void:
	if _overlap_query == null or not is_finite(_overlap_radius) or _overlap_radius <= 0.0:
		return
	var contact: float = 2.0 * _overlap_radius
	var push := Vector3.ZERO
	for index: int in range(_ghosts.size() - 1, -1, -1):
		var other: CharacterBody3D = _ghosts[index]
		if not is_instance_valid(other) or not other.is_inside_tree():
			_ghosts.remove_at(index)
			continue
		var offset: Vector3 = _body.global_position - other.global_position
		if offset.length() >= contact or other.collision_layer & CHARACTER_LAYER == 0:
			_body.remove_collision_exception_with(other)
			_ghosts.remove_at(index)
			continue
		push += _away(offset, other) * (1.0 - offset.length() / contact)
	if _body.collision_layer & CHARACTER_LAYER != 0:
		_overlap_query.transform = _body.global_transform
		for hit: Dictionary in _body.get_world_3d().direct_space_state.intersect_shape(_overlap_query, 8):
			var other := hit.get(&"collider") as CharacterBody3D
			if other == null or _ghosts.has(other) or _body.get_collision_exceptions().has(other):
				continue
			var offset: Vector3 = _body.global_position - other.global_position
			if offset.length() < contact * DEEP_OVERLAP_FRACTION:
				_body.add_collision_exception_with(other)
				_ghosts.append(other)
				push += _away(offset, other)
	push.y = 0.0
	if push.is_finite() and push.length_squared() > 0.0:
		_body.move_and_collide(push.limit_length(1.0) * SEPARATION_SPEED * step)


## Horizontal direction away from another character; dead-centre overlaps split by instance id so
## the two bodies always pick opposite sides.
func _away(offset: Vector3, other: Node) -> Vector3:
	var flat := Vector3(offset.x, 0.0, offset.z)
	if flat.length_squared() > 0.0001:
		return flat.normalized()
	return Vector3.RIGHT if get_parent().get_instance_id() > other.get_instance_id() else Vector3.LEFT


func _can_move() -> bool:
	return is_instance_valid(_body) and _body.is_inside_tree() and not _body.is_queued_for_deletion()


func _gravity() -> float:
	return _positive_limit(-_body.get_gravity().y, MAX_ACCELERATION)


func _direction() -> Vector2:
	if _is_frozen():
		return Vector2.ZERO
	var direction: Vector2 = control.move_vector()
	return direction if direction.is_finite() else Vector2.ZERO


func _unit(value: Variant) -> float:
	var number: float = float(value) if value is float or value is int else 1.0
	return clampf(number, 0.01, 1.0) if is_finite(number) else 1.0


func _planar_velocity() -> Vector2:
	var planar: Vector2 = Vector2(_body.velocity.x, _body.velocity.z)
	if not planar.is_finite():
		return Vector2.ZERO
	return planar.clamp(Vector2.ONE * -MAX_SPEED, Vector2.ONE * MAX_SPEED).limit_length(MAX_SPEED)


func _drive(planar: Vector2, direction: Vector2, on_ground: bool, step: float) -> Vector2:
	var grip: float = step * (_ground_traction if on_ground else 1.0)
	if on_ground:
		step *= _ground_drive
	if not on_ground and direction == Vector2.ZERO:
		return planar
	if direction == Vector2.ZERO:
		var brake: float = _positive_limit(feel_config.brake_acceleration, MAX_ACCELERATION)
		return planar.move_toward(Vector2.ZERO, brake * grip)
	var run_strength: float = _positive_limit(control.run_strength(), 1.0)
	if _is_carrying():
		run_strength = minf(run_strength, _positive_limit(feel_config.carry_run_ratio, 1.0))
	var multiplier: float = _speed_multiplier()
	var walk: float = _positive_limit(feel_config.walk_speed * multiplier, MAX_SPEED)
	var speed: float = _positive_limit(lerpf(feel_config.walk_speed, feel_config.run_speed, run_strength) * multiplier, MAX_SPEED)
	var walk_accel: float = _positive_limit(feel_config.walk_acceleration, MAX_ACCELERATION)
	var boost: float = _positive_limit(feel_config.landing_acceleration, MAX_ACCELERATION) \
		if _landing_boost_left > 0.0 else 0.0
	if not on_ground:
		var air: float = _positive_limit(feel_config.air_control_ratio, 1.0)
		var air_accel: float = lerpf(walk_accel, _positive_limit(feel_config.run_acceleration, MAX_ACCELERATION), run_strength)
		return planar.move_toward(direction * speed, air_accel * air * step)
	var current: float = planar.length()
	# Walking, and the first stage of a run start: steer the whole vector with walk acceleration.
	if current <= walk or speed <= walk:
		return planar.move_toward(direction * speed, maxf(walk_accel, boost) * step)
	# Running past walk speed: the heading turns at turn_rate while the speed builds with the
	# slower second-stage acceleration, or drops back with the brake.
	var heading: Vector2 = planar / current
	var rate: float = _positive_limit(feel_config.turn_rate, MAX_ACCELERATION)
	if rate > 0.0:
		var turn: float = heading.angle_to(direction)
		if is_equal_approx(absf(turn), PI):
			turn = PI  # A straight reversal carves to the left.
		heading = heading.rotated(clampf(turn, -rate * grip, rate * grip))
	else:
		heading = direction.normalized()
	if speed > current:
		var push: float = maxf(_positive_limit(feel_config.run_acceleration, MAX_ACCELERATION), boost)
		return heading * move_toward(current, speed, push * step)
	return heading * move_toward(current, speed, _positive_limit(feel_config.brake_acceleration, MAX_ACCELERATION) * grip)


func _try_jump(gravity: float) -> void:
	if _is_frozen():
		return
	if _jump_started or _jump_cooldown_left > 0.0 or not _body.is_on_floor():
		return
	var jump_speed: float = clampf(feel_config.jump_speed(gravity), 0.0, MAX_SPEED)
	if jump_speed > 0.0:
		_body.velocity.y = jump_speed
		_jump_started = true
		EventBus.publish_jump(_body)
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
