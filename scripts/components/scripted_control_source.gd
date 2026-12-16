class_name ScriptedControlSource
extends ControlSource
## Commands set from code: AI brains, touch sticks, network or replay input.

var _move: Vector2 = Vector2.ZERO
var _run: float = 0.0
var _held: Dictionary[StringName, bool] = {}


func set_move(direction: Vector2) -> void:
	_move = ControlSource.clean_vector(direction)


func set_run(strength: float) -> void:
	_run = clampf(strength, 0.0, 1.0) if is_finite(strength) else 0.0


## Hold or release a button. Holding fires `press()` once on the rising edge.
func set_held(action: StringName, held: bool) -> void:
	var was: bool = _held.get(action, false)
	_held[action] = held
	if held and not was:
		press(action)


func release_all() -> void:
	_move = Vector2.ZERO
	_run = 0.0
	_held.clear()


func move_vector() -> Vector2:
	return _move


func run_strength() -> float:
	return _run


func is_held(action: StringName) -> bool:
	if action == MOVE:
		return _move != Vector2.ZERO
	if action == RUN:
		return _run > 0.0
	return _held.get(action, false)
