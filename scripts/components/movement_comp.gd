class_name MovementComponent
extends Node
## Passes its seat's ControlSource (keyboard, gamepad, touch or AI) to a SpazBody parent. All motion
## comes from the body's rolling ball; nothing here sets a speed.

signal control_changed(source: ControlSource)

const DEFAULT_FEEL: FeelConfig = preload("res://config/feel_config.tres")
const MAX_SPEED: float = 120.0
## Falls slower than this at touchdown (bumps, small steps) are not reported.
const LANDING_MIN_FALL: float = 1.5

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

var _body: SpazBody
var _control: ControlSource
var _seat_control: bool = true
var _jump_cooldown_left: float = 0.0


func _ready() -> void:
	# Before the body, so this step's input already drives this step's physics.
	process_physics_priority = -10
	_body = get_parent() as SpazBody
	if _control == null:
		_assign_control(ControlSource.for_seat(player_slot), true)
	set_physics_process(is_instance_valid(_body) and _body.is_inside_tree())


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
	if control.is_event_press(event, ControlSource.JUMP):
		_try_jump()


func _on_control_pressed(action: StringName) -> void:
	if action == ControlSource.JUMP and _can_move():
		_try_jump()


func _physics_process(delta: float) -> void:
	if not _can_move() or not is_finite(delta) or delta <= 0.0:
		return
	_jump_cooldown_left = maxf(0.0, _jump_cooldown_left - delta)
	if control.just_pressed(ControlSource.JUMP):
		_try_jump()
	_drive()
	if _body.touchdown_speed > 0.0:
		var fall: float = _body.touchdown_speed
		_body.touchdown_speed = 0.0
		if fall >= LANDING_MIN_FALL:
			EventBus.publish_landing(_body, fall)


## Turns the tuned speeds into ball spin: spin x radius is the ground speed, and the run gear adds
## speed in proportion to the current speed (N:3195-3225), so its factor is solved for the top speed.
func _drive() -> void:
	var direction: Vector2 = control.move_vector()
	_body.move_input = direction if direction.is_finite() else Vector2.ZERO
	var run: float = control.run_strength()
	_body.run_input = clampf(run, 0.0, 1.0) if is_finite(run) else 0.0
	var boost: float = _speed_multiplier()
	var shape: SpazBodyConfig = _body.config
	var walk: float = _limit(feel_config.walk_speed * boost, MAX_SPEED)
	var top: float = maxf(0.01, maxf(_limit(feel_config.run_speed * boost, MAX_SPEED), walk))
	_body.walk_spin = walk / shape.roller_radius
	_body.run_spin_add = (top - walk) / (shape.roller_radius * minf(1.0, top / shape.gear_up_speed))
	_body.jump_push = feel_config.jump_push()
	_body.ice_friction = _limit(feel_config.ice_friction, 1.0)
	_body.punch_extension = _limit(feel_config.punch_extension, 2.0)


func _try_jump() -> void:
	if _jump_cooldown_left > 0.0 or not _body.jump():
		return
	EventBus.publish_jump(_body)
	_jump_cooldown_left = _limit(feel_config.jump_cooldown, 10.0)


func _can_move() -> bool:
	return is_instance_valid(_body) and _body.is_inside_tree() and not _body.is_queued_for_deletion()


func _speed_multiplier() -> float:
	var status: StatusComponent = get_node_or_null("../Status") as StatusComponent
	return status.speed_multiplier() if is_instance_valid(status) and status.is_inside_tree() else 1.0


static func _limit(value: float, top: float) -> float:
	return clampf(value, 0.0, top) if is_finite(value) else 0.0
