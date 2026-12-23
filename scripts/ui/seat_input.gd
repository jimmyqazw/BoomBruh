class_name SeatInput
extends RefCounted
## Menu input by seat (T-708): several people use one screen at once, each with their own keys or pad. read() turns
## an event into who did what, or {} when it is nobody's:
##   {device, seat (-1 for a device not in the room), move: Vector2i, button: &"punch" / &"jump" / &"bomb" / &"grab" / &""}
## A stick counts once per push and again only after it came back to the middle.

const PUSHED: float = 0.5
const LET_GO: float = 0.3
const MOVES: Dictionary[String, Vector2i] = {"move_left": Vector2i.LEFT, "move_right": Vector2i.RIGHT,
	"move_up": Vector2i.UP, "move_down": Vector2i.DOWN}
const BUTTONS: Array[StringName] = [&"punch", &"jump", &"bomb", &"grab"]

var _held: Dictionary[String, int] = {}


func read(event: InputEvent) -> Dictionary:
	if event is InputEventJoypadMotion:
		return _stick(event as InputEventJoypadMotion)
	if event.is_echo() or not event.is_pressed():
		return {}
	var device: StringName = InputHub.device_of_event(event)
	if device.is_empty() or device == InputHub.TOUCH:
		return {}
	var seat: int = InputHub.seat_of(device)
	var out: Dictionary = {"device": device, "seat": seat, "move": Vector2i.ZERO, "button": &""}
	if seat < 0:
		return out
	for move: String in MOVES:
		if event.is_action_pressed("p%d_%s" % [seat, move]):
			out["move"] = MOVES[move]
			return out
	for button: StringName in BUTTONS:
		if event.is_action_pressed("p%d_%s" % [seat, button]):
			out["button"] = button
			return out
	return {}


func _stick(motion: InputEventJoypadMotion) -> Dictionary:
	if motion.axis != JOY_AXIS_LEFT_X and motion.axis != JOY_AXIS_LEFT_Y:
		return {}
	var key: String = "%d:%d" % [motion.device, motion.axis]
	var push: int = 0
	if absf(motion.axis_value) >= PUSHED:
		push = 1 if motion.axis_value > 0.0 else -1
	elif absf(motion.axis_value) > LET_GO:
		return {}
	if _held.get(key, 0) == push:
		return {}
	_held[key] = push
	if push == 0:
		return {}
	var device: StringName = StringName(InputHub.PAD_PREFIX + str(motion.device))
	return {"device": device, "seat": InputHub.seat_of(device), "button": &"",
		"move": Vector2i(push, 0) if motion.axis == JOY_AXIS_LEFT_X else Vector2i(0, push)}
