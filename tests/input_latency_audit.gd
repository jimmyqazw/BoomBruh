extends SceneTree
## Standalone smoke test: godot --path . --script tests/input_latency_audit.gd
## Add --headless to check action timing and dropped inputs without rendering.
## In a gameplay scene, preload this script and add its Probe as a child.
## Call Probe.start() for a mapped action and retain each injected event until
## the actual action occurs. Then pass the same event to acknowledge_action().


class Probe extends Node:
	signal finished(report: Dictionary)

	const ACTION_LIMIT_USEC: int = 16_670
	const FRAME_LIMIT_USEC: int = 33_330
	const DEFAULT_INTERVAL_USEC: int = 16_667
	const INJECTED_AT: StringName = &"input_latency_injected_usec"
	const SETTLE_USEC: int = 500_000
	const MAX_SAMPLES: int = 600

	class Sample:
		var injected_usec: int
		var action_usec: int = -1
		var frame_usec: int = -1

	var _samples: Dictionary[int, Sample] = {}
	var _awaiting_draw: Array[Sample] = []
	var _drawing: Array[Sample] = []
	var _action: StringName
	var _sample_count: int
	var _interval_usec: int
	var _next_press_usec: int
	var _release_usec: int
	var _max_schedule_delay_usec: int
	var _actions_seen: int
	var _frames_seen: int
	var _active: bool = false
	var _pressed: bool = false
	var _require_frame: bool

	func _ready() -> void:
		set_process(_active)

	## Use a dedicated test session with no other source driving this action.
	## Headless callers must pass require_frame=false to run the action audit.
	func start(
		action: StringName,
		sample_count: int = 120,
		interval_usec: int = DEFAULT_INTERVAL_USEC,
		require_frame: bool = true
	) -> bool:
		if _active or not is_inside_tree() or is_queued_for_deletion():
			return false
		if action.is_empty() or not InputMap.has_action(action) or Input.is_action_pressed(action):
			return false
		if sample_count <= 0 or sample_count > MAX_SAMPLES:
			return false
		if interval_usec <= 0 or interval_usec > 1_000_000:
			return false
		if require_frame and DisplayServer.get_name() == "headless":
			return false

		_action = action
		_sample_count = sample_count
		_interval_usec = interval_usec
		_require_frame = require_frame
		_max_schedule_delay_usec = 0
		_actions_seen = 0
		_frames_seen = 0
		_next_press_usec = 0
		_active = true
		if _require_frame:
			RenderingServer.frame_pre_draw.connect(_on_pre_draw)
			RenderingServer.frame_post_draw.connect(_on_post_draw)
		set_process(true)
		return true

	## Acknowledge after applying the action in the game, not on input receipt.
	## For a frame audit, commit the corresponding visible state before this call.
	func acknowledge_action(event: InputEvent) -> bool:
		if not _active or not is_inside_tree() or not is_instance_valid(event):
			return false
		var sample: Sample = _samples.get(event.get_instance_id())
		if sample == null or sample.action_usec >= 0:
			return false
		sample.action_usec = Time.get_ticks_usec()
		_actions_seen += 1
		if _require_frame:
			_awaiting_draw.append(sample)
		return true

	func _process(_delta: float) -> void:
		var frame_start: int = Time.get_ticks_usec()
		if _next_press_usec == 0:
			_next_press_usec = frame_start
		# Keep absolute deadlines so process-frame jitter does not lower the
		# average rate. Overdue taps keep their identities and report lateness.
		while _samples.size() < _sample_count and frame_start >= _next_press_usec:
			_release()
			if not _active or not is_inside_tree() or is_queued_for_deletion():
				return
			_inject_press()
			if not _active or not is_inside_tree() or is_queued_for_deletion():
				return
			_next_press_usec += _interval_usec

		if _samples.size() < _sample_count or frame_start < _release_usec:
			return
		if _pressed:
			_release()
			return
		var all_actions_seen: bool = _actions_seen == _sample_count
		var all_frames_seen: bool = not _require_frame or _frames_seen == _sample_count
		if (all_actions_seen and all_frames_seen) or frame_start >= _release_usec + SETTLE_USEC:
			_finish()

	func _inject_press() -> void:
		var event: InputEventAction = InputEventAction.new()
		event.action = _action
		event.pressed = true
		event.strength = 1.0
		var sample: Sample = Sample.new()
		sample.injected_usec = Time.get_ticks_usec()
		_release_usec = sample.injected_usec + _interval_usec
		event.set_meta(INJECTED_AT, sample.injected_usec)
		_samples[event.get_instance_id()] = sample
		_max_schedule_delay_usec = maxi(
			_max_schedule_delay_usec, sample.injected_usec - _next_press_usec
		)
		_pressed = true
		Input.parse_input_event(event)

	func _release() -> void:
		if not _pressed:
			return
		_pressed = false
		var event: InputEventAction = InputEventAction.new()
		event.action = _action
		Input.parse_input_event(event)

	func _on_pre_draw() -> void:
		_drawing.assign(_awaiting_draw)
		_awaiting_draw.clear()

	func _on_post_draw() -> void:
		var drawn_usec: int = Time.get_ticks_usec()
		for sample: Sample in _drawing:
			sample.frame_usec = drawn_usec
		_frames_seen += _drawing.size()
		_drawing.clear()

	func _finish() -> void:
		var max_action_usec: int = -1
		var max_frame_usec: int = -1
		for sample: Sample in _samples.values():
			if sample.action_usec >= 0:
				max_action_usec = maxi(max_action_usec, sample.action_usec - sample.injected_usec)
			if sample.frame_usec >= 0:
				max_frame_usec = maxi(max_frame_usec, sample.frame_usec - sample.injected_usec)

		var dropped: int = _sample_count - _actions_seen
		var action_pass: bool = dropped == 0 and max_action_usec <= ACTION_LIMIT_USEC
		var frame_status: String = "SKIPPED"
		if _require_frame:
			var frame_pass: bool = _frames_seen == _sample_count and max_frame_usec <= FRAME_LIMIT_USEC
			frame_status = "PASS" if frame_pass else "FAIL"
		# Injection lateness measures the test harness timer under OS load, not the
		# game. It is reported for diagnosis only and never fails the audit.
		var schedule_late: bool = _max_schedule_delay_usec > _interval_usec
		var report: Dictionary = {
			"passed": action_pass and frame_status != "FAIL",
			"action_status": "PASS" if action_pass else "FAIL",
			"frame_status": frame_status,
			"schedule_status": "LATE (info)" if schedule_late else "OK (info)",
			"injected": _sample_count,
			"acknowledged": _actions_seen,
			"frames_measured": _frames_seen,
			"dropped": dropped,
			"dropped_percent": 100.0 * float(dropped) / float(_sample_count),
			"interval_usec": _interval_usec,
			"max_schedule_delay_usec": _max_schedule_delay_usec,
			"max_action_usec": max_action_usec,
			"max_frame_usec": max_frame_usec,
		}
		_stop()
		finished.emit(report)

	func _stop() -> void:
		_active = false
		set_process(false)
		if _require_frame:
			RenderingServer.frame_pre_draw.disconnect(_on_pre_draw)
			RenderingServer.frame_post_draw.disconnect(_on_post_draw)
			_require_frame = false
		_samples.clear()
		_awaiting_draw.clear()
		_drawing.clear()
		_release()

	func _exit_tree() -> void:
		_stop()


class Demo extends ColorRect:
	const ACTION: StringName = &"_input_latency_audit_demo"

	var probe: Probe

	func _input(event: InputEvent) -> void:
		if not event.is_action_pressed(ACTION) or not event.has_meta(Probe.INJECTED_AT):
			return
		if not is_instance_valid(probe) or not probe.is_inside_tree():
			return
		position.x += 2.0
		probe.acknowledge_action(event)


const WARMUP_FRAMES: int = 60


func _initialize() -> void:
	_run_demo.call_deferred()


func _run_demo() -> void:
	Input.use_accumulated_input = false
	InputMap.add_action(Demo.ACTION)
	var fixture: Demo = Demo.new()
	fixture.size = Vector2(128, 128)
	fixture.color = Color.AQUAMARINE
	var probe: Probe = Probe.new()
	fixture.probe = probe
	fixture.add_child(probe)
	root.add_child(fixture)
	probe.finished.connect(_on_demo_finished)
	var require_frame: bool = DisplayServer.get_name() != "headless"
	if require_frame:
		# Present the initial state before timing the first visible movement.
		# macOS stalls presentation 1-2 frames while a new window is composited
		# (about 15-20 frames after it opens); warm up past it so the audit
		# measures steady-state latency instead of window startup.
		for frame: int in range(WARMUP_FRAMES):
			await process_frame
		if not is_instance_valid(probe) or not probe.is_inside_tree():
			print("INPUT_LATENCY FAIL: the smoke-test target was removed during warmup")
			quit(1)
			return
	if not probe.start(Demo.ACTION, 120, Probe.DEFAULT_INTERVAL_USEC, require_frame):
		print("INPUT_LATENCY FAIL: unable to start the smoke test")
		quit(1)


func _on_demo_finished(report: Dictionary) -> void:
	var passed: bool = report["passed"]
	print("INPUT_LATENCY ", "PASS" if passed else "FAIL", " ", JSON.stringify(report))
	quit(0 if passed else 1)
