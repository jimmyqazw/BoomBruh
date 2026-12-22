class_name ActionControlSource
extends ControlSource
## Reads the InputMap actions `p<seat>_move_left` … `p<seat>_bomb` (keyboard, gamepad).

var seat: int
var _names: Dictionary[StringName, StringName] = {}
var _left: StringName
var _right: StringName
var _up: StringName
var _down: StringName
var _bound: bool


func _init(seat_number: int = 1) -> void:
	seat = clampi(seat_number, 1, MAX_SEATS)
	var prefix: String = "p%d_" % seat
	_left = StringName(prefix + "move_left")
	_right = StringName(prefix + "move_right")
	_up = StringName(prefix + "move_up")
	_down = StringName(prefix + "move_down")
	for action: StringName in [RUN, JUMP, PUNCH, GRAB, BOMB]:
		_names[action] = StringName(prefix + String(action))
	_bound = InputMap.has_action(_left) and InputMap.has_action(_right) \
		and InputMap.has_action(_up) and InputMap.has_action(_down)
	for name: StringName in _names.values():
		_bound = _bound and InputMap.has_action(name)


func is_bound() -> bool:
	return _bound


func move_vector() -> Vector2:
	if not _bound:
		return Vector2.ZERO
	return ControlSource.clean_vector(Input.get_vector(_left, _right, _up, _down))


## Holding punch runs as well, like the original's "hold any button to run" (the press still
## throws its one punch).
func run_strength() -> float:
	if not _bound:
		return 0.0
	if Input.is_action_pressed(_names[PUNCH]):
		return 1.0
	var strength: float = Input.get_action_strength(_names[RUN])
	return clampf(strength, 0.0, 1.0) if is_finite(strength) else 0.0


func is_held(action: StringName) -> bool:
	if not _bound:
		return false
	if action == MOVE:
		return move_vector() != Vector2.ZERO
	return _names.has(action) and Input.is_action_pressed(_names[action])


func just_pressed(action: StringName) -> bool:
	return _bound and _names.has(action) and Input.is_action_just_pressed(_names[action])


func is_event_press(event: InputEvent, action: StringName) -> bool:
	if not _bound or event == null or event.is_echo():
		return false
	if action == MOVE:
		return event.is_action_pressed(_left) or event.is_action_pressed(_right) \
			or event.is_action_pressed(_up) or event.is_action_pressed(_down)
	return _names.has(action) and event.is_action_pressed(_names[action])
