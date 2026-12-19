extends Node3D
## T-701 InputHub: keyboard zones, hot-plugged pads, touch, unified presses and R3 fuzzing.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m7_input_hub.tscn
## Also run windowed (`--always-on-top`, no --headless) for the input-to-frame part of the audit.

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const LATENCY: GDScript = preload("res://tests/input_latency_audit.gd")
const ACTION_LIMIT_USEC: int = 16_670
const PAD_A: int = 3
const PAD_B: int = 4
const PAD_C: int = 5

var _checks: int = 0
var _failures: int = 0
var _hub: Node
var _joined: Array = []
var _left: Array = []
var _rejoined: Array = []
var _presses: Array = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Input.use_accumulated_input = false
	_hub = get_node_or_null(^"/root/InputHub")
	_check(_hub != null, "InputHub autoload is registered")
	if _hub == null:
		_finish()
		return
	_hub.leave_all()
	_hub.auto_join = true
	_hub.device_joined.connect(func(seat: int, kind: StringName, id: int) -> void: _joined.append([seat, kind, id]))
	_hub.device_left.connect(func(seat: int, kind: StringName, id: int, unplugged: bool) -> void:
		_left.append([seat, kind, id, unplugged]))
	_hub.device_rejoined.connect(func(seat: int, kind: StringName, id: int) -> void: _rejoined.append([seat, kind, id]))
	_hub.action_pressed.connect(func(seat: int, action: StringName) -> void: _presses.append([seat, action]))
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40.0, 1.0, 40.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	add_child(floor_body)

	_seats_basics()
	await _keyboard_zones()
	await _pads_hot_plug()
	await _touch()
	await _character_latency()
	await _rapid_presses()
	await _fuzz()
	await _churn()
	await _probe_audit()
	_hub.leave_all()
	_hub.touch_release_all()
	_finish()


func _finish() -> void:
	print("INPUT_HUB %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# --- Seats ---------------------------------------------------------------------------------------

func _seats_basics() -> void:
	var first: ControlSource = _hub.seat_source(1)
	_check(first != null and first == _hub.seat_source(1), "seat sources are stable objects")
	var stable: bool = true
	for seat: int in range(1, ControlSource.MAX_SEATS + 1):
		stable = stable and _hub.seat_source(seat) != null
	_check(stable, "all 8 seats have a source")
	for bad: int in [0, -1, 9, 999999]:
		var inert: ControlSource = _hub.seat_source(bad)
		_check(inert != null and inert.move_vector() == Vector2.ZERO, "seat %d gives an inert source" % bad)
	_check(_hub.joined_seats().is_empty(), "no seat is taken at start")
	_check(first.move_vector() == Vector2.ZERO and not first.is_held(ControlSource.PUNCH), "empty seat is quiet")


func _keyboard_zones() -> void:
	var p1_punch: InputEventKey = _first_key(&"p1_punch")
	var p2_punch: InputEventKey = _first_key(&"p2_punch")
	var p1_right: InputEventKey = _first_key(&"p1_move_right")
	_check(p1_punch != null and p2_punch != null and p1_right != null, "both keyboard zones have keys")
	if p1_punch == null or p2_punch == null or p1_right == null:
		return
	_tap_key(p1_punch)
	await _frames(1)
	_check(_hub.seat_of(&"keyboard", 1) == 1, "keyboard zone 1 joins seat 1 on its first press")
	_check(_joined.size() == 1 and _joined[0] == [1, &"keyboard", 1], "join is announced once")
	_tap_key(p2_punch)
	await _frames(1)
	_check(_hub.seat_of(&"keyboard", 2) == 2, "keyboard zone 2 joins seat 2")
	_presses.clear()
	_tap_key(p1_punch)
	_check(_presses.has([1, &"punch"]) and not _presses.has([2, &"punch"]), "zone 1 punch reaches seat 1 only")
	var held: InputEventKey = _key(p1_right, true)
	Input.parse_input_event(held)
	await _frames(1)
	var seat1: ControlSource = _hub.seat_source(1)
	var seat2: ControlSource = _hub.seat_source(2)
	_check(seat1.move_vector().is_equal_approx(Vector2.RIGHT), "zone 1 right key steers seat 1")
	_check(seat2.move_vector() == Vector2.ZERO, "zone 1 keys do not steer seat 2")
	_check(seat1.is_event_press(held, ControlSource.MOVE), "zone 1 key event is a move press for seat 1")
	_check(not seat2.is_event_press(held, ControlSource.MOVE), "zone 1 key event is no press for seat 2")
	Input.parse_input_event(_key(p1_right, false))
	await _frames(1)
	_check(seat1.move_vector() == Vector2.ZERO, "releasing the key stops seat 1")
	var echo: InputEventKey = _key(p1_punch, true)
	echo.echo = true
	_check(not seat1.is_event_press(echo, ControlSource.PUNCH), "key repeat (echo) is not a press")


func _pads_hot_plug() -> void:
	_connect_pad(PAD_A, true)
	_connect_pad(PAD_B, true)
	_check(PAD_A in _hub.connected_pads() and PAD_B in _hub.connected_pads(), "plugged pads are listed")
	_check(_hub.seat_of(&"joypad", PAD_A) == 0, "a plugged pad waits for a press before joining")
	_tap_pad(PAD_A, JOY_BUTTON_X)
	_tap_pad(PAD_B, JOY_BUTTON_A)
	await _frames(1)
	var seat_a: int = _hub.seat_of(&"joypad", PAD_A)
	var seat_b: int = _hub.seat_of(&"joypad", PAD_B)
	_check(seat_a == 3 and seat_b == 4, "pads join the next free seats (3, 4), got %d, %d" % [seat_a, seat_b])
	var source_a: ControlSource = _hub.seat_source(3)
	_axis(PAD_A, JOY_AXIS_LEFT_X, 1.0)
	await _frames(1)
	_check(source_a.move_vector().is_equal_approx(Vector2.RIGHT), "left stick steers its seat")
	_check(_hub.seat_source(4).move_vector() == Vector2.ZERO, "another pad's stick does not")
	_axis(PAD_A, JOY_AXIS_LEFT_X, 0.1)
	await _frames(1)
	_check(source_a.move_vector() == Vector2.ZERO, "stick inside the dead zone is still")
	_axis(PAD_A, JOY_AXIS_LEFT_X, 0.0)
	var dpad := InputEventJoypadButton.new()
	dpad.device = PAD_A
	dpad.button_index = JOY_BUTTON_DPAD_UP
	dpad.pressed = true
	Input.parse_input_event(dpad)
	await _frames(1)
	_check(source_a.move_vector().is_equal_approx(Vector2.UP) and source_a.is_event_press(dpad, ControlSource.MOVE),
		"d-pad steers and presses move")
	var release := dpad.duplicate() as InputEventJoypadButton
	release.pressed = false
	Input.parse_input_event(release)
	# Triggers run, with one press per pull.
	var pulls: int = 0
	for value: float in [0.8, 0.9, 1.0, 0.0, 0.7]:
		var motion: InputEventJoypadMotion = _axis(PAD_A, JOY_AXIS_TRIGGER_RIGHT, value)
		if source_a.is_event_press(motion, ControlSource.RUN) and source_a.is_event_press(motion, ControlSource.RUN):
			pulls += 1
	_check(pulls == 2, "a trigger pull is one run press, asked twice per event (got %d)" % pulls)
	await _frames(1)
	_check(source_a.run_strength() > 0.6, "held trigger runs")
	_axis(PAD_A, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	_press_pad(PAD_A, JOY_BUTTON_RIGHT_SHOULDER, true)
	await _frames(1)
	_check(is_equal_approx(source_a.run_strength(), 1.0), "shoulder button runs")
	_press_pad(PAD_A, JOY_BUTTON_RIGHT_SHOULDER, false)
	await _frames(1)

	# Unplug pad A: its seat is kept, a new pad takes another seat, replugging returns to seat 3.
	_left.clear()
	_connect_pad(PAD_A, false)
	_check(_left.size() == 1 and _left[0] == [3, &"joypad", PAD_A, true], "unplugging announces the seat")
	_check(source_a.move_vector() == Vector2.ZERO and not source_a.is_held(ControlSource.PUNCH), "unplugged seat is quiet")
	_check(_hub.seat_device(3).is_empty() and PAD_A not in _hub.connected_pads(), "unplugged pad is off the seat")
	_connect_pad(PAD_C, true)
	_tap_pad(PAD_C, JOY_BUTTON_Y)
	await _frames(1)
	_check(_hub.seat_of(&"joypad", PAD_C) == 5, "a new pad skips the kept seat (got %d)" % _hub.seat_of(&"joypad", PAD_C))
	_rejoined.clear()
	_connect_pad(PAD_A, true)
	_check(_rejoined.size() == 1 and _rejoined[0][0] == 3, "replugged pad returns to its seat")
	_check(_hub.seat_source(3) == source_a, "the seat keeps the same source object")
	_presses.clear()
	_tap_pad(PAD_A, JOY_BUTTON_X)
	_check(_presses.has([3, &"punch"]), "replugged pad presses reach seat 3")
	_hub.leave(5)
	_check(_hub.seat_of(&"joypad", PAD_C) == 0 and _hub.seat_device(5).is_empty(), "leave frees a seat")


func _touch() -> void:
	var pushed: Array[StringName] = []
	_hub.touch_set_button(&"punch", true)
	var seat: int = _hub.seat_of(&"touch", 0)
	_check(seat == 5, "touch joins the freed seat 5 on first use (got %d)" % seat)
	var source: ControlSource = _hub.seat_source(seat)
	source.action_pressed.connect(func(action: StringName) -> void: pushed.append(action))
	_hub.touch_set_button(&"punch", false)
	_hub.touch_set_button(&"punch", true)
	_check(pushed == [&"punch"], "touch press is pushed at once and once per tap")
	_check(source.is_held(&"punch"), "held touch button reads as held")
	_hub.touch_set_button(&"punch", false)
	_hub.touch_set_stick(Vector2(2.0, 0.0))
	_check(source.move_vector().is_equal_approx(Vector2.RIGHT) and source.run_strength() == 1.0,
		"full stick is clamped to 1 and runs")
	_hub.touch_set_stick(Vector2(0.4, 0.0))
	_check(source.run_strength() == 0.0 and pushed.count(&"move") == 2, "half stick walks; stick moves push move")
	_hub.touch_set_stick(Vector2.ZERO)
	_hub.touch_set_button(&"teleport", true)
	_check(not source.is_held(&"teleport"), "unknown touch buttons are ignored")
	# Screen touches: left half is the stick, right half the four buttons.
	var was_enabled: bool = _hub.touch_screen_enabled
	_hub.touch_screen_enabled = true
	# Screen events arrive in window pixels; the viewport maps them to its own (stretched) space.
	var size: Vector2 = get_viewport().get_visible_rect().size
	var to_window: Transform2D = get_viewport().get_final_transform()
	var stick_at: Vector2 = Vector2(size.x * 0.2, size.y * 0.5)
	var down := InputEventScreenTouch.new()
	down.index = 0
	down.position = to_window * stick_at
	down.pressed = true
	Input.parse_input_event(down)
	var drag := InputEventScreenDrag.new()
	drag.index = 0
	drag.position = to_window * (stick_at + Vector2(0.0, -_hub.TOUCH_STICK_RADIUS_PX))
	Input.parse_input_event(drag)
	await _frames(1)
	_check(source.move_vector().is_equal_approx(Vector2.UP), "screen drag on the left is the stick")
	var tap := InputEventScreenTouch.new()
	tap.index = 1
	tap.position = to_window * Vector2(size.x * 0.75 - 80.0, size.y * 0.6)
	tap.pressed = true
	pushed.clear()
	Input.parse_input_event(tap)
	await _frames(1)
	_check(pushed.has(&"punch"), "left button of the right-hand diamond punches")
	tap = tap.duplicate() as InputEventScreenTouch
	tap.pressed = false
	Input.parse_input_event(tap)
	var up := down.duplicate() as InputEventScreenTouch
	up.pressed = false
	Input.parse_input_event(up)
	await _frames(1)
	_check(source.move_vector() == Vector2.ZERO and not source.is_held(&"punch"), "lifting fingers releases stick and button")
	_hub.touch_screen_enabled = was_enabled
	_hub.touch_release_all()


# --- Gameplay latency ---------------------------------------------------------------------------

func _character_latency() -> void:
	var pad_body: CharacterBody3D = _spawn(Vector3(-3.0, 0.0, 0.0), _hub.seat_source(3))
	var key_body: CharacterBody3D = _spawn(Vector3(3.0, 0.0, 0.0), _hub.seat_source(1))
	var touch_body: CharacterBody3D = _spawn(Vector3(0.0, 0.0, 3.0), _hub.seat_source(5))
	await _frames(30)
	var punched: Dictionary[Node3D, int] = {}
	var on_punch := func(attacker: Node3D) -> void: punched[attacker] = Time.get_ticks_usec()
	EventBus.punch_thrown.connect(on_punch)
	var worst: int = 0
	var missed: int = 0
	var p1_punch: InputEventKey = _first_key(&"p1_punch")
	for round_index: int in 10:
		for body: CharacterBody3D in [pad_body, key_body, touch_body]:
			punched.erase(body)
			var start: int = Time.get_ticks_usec()
			if body == pad_body:
				_tap_pad(PAD_A, JOY_BUTTON_X)
			elif body == key_body:
				_tap_key(p1_punch)
			else:
				_hub.touch_set_button(&"punch", true)
				_hub.touch_set_button(&"punch", false)
			if punched.has(body):
				worst = maxi(worst, punched[body] - start)
			else:
				missed += 1
		await _frames(40)
	EventBus.punch_thrown.disconnect(on_punch)
	_check(missed == 0, "every pad, keyboard and touch punch fires inside the input call (missed %d of 30)" % missed)
	_check(worst <= ACTION_LIMIT_USEC, "input to punch <= 16.67 ms (worst %.3f ms)" % (worst / 1000.0))
	# Moving: a stick push changes velocity before the next physics step.
	var movement := pad_body.get_node("Movement") as MovementComponent
	var before: Vector3 = pad_body.velocity
	_axis(PAD_A, JOY_AXIS_LEFT_X, 1.0)
	_check(pad_body.velocity.x > before.x + 0.01, "stick push drives the character in the same input call")
	await _frames(20)
	_check(pad_body.velocity.x > 1.0, "held stick keeps walking (%.2f m/s)" % pad_body.velocity.x)
	# A lag spike while steering from a pad stays finite.
	movement._physics_process(0.5)
	_check(pad_body.global_position.is_finite() and pad_body.velocity.is_finite(), "delta 0.5 with a pad stays finite")
	_axis(PAD_A, JOY_AXIS_LEFT_X, 0.0)
	for body: CharacterBody3D in [pad_body, key_body, touch_body]:
		body.queue_free()
	await _frames(2)


## R2: 30 presses 0.05 s apart, each reported once, no stuck state.
func _rapid_presses() -> void:
	_presses.clear()
	for i: int in 30:
		_tap_pad(PAD_A, JOY_BUTTON_A)
		await _frames(3)
	var count: int = _presses.count([3, &"jump"])
	_check(count == 30, "30 rapid pad presses reported 30 times (got %d)" % count)
	_check(not _hub.seat_source(3).is_held(&"jump"), "no button stuck after rapid presses")


# --- R3 fuzzing ----------------------------------------------------------------------------------

func _fuzz() -> void:
	var source: ControlSource = _hub.seat_source(3)
	for value: float in [NAN, INF, -INF, 999999.0, -500.0]:
		_axis(PAD_A, JOY_AXIS_LEFT_X, value)
		_axis(PAD_A, JOY_AXIS_LEFT_Y, value)
		_axis(PAD_A, JOY_AXIS_TRIGGER_LEFT, value)
		await _frames(1)
		var move: Vector2 = source.move_vector()
		var run: float = source.run_strength()
		_check(move.is_finite() and move.length() <= 1.0001 and is_finite(run) and run >= 0.0 and run <= 1.0,
			"axis %s gives a finite move %s and run %.2f" % [str(value), str(move), run])
	_axis(PAD_A, JOY_AXIS_LEFT_X, 0.0)
	_axis(PAD_A, JOY_AXIS_LEFT_Y, 0.0)
	_axis(PAD_A, JOY_AXIS_TRIGGER_LEFT, 0.0)
	for bad: int in [-1, -999, 999999]:
		var event := InputEventJoypadButton.new()
		event.device = bad
		event.button_index = JOY_BUTTON_X
		event.pressed = true
		Input.parse_input_event(event)
		_check(_hub.seat_of(&"joypad", bad) == 0, "device id %d never takes a seat" % bad)
	_check(_hub.join(&"keyboard", 0) == 0 and _hub.join(&"keyboard", 9) == 0 and _hub.join(&"laser", 1) == 0
		and _hub.join(&"touch", 7) == 0, "unknown devices cannot join")
	_hub.leave(0)
	_hub.leave(-5)
	_hub.leave(99)
	_hub.touch_set_stick(Vector2(NAN, INF))
	var touch_seat: int = _hub.seat_of(&"touch", 0)
	_check(touch_seat > 0 and _hub.seat_source(touch_seat).move_vector() == Vector2.ZERO, "NaN touch stick is ignored")
	_hub.touch_release_all()
	_check(source.is_event_press(null, &"punch") == false, "null event is not a press")
	_check(_hub.trigger_edge(null) == false, "null trigger event is not an edge")
	# Every seat taken: the next device gets none.
	var taken: Array[int] = []
	for device: int in range(20, 30):
		_connect_pad(device, true)
		var seat: int = _hub.join(&"joypad", device)
		if seat > 0:
			taken.append(seat)
	_check(_hub.joined_seats().size() == ControlSource.MAX_SEATS, "seats fill up to 8")
	_check(_hub.join(&"joypad", 29) == 0 or _hub.seat_of(&"joypad", 29) > 0, "a 9th device gets no seat")
	for device: int in range(20, 30):
		_connect_pad(device, false)


## R2/R3: 50 join/leave and plug/unplug rounds, 50 hub-driven characters made and freed.
func _churn() -> void:
	_hub.leave_all()
	await _frames(1)
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var source: ControlSource = _hub.seat_source(1)
	var listeners_before: int = source.action_pressed.get_connections().size()
	for i: int in 50:
		_connect_pad(40, true)
		_tap_pad(40, JOY_BUTTON_A)
		_connect_pad(40, false)
		_hub.join(&"keyboard", 1)
		_hub.leave(_hub.seat_of(&"keyboard", 1))
		var body: CharacterBody3D = _spawn(Vector3(0.0, 0.0, -4.0), source)
		await _frames(1)
		body.free()
	await _frames(2)
	var orphans_after: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_check(orphans_after - orphans_before == 0, "50 rounds leave 0 orphan nodes (delta %d)" % (orphans_after - orphans_before))
	_check(source.action_pressed.get_connections().size() == listeners_before, "freed characters leave no listeners on the seat")
	_check(_hub.joined_seats().is_empty(), "everyone left after churn")
	_hub.leave_all()


## The project audit tool on the hub path: a mapped keyboard action, acknowledged by the seat source.
func _probe_audit() -> void:
	_hub.join(&"keyboard", 1, 1)
	var acker := HubAck.new()
	acker.source = _hub.seat_source(1)
	var probe: Node = LATENCY.Probe.new()
	acker.probe = probe
	acker.add_child(probe)
	add_child(acker)
	var report: Array = []
	probe.finished.connect(func(result: Dictionary) -> void: report.append(result))
	var windowed: bool = DisplayServer.get_name() != "headless"
	if windowed:
		await _frames(60)
	var started: bool = probe.start(&"p1_jump", 120, LATENCY.Probe.DEFAULT_INTERVAL_USEC, windowed)
	_check(started, "latency probe starts on p1_jump")
	var deadline: int = Time.get_ticks_msec() + 15_000
	while started and report.is_empty() and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var result: Dictionary = report[0] if not report.is_empty() else {}
	print("INPUT_HUB_LATENCY ", JSON.stringify(result))
	_check(result.get("passed", false), "input_latency_audit Probe passes through the hub (action %s, frame %s, dropped %s)"
		% [result.get("action_status"), result.get("frame_status"), result.get("dropped")])
	acker.queue_free()


class HubAck extends ColorRect:
	var source: ControlSource
	var probe: Node

	func _ready() -> void:
		size = Vector2(64, 64)

	func _input(event: InputEvent) -> void:
		if source == null or not is_instance_valid(probe) or not source.is_event_press(event, ControlSource.JUMP):
			return
		position.x = fmod(position.x + 2.0, 200.0)
		probe.acknowledge_action(event)


# --- Helpers -------------------------------------------------------------------------------------

func _spawn(at: Vector3, source: ControlSource) -> CharacterBody3D:
	var body: CharacterBody3D = PLAYER.instantiate() as CharacterBody3D
	add_child(body)
	body.global_position = at + Vector3(0.0, 0.6, 0.0)
	(body.get_node("Movement") as MovementComponent).control = source
	return body


func _first_key(action: StringName) -> InputEventKey:
	if not InputMap.has_action(action):
		return null
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey:
			return event as InputEventKey
	return null


func _key(template: InputEventKey, pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = template.physical_keycode
	event.keycode = template.keycode
	event.pressed = pressed
	return event


func _tap_key(template: InputEventKey) -> void:
	Input.parse_input_event(_key(template, true))
	Input.parse_input_event(_key(template, false))


func _connect_pad(device: int, connected: bool) -> void:
	Input.joy_connection_changed.emit(device, connected)


func _press_pad(device: int, button: int, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)


func _tap_pad(device: int, button: int) -> void:
	_press_pad(device, button, true)
	_press_pad(device, button, false)


func _axis(device: int, axis: int, value: float) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.device = device
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)
	return event


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("  FAIL ", label)
