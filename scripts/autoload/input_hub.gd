extends Node
## Every device that can play, and which seat each one plays (T-701). Autoload `InputHub`.
## Devices: each keyboard zone (config/input/ keyboard layouts, so several players share one keyboard), each gamepad
## (plugged in or out at any time) and the touch screen. Their ids: "kb:<layout>", "pad:<joy id>", "touch".
## The lobby asks `device_of_event()` who pressed, then `assign(seat, device)`: that seat's InputMap actions
## (p<seat>_move_up … p<seat>_bomb, read by ActionControlSource) are rebuilt from the device's layout, so the
## character reads the device directly, with no extra hop and no extra frame. Until a seat is assigned the
## project's default p1/p2 actions are left alone (tests and playgrounds keep working).

signal device_connected(device: StringName)
signal device_disconnected(device: StringName)
## A seat's device went away (a pad unplugged): the game may pause and ask for it.
signal seat_lost(seat: int, device: StringName)
## The device came back; the seat plays it again.
signal seat_restored(seat: int, device: StringName)
signal seats_changed

const TOUCH: StringName = &"touch"
const PAD_PREFIX: String = "pad:"
const KEYBOARD_PREFIX: String = "kb:"
const DEADZONE: float = 0.25

## Seat -> device id.
var _seats: Dictionary[int, StringName] = {}
## Seat -> its touch source, for touch seats.
var _touch: Dictionary[int, TouchControlSource] = {}
## Layout overrides per device (key settings), layout id -> layout.
var _custom: Dictionary[StringName, InputLayout] = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.joy_connection_changed.connect(_on_joy_changed)


## The input layouts in the catalog, keyboards first.
func layouts() -> Array[InputLayout]:
	var out: Array[InputLayout] = []
	for item: Resource in ContentCatalog.scan(ContentCatalog.FOLDERS[&"input"], "InputLayout"):
		var layout: InputLayout = item as InputLayout
		out.append(_custom.get(layout.layout_id, layout))
	return out


func layout(id: StringName) -> InputLayout:
	for item: InputLayout in layouts():
		if item.layout_id == id:
			return item
	return null


## Devices that could play right now: keyboard zones, connected pads, and touch on a touch screen.
func devices() -> Array[StringName]:
	var out: Array[StringName] = []
	for item: InputLayout in layouts():
		if item.kind == InputLayout.Kind.KEYBOARD:
			out.append(StringName(KEYBOARD_PREFIX + String(item.layout_id)))
	for joy: int in Input.get_connected_joypads():
		out.append(StringName(PAD_PREFIX + str(joy)))
	if DisplayServer.is_touchscreen_available():
		out.append(TOUCH)
	return out


## Which device an input event came from, or &"" for one no device plays (mouse, stray keys, small stick wobble).
func device_of_event(event: InputEvent) -> StringName:
	if event == null:
		return &""
	if event is InputEventKey:
		for item: InputLayout in layouts():
			if item.kind == InputLayout.Kind.KEYBOARD and item.owns(event):
				return StringName(KEYBOARD_PREFIX + String(item.layout_id))
		return &""
	if event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) < DEADZONE:
		return &""
	if event is InputEventJoypadButton or event is InputEventJoypadMotion:
		return StringName(PAD_PREFIX + str(event.device))
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		return TOUCH
	return &""


## Whether `event` is one of the buttons a seat plays with: in a match it belongs to the character, not to the menus.
func plays(event: InputEvent) -> bool:
	for seat: int in _seats:
		for action: StringName in InputLayout.ACTIONS:
			var name: StringName = _action_name(seat, action)
			if InputMap.has_action(name) and event.is_action(name):
				return true
	return false


## Whether `event` asks for the menu during a match: Esc, P or Start. A pad's B is "back" in menus but the bomb in a
## match, so it never does.
func asks_for_menu(event: InputEvent) -> bool:
	if event.is_echo() or plays(event):
		return false
	return event.is_action_pressed(&"ui_pause") or (event.is_action_pressed(&"ui_cancel") and not event is InputEventJoypadButton)


## A friendly name for menus: the layout's name or the pad's.
func device_name(device: StringName) -> String:
	var id: String = String(device)
	if id.begins_with(KEYBOARD_PREFIX):
		var item: InputLayout = layout(StringName(id.trim_prefix(KEYBOARD_PREFIX)))
		return item.title() if item != null else id
	if id.begins_with(PAD_PREFIX):
		var joy: int = id.trim_prefix(PAD_PREFIX).to_int()
		var pad: String = Input.get_joy_name(joy)
		return "手把 %d%s" % [joy + 1, "（%s）" % pad if not pad.is_empty() else ""]
	return "觸控" if device == TOUCH else id


## Let `device` play seat 1..8: the seat's actions now come from that device only. A device plays one seat at a
## time; false for an unknown device, a bad seat or a device already playing another seat.
func assign(seat: int, device: StringName) -> bool:
	if seat < 1 or seat > ControlSource.MAX_SEATS or device == &"":
		return false
	var other: int = seat_of(device)
	if other != -1 and other != seat:
		return false
	var item: InputLayout = _layout_for(device)
	if item == null:
		return false
	_seats[seat] = device
	_apply(seat, device, item)
	seats_changed.emit()
	return true


## The seat stops listening to its device; its actions are left empty.
func release(seat: int) -> void:
	if not _seats.has(seat):
		return
	_seats.erase(seat)
	_touch.erase(seat)
	_clear_actions(seat)
	seats_changed.emit()


func release_all() -> void:
	for seat: int in _seats.keys():
		release(seat)


func device_of(seat: int) -> StringName:
	return _seats.get(seat, &"")


## The seat a device plays, or -1.
func seat_of(device: StringName) -> int:
	for seat: int in _seats:
		if _seats[seat] == device:
			return seat
	return -1


func seats() -> Array[int]:
	var out: Array[int] = []
	out.assign(_seats.keys())
	out.sort()
	return out


## What a seat's character listens to: the InputMap actions, or the on-screen controls for a touch seat.
func control_source(seat: int) -> ControlSource:
	if _touch.has(seat):
		return _touch[seat]
	return ControlSource.for_seat(seat)


## Play a layout with different events (key settings). The seats on it are rebuilt at once.
func set_custom_layout(custom: InputLayout) -> void:
	if custom == null or not custom.is_valid():
		return
	_custom[custom.layout_id] = custom
	for seat: int in _seats:
		var item: InputLayout = _layout_for(_seats[seat])
		if item != null and item.layout_id == custom.layout_id:
			_apply(seat, _seats[seat], item)


## True when `layout_id` plays with changed keys.
func is_custom(layout_id: StringName) -> bool:
	return _custom.has(layout_id)


func clear_custom_layouts() -> void:
	_custom.clear()
	for seat: int in _seats:
		_apply(seat, _seats[seat], _layout_for(_seats[seat]))


func _layout_for(device: StringName) -> InputLayout:
	var id: String = String(device)
	if id.begins_with(KEYBOARD_PREFIX):
		return layout(StringName(id.trim_prefix(KEYBOARD_PREFIX)))
	for item: InputLayout in layouts():
		if id.begins_with(PAD_PREFIX) and item.kind == InputLayout.Kind.GAMEPAD:
			return item
		if device == TOUCH and item.kind == InputLayout.Kind.TOUCH:
			return item
	return null


func _apply(seat: int, device: StringName, item: InputLayout) -> void:
	_clear_actions(seat)
	_touch.erase(seat)
	if item == null:
		return
	if item.kind == InputLayout.Kind.TOUCH:
		_touch[seat] = TouchControlSource.new()
		return
	var joy: int = String(device).trim_prefix(PAD_PREFIX).to_int() if String(device).begins_with(PAD_PREFIX) else -1
	for action: StringName in InputLayout.ACTIONS:
		var name: StringName = _action_name(seat, action)
		if not InputMap.has_action(name):
			InputMap.add_action(name, DEADZONE)
		for bound: Variant in item.bindings.get(action, []):
			var event: InputEvent = (bound as InputEvent).duplicate() as InputEvent
			if event == null:
				continue
			if joy >= 0:
				event.device = joy
			InputMap.action_add_event(name, event)


func _clear_actions(seat: int) -> void:
	for action: StringName in InputLayout.ACTIONS:
		var name: StringName = _action_name(seat, action)
		if InputMap.has_action(name):
			InputMap.action_erase_events(name)


static func _action_name(seat: int, action: StringName) -> StringName:
	return StringName("p%d_%s" % [seat, action])


func _on_joy_changed(joy: int, connected: bool) -> void:
	var device: StringName = StringName(PAD_PREFIX + str(joy))
	var seat: int = seat_of(device)
	if connected:
		device_connected.emit(device)
		if seat != -1:
			_apply(seat, device, _layout_for(device))
			seat_restored.emit(seat, device)
	else:
		device_disconnected.emit(device)
		if seat != -1:
			seat_lost.emit(seat, device)
