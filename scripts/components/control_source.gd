class_name ControlSource
extends RefCounted
## Where one seat's commands come from. Keyboard, gamepad, touch and AI share this interface.
## Device sources answer `is_event_press()` inside `_input`; pushed sources (AI, touch, replays)
## call `press()`, which reaches the character through `action_pressed` in the same frame.

signal action_pressed(action: StringName)

const MOVE: StringName = &"move"
const RUN: StringName = &"run"
const JUMP: StringName = &"jump"
const PUNCH: StringName = &"punch"
const GRAB: StringName = &"grab"
const BOMB: StringName = &"bomb"
const MAX_SEATS: int = 8


## Planar steering, x right and y toward the camera, length 0..1.
func move_vector() -> Vector2:
	return Vector2.ZERO


## 0 walks, 1 runs at full speed.
func run_strength() -> float:
	return 0.0


func is_held(_action: StringName) -> bool:
	return false


## Polled once per physics step as a fallback for presses that skipped `_input`.
func just_pressed(_action: StringName) -> bool:
	return false


## True when this device event is a fresh press of `action` for this seat.
func is_event_press(_event: InputEvent, _action: StringName) -> bool:
	return false


## Pushed sources report a press. Movement, punch and carry react before this returns.
func press(action: StringName) -> void:
	if action in [MOVE, RUN, JUMP, PUNCH, GRAB, BOMB]:
		action_pressed.emit(action)


## Keyboard and gamepad actions from the InputMap for seats 1..8, an inert source otherwise.
static func for_seat(seat: int) -> ControlSource:
	var actions: ActionControlSource = ActionControlSource.new(clampi(seat, 1, MAX_SEATS))
	return actions if actions.is_bound() else ScriptedControlSource.new()


static func clean_vector(value: Vector2) -> Vector2:
	return value.limit_length(1.0) if value.is_finite() else Vector2.ZERO
