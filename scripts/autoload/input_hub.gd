extends Node
## InputHub (T-701): one place that knows which device drives which seat.
##
## Devices: two keyboard zones (the keys of the InputMap actions `p1_*` and `p2_*`), any number of
## gamepads (hot-plugged, joined by pressing a button), and one touch pad (virtual stick + buttons).
## Each seat 1..8 has one stable ControlSource from `seat_source()`. Swapping, unplugging or
## replugging the device behind a seat never replaces that object, so characters keep their source.
##
## Latency: device presses reach characters in the same `_input` call that delivers the event
## (`is_event_press`), exactly like the InputMap source. The hub only reads; it never consumes or
## delays an event. Touch is a pushed source: `press()` reaches the character before it returns.
## `action_pressed(seat, action)` repeats every press for menus and HUD; gameplay must not listen to
## it as well, or the press would act twice.

signal device_joined(seat: int, kind: StringName, device_id: int)
## The device left its seat. `unplugged` keeps the seat for the same pad to come back.
signal device_left(seat: int, kind: StringName, device_id: int, unplugged: bool)
signal device_rejoined(seat: int, kind: StringName, device_id: int)
signal pad_connection_changed(device_id: int, connected: bool)
signal action_pressed(seat: int, action: StringName)

const KEYBOARD: StringName = &"keyboard"
const JOYPAD: StringName = &"joypad"
const TOUCH: StringName = &"touch"
const KEYBOARD_ZONES: int = 2
const MAX_PAD_ID: int = 1024
const STICK_DEADZONE: float = 0.2
const TRIGGER_PRESS: float = 0.5
## A stick push this far counts as a press that joins a pad (resting drift does not).
const JOIN_STICK: float = 0.6
const BUTTON_ACTIONS: Array[StringName] = [
	ControlSource.JUMP, ControlSource.PUNCH, ControlSource.GRAB, ControlSource.BOMB, ControlSource.RUN,
]
## Godot's standard (SDL) layout, the same buttons the InputMap gives pads: south jumps, east drops
## a bomb, west punches, north grabs. Shoulders and triggers run, like the original's pad setup.
const PAD_BUTTONS: Dictionary[StringName, Array] = {
	&"jump": [JOY_BUTTON_A],
	&"bomb": [JOY_BUTTON_B],
	&"punch": [JOY_BUTTON_X],
	&"grab": [JOY_BUTTON_Y],
	&"run": [JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER],
}
const PAD_RUN_AXES: Array[int] = [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]
const PAD_DPAD: Array[int] = [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]
const TOUCH_BUTTON_ORDER: Array[StringName] = [&"punch", &"jump", &"bomb", &"grab"]
## Touch stick: a drag this many pixels from where the finger landed is full deflection.
const TOUCH_STICK_RADIUS_PX: float = 90.0
const TOUCH_RUN_AT: float = 0.95

## A press from a device without a seat takes the lowest free seat.
var auto_join: bool = true
## Read screen touches as the virtual stick (left half) and the four buttons (right half).
var touch_screen_enabled: bool = DisplayServer.is_touchscreen_available()

var _seats: Array[SeatSource] = []
var _keyboards: Array[KeyboardReader] = []
var _pads: Dictionary[int, JoypadReader] = {}
var _touch: TouchReader
var _trigger_down: Dictionary[int, bool] = {}
var _edge_event: int = 0
var _edge_result: bool = false
var _press_frames: Dictionary[int, int] = {}
var _stick_finger: int = -1
var _stick_origin: Vector2 = Vector2.ZERO
var _button_fingers: Dictionary[int, StringName] = {}


func _init() -> void:
	for seat: int in range(1, ControlSource.MAX_SEATS + 1):
		_seats.append(SeatSource.new(seat, self))
	for zone: int in range(1, KEYBOARD_ZONES + 1):
		_keyboards.append(KeyboardReader.new(zone))
	_touch = TouchReader.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	refresh_bindings()
	for device: int in Input.get_connected_joypads():
		_pad(device, true)
	if not Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.connect(_on_joy_connection_changed)


func _exit_tree() -> void:
	if Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.disconnect(_on_joy_connection_changed)


# --- Seats --------------------------------------------------------------------------------------

## The seat's stable source (keyboard, pad or touch, whichever joins it). Outside 1..8, an inert one.
func seat_source(seat: int) -> ControlSource:
	if seat < 1 or seat > _seats.size():
		return ScriptedControlSource.new()
	return _seats[seat - 1]


## Puts a device on a seat and returns the seat, or 0 when the device is unknown or every seat is
## taken. `seat` picks a free seat; 0 means a pad's old seat if it kept one, else the lowest free.
func join(kind: StringName, device_id: int, seat: int = 0) -> int:
	var reader: DeviceReader = _reader(kind, device_id)
	if reader == null:
		return 0
	var current: int = seat_of(kind, device_id)
	if current > 0:
		return current
	var target: int = 0
	if seat >= 1 and seat <= _seats.size() and _seats[seat - 1].reader == null:
		target = seat
	if target == 0:
		target = _kept_seat(reader)
	if target == 0:
		target = _free_seat()
	if target == 0:
		return 0
	_seats[target - 1].attach(reader)
	device_joined.emit(target, kind, device_id)
	return target


## Frees a seat; its source goes quiet until another device joins it.
func leave(seat: int) -> void:
	if seat < 1 or seat > _seats.size():
		return
	var source: SeatSource = _seats[seat - 1]
	var reader: DeviceReader = source.reader
	if reader == null:
		return
	source.attach(null)
	source.kept_key = ""
	_clear_presses(seat)
	device_left.emit(seat, reader.kind, reader.id, false)


func leave_all() -> void:
	for seat: int in range(1, _seats.size() + 1):
		leave(seat)
		_seats[seat - 1].kept_key = ""


## The seat a device drives, 0 if none.
func seat_of(kind: StringName, device_id: int) -> int:
	for source: SeatSource in _seats:
		if source.reader != null and source.reader.kind == kind and source.reader.id == device_id:
			return source.seat
	return 0


func joined_seats() -> Array[int]:
	var seats: Array[int] = []
	for source: SeatSource in _seats:
		if source.reader != null:
			seats.append(source.seat)
	return seats


## {kind, id, connected} for a seat, empty when nobody sits there.
func seat_device(seat: int) -> Dictionary:
	if seat < 1 or seat > _seats.size() or _seats[seat - 1].reader == null:
		return {}
	var reader: DeviceReader = _seats[seat - 1].reader
	return {"kind": reader.kind, "id": reader.id, "connected": reader.connected}


func connected_pads() -> Array[int]:
	var ids: Array[int] = []
	for device: int in _pads:
		if _pads[device].connected:
			ids.append(device)
	ids.sort()
	return ids


## Re-reads the keyboard zones from the InputMap. Call after rebinding keys.
func refresh_bindings() -> void:
	for reader: KeyboardReader in _keyboards:
		reader.rebuild()


# --- Touch (virtual stick and buttons) ---------------------------------------------------------

## Stick from a touch UI, x right and y toward the camera; length 0..1. Joins the touch pad.
func touch_set_stick(direction: Vector2) -> void:
	var seat: int = _touch_seat()
	_touch.stick = ControlSource.clean_vector(direction)
	_touch.run = 1.0 if _touch.stick.length() >= TOUCH_RUN_AT else 0.0
	if seat > 0 and _touch.stick != Vector2.ZERO:
		_seats[seat - 1].press(ControlSource.MOVE)


## Hold or release a touch button (jump, punch, grab, bomb, run). Rising edges press at once.
func touch_set_button(action: StringName, held: bool) -> void:
	if action not in BUTTON_ACTIONS:
		return
	var seat: int = _touch_seat()
	var was: bool = _touch.held.get(action, false)
	_touch.held[action] = held
	if held and not was and seat > 0:
		_record_press(seat, action)
		_seats[seat - 1].press(action)
		action_pressed.emit(seat, action)


func touch_release_all() -> void:
	_touch.stick = Vector2.ZERO
	_touch.run = 0.0
	_touch.held.clear()
	_stick_finger = -1
	_button_fingers.clear()


# --- Event routing -------------------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if event == null:
		return
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if touch_screen_enabled:
			_route_touch(event)
		return
	var reader: DeviceReader = _event_reader(event)
	if reader == null:
		return
	if event is InputEventJoypadMotion:
		_update_trigger(event as InputEventJoypadMotion)
	var seat: int = seat_of(reader.kind, reader.id)
	if seat == 0:
		if auto_join and _joins(reader, event):
			join(reader.kind, reader.id)
		return
	for action: StringName in BUTTON_ACTIONS:
		if reader.is_event_press(event, action):
			_record_press(seat, action)
			action_pressed.emit(seat, action)
	if not (event is InputEventJoypadMotion) and reader.is_event_press(event, ControlSource.MOVE):
		action_pressed.emit(seat, ControlSource.MOVE)


func _event_reader(event: InputEvent) -> DeviceReader:
	if event is InputEventKey or event is InputEventAction:
		for reader: KeyboardReader in _keyboards:
			if reader.owns(event):
				return reader
		return null
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return _pad(event.device, true)
	return null


func _joins(reader: DeviceReader, event: InputEvent) -> bool:
	if event.is_echo():
		return false
	if event is InputEventJoypadMotion:
		var motion: InputEventJoypadMotion = event as InputEventJoypadMotion
		return is_finite(motion.axis_value) and absf(motion.axis_value) >= JOIN_STICK \
			and motion.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]
	if event is InputEventJoypadButton:
		return (event as InputEventJoypadButton).pressed
	return reader.is_event_press(event, ControlSource.MOVE) or BUTTON_ACTIONS.any(
		func(action: StringName) -> bool: return reader.is_event_press(event, action))


func _route_touch(event: InputEvent) -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size if is_inside_tree() else Vector2.ZERO
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var touch: InputEventScreenTouch = event as InputEventScreenTouch
	var drag: InputEventScreenDrag = event as InputEventScreenDrag
	var finger: int = touch.index if touch != null else drag.index
	var at: Vector2 = touch.position if touch != null else drag.position
	if not at.is_finite():
		return
	if touch != null and not touch.pressed:
		if finger == _stick_finger:
			_stick_finger = -1
			touch_set_stick(Vector2.ZERO)
		elif _button_fingers.has(finger):
			touch_set_button(_button_fingers[finger], false)
			_button_fingers.erase(finger)
		return
	if touch != null:
		if at.x < size.x * 0.5:
			if _stick_finger < 0:
				_stick_finger = finger
				_stick_origin = at
		else:
			var action: StringName = _touch_button_at(at, size)
			_button_fingers[finger] = action
			touch_set_button(action, true)
		return
	if finger == _stick_finger:
		touch_set_stick((at - _stick_origin) / TOUCH_STICK_RADIUS_PX)


## The four buttons sit in a diamond around the right half's centre: punch left, jump down,
## bomb right, grab up (the original's touch layout).
func _touch_button_at(at: Vector2, size: Vector2) -> StringName:
	var offset: Vector2 = at - Vector2(size.x * 0.75, size.y * 0.6)
	if absf(offset.x) >= absf(offset.y):
		return &"punch" if offset.x < 0.0 else &"bomb"
	return &"grab" if offset.y < 0.0 else &"jump"


# --- Devices -------------------------------------------------------------------------------------

func _on_joy_connection_changed(device: int, connected: bool) -> void:
	var reader: JoypadReader = _pad(device, connected)
	if reader == null:
		return
	if connected:
		reader.connected = true
		reader.guid = _guid(device)
		pad_connection_changed.emit(device, true)
		var kept: int = _kept_seat(reader)
		if kept > 0:
			_seats[kept - 1].attach(reader)
			device_rejoined.emit(kept, JOYPAD, device)
		return
	reader.connected = false
	pad_connection_changed.emit(device, false)
	var seat: int = seat_of(JOYPAD, device)
	if seat > 0:
		var source: SeatSource = _seats[seat - 1]
		source.attach(null)
		source.kept_key = reader.key()
		_clear_presses(seat)
		device_left.emit(seat, JOYPAD, device, true)
	_pads.erase(device)


func _pad(device: int, create: bool) -> JoypadReader:
	if device < 0 or device > MAX_PAD_ID:
		return null
	if not _pads.has(device):
		if not create:
			return null
		var reader: JoypadReader = JoypadReader.new(device, self)
		reader.guid = _guid(device)
		_pads[device] = reader
	return _pads[device]


func _guid(device: int) -> String:
	# Simulated pads (tests, remote play) are not in the engine's list and have no guid.
	var guid: String = Input.get_joy_guid(device) if device in Input.get_connected_joypads() else ""
	return guid if not guid.is_empty() else "device-%d" % device


func _reader(kind: StringName, device_id: int) -> DeviceReader:
	match kind:
		KEYBOARD:
			return _keyboards[device_id - 1] if device_id >= 1 and device_id <= _keyboards.size() else null
		JOYPAD:
			return _pad(device_id, true)
		TOUCH:
			return _touch if device_id == 0 else null
	return null


func _touch_seat() -> int:
	var seat: int = seat_of(TOUCH, 0)
	if seat == 0 and auto_join:
		seat = join(TOUCH, 0)
	return seat


## A seat kept for this pad since it was unplugged (same pad model and port order).
func _kept_seat(reader: DeviceReader) -> int:
	for source: SeatSource in _seats:
		if source.reader == null and not source.kept_key.is_empty() and source.kept_key == reader.key():
			return source.seat
	return 0


func _free_seat() -> int:
	for source: SeatSource in _seats:
		if source.reader == null and source.kept_key.is_empty():
			return source.seat
	for source: SeatSource in _seats:
		if source.reader == null:
			source.kept_key = ""
			return source.seat
	return 0


## Rising edge of an analog trigger, answered once per event no matter who asks first.
func trigger_edge(event: InputEventJoypadMotion) -> bool:
	if event == null:
		return false
	if event.get_instance_id() != _edge_event:
		_update_trigger(event)
	return _edge_result


func _update_trigger(event: InputEventJoypadMotion) -> void:
	if event.get_instance_id() == _edge_event or event.axis not in PAD_RUN_AXES:
		return
	_edge_event = event.get_instance_id()
	var key: int = event.device * 16 + event.axis
	var was: bool = _trigger_down.get(key, false)
	var now: bool = is_finite(event.axis_value) and event.axis_value >= TRIGGER_PRESS
	_trigger_down[key] = now
	_edge_result = now and not was


func _record_press(seat: int, action: StringName) -> void:
	_press_frames[_press_key(seat, action)] = Engine.get_process_frames()


func pressed_this_frame(seat: int, action: StringName) -> bool:
	return _press_frames.get(_press_key(seat, action), -1) == Engine.get_process_frames()


func _clear_presses(seat: int) -> void:
	for action: StringName in BUTTON_ACTIONS:
		_press_frames.erase(_press_key(seat, action))


func _press_key(seat: int, action: StringName) -> int:
	return seat * 16 + maxi(BUTTON_ACTIONS.find(action), 0)


# --- Sources and readers -------------------------------------------------------------------------

## The stable per-seat source characters hold. It forwards to whatever device sits there now.
class SeatSource extends ControlSource:
	var seat: int
	var reader: DeviceReader
	## Set while an unplugged pad may come back to this seat.
	var kept_key: String = ""
	var _hub: WeakRef

	func _init(seat_number: int, hub: Node) -> void:
		seat = seat_number
		_hub = weakref(hub)

	func attach(device: DeviceReader) -> void:
		reader = device
		kept_key = ""

	func _live() -> bool:
		return reader != null and reader.connected

	func move_vector() -> Vector2:
		return ControlSource.clean_vector(reader.move_vector()) if _live() else Vector2.ZERO

	func run_strength() -> float:
		if not _live():
			return 0.0
		var strength: float = reader.run_strength()
		return clampf(strength, 0.0, 1.0) if is_finite(strength) else 0.0

	func is_held(action: StringName) -> bool:
		return _live() and reader.is_held(action)

	func just_pressed(action: StringName) -> bool:
		var hub: Node = _hub.get_ref() as Node
		return _live() and is_instance_valid(hub) and hub.pressed_this_frame(seat, action)

	func is_event_press(event: InputEvent, action: StringName) -> bool:
		return _live() and event != null and not event.is_echo() and reader.is_event_press(event, action)


class DeviceReader extends RefCounted:
	var kind: StringName
	var id: int
	var connected: bool = true

	func key() -> String:
		return "%s:%d" % [kind, id]

	func move_vector() -> Vector2:
		return Vector2.ZERO

	func run_strength() -> float:
		return 0.0

	func is_held(_action: StringName) -> bool:
		return false

	func is_event_press(_event: InputEvent, _action: StringName) -> bool:
		return false


## One keyboard zone: the keys bound to `p<zone>_*` in the InputMap (rebindable at runtime).
class KeyboardReader extends DeviceReader:
	const MOVES: Array[String] = ["move_up", "move_down", "move_left", "move_right"]
	var _keys: Dictionary[String, Array] = {}
	var _actions: Dictionary[String, StringName] = {}

	func _init(zone: int) -> void:
		kind = KEYBOARD
		id = zone

	func rebuild() -> void:
		_keys.clear()
		_actions.clear()
		var names: Array[String] = MOVES.duplicate()
		for action: StringName in BUTTON_ACTIONS:
			names.append(String(action))
		for name: String in names:
			var action: StringName = StringName("p%d_%s" % [id, name])
			_actions[name] = action
			var keys: Array[InputEventKey] = []
			if InputMap.has_action(action):
				for bound: InputEvent in InputMap.action_get_events(action):
					if bound is InputEventKey:
						keys.append(bound as InputEventKey)
			_keys[name] = keys

	func owns(event: InputEvent) -> bool:
		if event is InputEventAction:
			return String((event as InputEventAction).action).begins_with("p%d_" % id)
		for keys: Array in _keys.values():
			for bound: InputEventKey in keys:
				if _same_key(bound, event as InputEventKey):
					return true
		return false

	func move_vector() -> Vector2:
		var x: float = _strength("move_right") - _strength("move_left")
		var y: float = _strength("move_down") - _strength("move_up")
		return Vector2(x, y)

	func run_strength() -> float:
		return _strength("run")

	func is_held(action: StringName) -> bool:
		if action == ControlSource.MOVE:
			return move_vector() != Vector2.ZERO
		return _strength(String(action)) > 0.0

	func is_event_press(event: InputEvent, action: StringName) -> bool:
		if action == ControlSource.MOVE:
			for name: String in MOVES:
				if _pressed(event, name):
					return true
			return false
		return _pressed(event, String(action))

	func _pressed(event: InputEvent, name: String) -> bool:
		if event is InputEventAction:
			return _actions.has(name) and event.is_action_pressed(_actions[name])
		var key: InputEventKey = event as InputEventKey
		if key == null or not key.pressed or key.echo:
			return false
		for bound: InputEventKey in _keys.get(name, []):
			if _same_key(bound, key):
				return true
		return false

	func _strength(name: String) -> float:
		for bound: InputEventKey in _keys.get(name, []):
			if bound.physical_keycode != KEY_NONE and Input.is_physical_key_pressed(bound.physical_keycode):
				return 1.0
			if bound.physical_keycode == KEY_NONE and bound.keycode != KEY_NONE and Input.is_key_pressed(bound.keycode):
				return 1.0
		return 0.0

	static func _same_key(bound: InputEventKey, key: InputEventKey) -> bool:
		if key == null:
			return false
		if bound.physical_keycode != KEY_NONE:
			return bound.physical_keycode == key.physical_keycode
		return bound.keycode != KEY_NONE and bound.keycode == key.keycode


class JoypadReader extends DeviceReader:
	var guid: String = ""
	var _hub: WeakRef

	func _init(device: int, hub: Node) -> void:
		kind = JOYPAD
		id = device
		_hub = weakref(hub)

	func key() -> String:
		return "%s:%s" % [kind, guid]

	func move_vector() -> Vector2:
		var stick: Vector2 = Vector2(Input.get_joy_axis(id, JOY_AXIS_LEFT_X), Input.get_joy_axis(id, JOY_AXIS_LEFT_Y))
		if not stick.is_finite() or stick.length() < STICK_DEADZONE:
			stick = Vector2.ZERO
		var pad: Vector2 = Vector2(
			_button(JOY_BUTTON_DPAD_RIGHT) - _button(JOY_BUTTON_DPAD_LEFT),
			_button(JOY_BUTTON_DPAD_DOWN) - _button(JOY_BUTTON_DPAD_UP))
		return ControlSource.clean_vector(stick + pad)

	func run_strength() -> float:
		var strength: float = 0.0
		for button: int in PAD_BUTTONS[ControlSource.RUN]:
			strength = maxf(strength, _button(button))
		for axis: int in PAD_RUN_AXES:
			var value: float = Input.get_joy_axis(id, axis)
			if is_finite(value) and value >= STICK_DEADZONE:
				strength = maxf(strength, value)
		return clampf(strength, 0.0, 1.0)

	func is_held(action: StringName) -> bool:
		if action == ControlSource.MOVE:
			return move_vector() != Vector2.ZERO
		if action == ControlSource.RUN:
			return run_strength() >= STICK_DEADZONE
		for button: int in PAD_BUTTONS.get(action, []):
			if Input.is_joy_button_pressed(id, button):
				return true
		return false

	func is_event_press(event: InputEvent, action: StringName) -> bool:
		if event == null or event.device != id:
			return false
		var button: InputEventJoypadButton = event as InputEventJoypadButton
		if button != null:
			if not button.pressed:
				return false
			if action == ControlSource.MOVE:
				return button.button_index in PAD_DPAD
			return button.button_index in PAD_BUTTONS.get(action, [])
		var motion: InputEventJoypadMotion = event as InputEventJoypadMotion
		if motion == null or not is_finite(motion.axis_value):
			return false
		if action == ControlSource.MOVE:
			return motion.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y] \
				and absf(motion.axis_value) >= STICK_DEADZONE
		if action == ControlSource.RUN and motion.axis in PAD_RUN_AXES:
			var hub: Node = _hub.get_ref() as Node
			return is_instance_valid(hub) and hub.trigger_edge(motion)
		return false

	func _button(button: int) -> float:
		return 1.0 if Input.is_joy_button_pressed(id, button) else 0.0


class TouchReader extends DeviceReader:
	var stick: Vector2 = Vector2.ZERO
	var run: float = 0.0
	var held: Dictionary[StringName, bool] = {}

	func _init() -> void:
		kind = TOUCH
		id = 0

	func move_vector() -> Vector2:
		return stick

	func run_strength() -> float:
		return maxf(run, 1.0 if held.get(ControlSource.RUN, false) else 0.0)

	func is_held(action: StringName) -> bool:
		if action == ControlSource.MOVE:
			return stick != Vector2.ZERO
		if action == ControlSource.RUN:
			return run_strength() > 0.0
		return held.get(action, false)

