extends Node
## T-701: InputHub. Which device pressed, seats bound to devices (keyboard zones, pads, touch), pads coming and going,
## custom keys, bad arguments, and that a bound press reaches the seat's actions with no frame of delay.
##   godot --headless --path . res://tests/test_input_hub.tscn

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	InputHub.release_all()
	_devices()
	_no_conflicts()
	await _keyboard_seat()
	await _pad_seats()
	_touch_seat()
	_pad_unplugged()
	await _custom_keys()
	_extremes()
	await _churn()
	InputHub.release_all()
	InputHub.clear_custom_layouts()
	print("T-701 INPUT HUB %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _devices() -> void:
	var layouts: Array[InputLayout] = InputHub.layouts()
	_check(layouts.size() == 4 and layouts[0].layout_id == &"keyboard_main", "four layouts from config/input/, main keyboard first")
	_check(InputHub.device_of_event(_key(KEY_W)) == &"kb:keyboard_main", "W is the main keyboard zone")
	_check(InputHub.device_of_event(_key(KEY_KP_8)) == &"kb:keyboard_numpad", "numpad 8 is the numpad zone")
	_check(InputHub.device_of_event(_key(KEY_F12)) == &"", "a key no zone uses is nobody's")
	_check(InputHub.device_of_event(_button(3, JOY_BUTTON_A)) == &"pad:3", "a pad button names its pad")
	_check(InputHub.device_of_event(_axis(1, JOY_AXIS_LEFT_X, 0.1)) == &"", "stick wobble under the deadzone is nobody's")
	_check(InputHub.device_of_event(InputEventMouseButton.new()) == &"" and InputHub.device_of_event(null) == &"", "mouse and null are nobody's")
	_check(InputHub.device_name(&"kb:keyboard_numpad") == "鍵盤（數字鍵盤）" and InputHub.device_name(&"pad:0").begins_with("手把 1"), "device names for menus")


## A keyboard zone on seat 3: its keys move seat 3 in the same frame, the other zone does not.
func _keyboard_seat() -> void:
	_check(InputHub.assign(3, &"kb:keyboard_numpad"), "numpad zone takes seat 3")
	_check(ControlSource.for_seat(3) is ActionControlSource and (ControlSource.for_seat(3) as ActionControlSource).is_bound(), "seat 3 now has bound actions")
	Input.parse_input_event(_key(KEY_KP_4, true))
	Input.flush_buffered_events()
	_check(Input.is_action_pressed(&"p3_move_left") and InputHub.control_source(3).move_vector().x < -0.5, "numpad 4 moves seat 3 left with no frame of delay")
	Input.parse_input_event(_key(KEY_KP_4, false))
	Input.parse_input_event(_key(KEY_A, true))
	Input.flush_buffered_events()
	_check(not Input.is_action_pressed(&"p3_move_left"), "the main zone's keys do not move seat 3")
	Input.parse_input_event(_key(KEY_A, false))
	Input.flush_buffered_events()
	_check(not InputHub.assign(4, &"kb:keyboard_numpad"), "one device plays one seat")
	_check(InputHub.seat_of(&"kb:keyboard_numpad") == 3 and InputHub.device_of(3) == &"kb:keyboard_numpad", "seat and device look each other up")
	InputHub.release(3)
	_check(InputMap.action_get_events(&"p3_move_left").is_empty() and InputHub.seat_of(&"kb:keyboard_numpad") == -1, "release empties the seat")
	await get_tree().process_frame


## Two pads on two seats: each listens to its own pad only.
func _pad_seats() -> void:
	_check(InputHub.assign(4, &"pad:2") and InputHub.assign(5, &"pad:6"), "pads 2 and 6 take seats 4 and 5")
	Input.parse_input_event(_button(6, JOY_BUTTON_A, true))
	Input.flush_buffered_events()
	_check(Input.is_action_pressed(&"p5_jump") and not Input.is_action_pressed(&"p4_jump"), "pad 6's A jumps seat 5 only")
	Input.parse_input_event(_button(6, JOY_BUTTON_A, false))
	Input.parse_input_event(_axis(2, JOY_AXIS_LEFT_X, 1.0))
	Input.flush_buffered_events()
	_check(InputHub.control_source(4).move_vector().x > 0.5 and InputHub.control_source(5).move_vector() == Vector2.ZERO, "pad 2's stick steers seat 4 only")
	Input.parse_input_event(_axis(2, JOY_AXIS_LEFT_X, 0.0))
	Input.flush_buffered_events()
	await get_tree().process_frame


## Touch: the on-screen controls push into the seat's source.
func _touch_seat() -> void:
	_check(InputHub.assign(6, &"touch"), "touch takes seat 6")
	var touch: TouchControlSource = InputHub.control_source(6) as TouchControlSource
	_check(touch != null, "a touch seat gets a TouchControlSource")
	if touch == null:
		return
	var pressed: Array[StringName] = []
	touch.action_pressed.connect(func(a: StringName) -> void: pressed.append(a))
	touch.set_move(Vector2(3, 0))
	touch.hold(&"bomb", true)
	touch.hold(&"bomb", true)
	_check(is_equal_approx(touch.move_vector().length(), 1.0) and pressed == [&"bomb"] and touch.just_pressed(&"bomb") and not touch.just_pressed(&"bomb"), "stick clamped, a held button presses once")
	touch.hold(&"punch", true)
	_check(touch.run_strength() == 1.0, "holding punch runs, as on keys")
	touch.set_move(Vector2(NAN, 1))
	_check(touch.move_vector() == Vector2.ZERO, "a NaN stick is ignored")
	touch.release_all()
	InputHub.release(6)


## A pad pulled out: the seat is reported lost, kept, and plays again when the pad comes back.
func _pad_unplugged() -> void:
	var lost: Array[int] = []
	var back: Array[int] = []
	var on_lost := func(seat: int, _d: StringName) -> void: lost.append(seat)
	var on_back := func(seat: int, _d: StringName) -> void: back.append(seat)
	InputHub.seat_lost.connect(on_lost)
	InputHub.seat_restored.connect(on_back)
	InputHub._on_joy_changed(2, false)
	_check(lost == [4] and InputHub.device_of(4) == &"pad:2", "unplugging pad 2 reports seat 4 lost and keeps the seat")
	InputHub._on_joy_changed(2, true)
	_check(back == [4] and not InputMap.action_get_events(&"p4_jump").is_empty(), "plugging it back restores seat 4")
	InputHub._on_joy_changed(9, false)
	_check(lost == [4], "a pad nobody plays changes nothing")
	InputHub.seat_lost.disconnect(on_lost)
	InputHub.seat_restored.disconnect(on_back)
	InputHub.release(4)
	InputHub.release(5)


## Different keys for a layout take effect at once on the seats using it.
func _custom_keys() -> void:
	InputHub.assign(7, &"kb:keyboard_main")
	var custom: InputLayout = InputHub.layout(&"keyboard_main").duplicate(true) as InputLayout
	custom.bindings[&"jump"] = [_key(KEY_B)]
	InputHub.set_custom_layout(custom)
	Input.parse_input_event(_key(KEY_B, true))
	Input.flush_buffered_events()
	_check(Input.is_action_pressed(&"p7_jump"), "the new jump key works at once")
	Input.parse_input_event(_key(KEY_B, false))
	Input.parse_input_event(_key(KEY_K, true))
	Input.flush_buffered_events()
	_check(not Input.is_action_pressed(&"p7_jump"), "the old one no longer jumps")
	Input.parse_input_event(_key(KEY_K, false))
	Input.flush_buffered_events()
	var broken: InputLayout = custom.duplicate(true) as InputLayout
	broken.bindings.erase(&"bomb")
	InputHub.set_custom_layout(broken)
	_check(InputHub.layout(&"keyboard_main").bindings.has(&"bomb"), "a layout missing an action is refused")
	InputHub.clear_custom_layouts()
	_check(InputHub.layout(&"keyboard_main").bindings[&"jump"].size() == 1 and (InputHub.layout(&"keyboard_main").bindings[&"jump"][0] as InputEventKey).physical_keycode == KEY_K, "clearing goes back to the shipped keys")
	InputHub.release(7)
	await get_tree().process_frame


## No key or button does two things, within a layout, between two people on one keyboard, or with the menu's own keys.
func _no_conflicts() -> void:
	var main: InputLayout = InputHub.layout(&"keyboard_main")
	var want: Dictionary = {&"move_up": KEY_W, &"move_left": KEY_A, &"move_down": KEY_S, &"move_right": KEY_D, &"run": KEY_SHIFT, &"punch": KEY_J, &"bomb": KEY_I, &"jump": KEY_K, &"grab": KEY_L}
	for action: StringName in want:
		_check((main.bindings[action][0] as InputEventKey).physical_keycode == want[action], "%s is on %s" % [action, OS.get_keycode_string(want[action])])
	var keys: Dictionary = {}
	for layout: InputLayout in InputHub.layouts():
		var here: Dictionary = {}
		for action: StringName in layout.bindings:
			for event: InputEvent in layout.bindings[action]:
				var id: String = str(GameSettings.encode(event))
				if layout.layout_id != &"keyboard_numpad":   # there every action key also runs, as in the original
					_check(not here.has(id), "%s: %s does one thing (%s)" % [layout.layout_id, id, action])
				here[id] = action
				_check(layout.kind != InputLayout.Kind.KEYBOARD or not keys.has(id) or keys[id] == layout.layout_id, "%s belongs to one keyboard zone" % id)
				keys[id] = layout.layout_id
				_check(not event.is_action(&"ui_pause") and (event is InputEventJoypadButton or not event.is_action(&"ui_cancel")), "%s does not open the menu" % id)
	for action: StringName in InputLayout.ACTIONS:
		var shipped: Array = InputMap.action_get_events(StringName("p1_%s" % action)).filter(func(e: InputEvent) -> bool: return e is InputEventKey).map(func(e: InputEvent) -> Dictionary: return GameSettings.encode(e))
		_check(shipped == main.bindings[action].map(func(e: InputEvent) -> Dictionary: return GameSettings.encode(e)), "project.godot's p1_%s is the same" % action)
	InputHub.assign(2, &"pad:0")
	InputHub.assign(3, &"kb:keyboard_main")
	_check(not InputHub.asks_for_menu(_button(0, JOY_BUTTON_B)) and not InputHub.asks_for_menu(_button(1, JOY_BUTTON_B)), "B is the bomb, not the menu")
	_check(InputHub.asks_for_menu(_button(0, JOY_BUTTON_START)) and InputHub.asks_for_menu(_key(KEY_ESCAPE)) and InputHub.asks_for_menu(_key(KEY_P)), "Start, Esc and P open the menu")
	InputHub.release_all()


func _extremes() -> void:
	var refused: bool = not InputHub.assign(0, &"kb:keyboard_main") and not InputHub.assign(9, &"kb:keyboard_main") \
		and not InputHub.assign(-5, &"pad:0") and not InputHub.assign(1, &"") and not InputHub.assign(1, &"kb:nope") \
		and not InputHub.assign(1, &"garbage")
	_check(refused, "bad seats and unknown devices are refused")
	InputHub.release(99)
	InputHub.set_custom_layout(null)
	_check(InputHub.seats().is_empty(), "nothing bound after the refusals")


## Binding and releasing 20 times leaves exactly one layout's worth of events, and the project's p1/p2 untouched.
func _churn() -> void:
	var p1_before: int = InputMap.action_get_events(&"p1_jump").size()
	for i: int in 20:
		InputHub.assign(2, &"pad:%d" % (i % 3))
		InputHub.assign(2, &"pad:%d" % (i % 3))
		InputHub.release(2)
		InputHub.assign(2, &"kb:keyboard_numpad")
	var expected: int = InputHub.layout(&"keyboard_numpad").bindings[&"jump"].size()
	_check(InputMap.action_get_events(&"p2_jump").size() == expected, "20 rebinds leave one layout's events (%d)" % InputMap.action_get_events(&"p2_jump").size())
	InputHub.release(2)
	_check(InputMap.action_get_events(&"p1_jump").size() == p1_before, "seat 1's project keys untouched while it is not assigned")
	await get_tree().process_frame


func _key(code: Key, down: bool = true) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	return event


func _button(device: int, button: JoyButton, down: bool = true) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = button
	event.pressed = down
	return event


func _axis(device: int, axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.device = device
	event.axis = axis
	event.axis_value = value
	return event


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL ", what)
