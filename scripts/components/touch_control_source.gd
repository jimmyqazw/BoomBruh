class_name TouchControlSource
extends ControlSource
## A seat played on a touch screen (T-701): the on-screen stick sets the steering, the on-screen buttons press and
## hold. The touch controls call these; the character reacts in the same frame as with keys.

var _move: Vector2 = Vector2.ZERO
var _held: Dictionary[StringName, bool] = {}
var _fresh: Dictionary[StringName, bool] = {}


func set_move(value: Vector2) -> void:
	_move = ControlSource.clean_vector(value)


func move_vector() -> Vector2:
	return _move


## Like the keys: running is the run button or holding punch.
func run_strength() -> float:
	return 1.0 if _held.get(RUN, false) or _held.get(PUNCH, false) else 0.0


func hold(action: StringName, down: bool) -> void:
	if not action in [RUN, JUMP, PUNCH, GRAB, BOMB]:
		return
	var was: bool = _held.get(action, false)
	_held[action] = down
	if down and not was:
		_fresh[action] = true
		press(action)


func is_held(action: StringName) -> bool:
	return _move != Vector2.ZERO if action == MOVE else _held.get(action, false)


## A press is reported once to the physics-step poll, then forgotten.
func just_pressed(action: StringName) -> bool:
	if _fresh.get(action, false):
		_fresh.erase(action)
		return true
	return false


func release_all() -> void:
	_move = Vector2.ZERO
	_held.clear()
	_fresh.clear()
