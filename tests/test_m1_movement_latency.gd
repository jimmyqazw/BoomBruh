extends SceneTree
## Replay with godot --path . --disable-vsync --script res://tests/test_m1_movement_latency.gd.
## Add --headless to measure the action without measuring the rendered frame.

const LATENCY_AUDIT = preload("res://tests/input_latency_audit.gd")
const PLAYER_PATH: String = "res://scenes/characters/player_graybox.tscn"
const ACTION: StringName = &"p1_move_right"
const SAMPLE_COUNT: int = 120


class MovementObserver extends Node:
	var player: SpazBody
	var probe: LATENCY_AUDIT.Probe
	var measure_frames: bool
	var pending: Array[InputEvent] = []
	var awaiting_draw: Array[int] = []
	var motion_samples: int = 0
	var frame_samples: int = 0
	var max_frame_usec: int = -1
	var last_tick: int = 0

	func _ready() -> void:
		process_priority = 100
		if measure_frames:
			RenderingServer.frame_post_draw.connect(_on_post_draw)

	## Each press starts from a ball at rest, so a spin seen afterwards comes from this press.
	func _input(event: InputEvent) -> void:
		if not event.has_meta(LATENCY_AUDIT.Probe.INJECTED_AT) or not event.is_action_pressed(ACTION):
			return
		if not is_instance_valid(player) or not player.is_inside_tree():
			return
		var ball: RID = player.parts[SpazBody.Part.ROLLER].get_rid()
		PhysicsServer3D.body_set_state(ball, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
		player.velocity = Vector3.ZERO
		player._direction = Vector2.ZERO
		pending.append(event)
		last_tick = Engine.get_physics_frames()

	## Reads the state the solver just wrote: the ball rolls right (spin about -Z) and drives the body.
	func _process(_delta: float) -> void:
		if pending.is_empty() or not is_instance_valid(player) or not player.is_inside_tree() \
				or Engine.get_physics_frames() == last_tick:
			return
		var ball: RID = player.parts[SpazBody.Part.ROLLER].get_rid()
		var spin: Vector3 = PhysicsServer3D.body_get_state(ball, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
		if spin.z > -0.2:
			return
		motion_samples += pending.size()
		for event: InputEvent in pending:
			if is_instance_valid(probe) and probe.is_inside_tree():
				probe.acknowledge_action(event)
			if measure_frames:
				awaiting_draw.append(int(event.get_meta(LATENCY_AUDIT.Probe.INJECTED_AT)))
		pending.clear()

	func _on_post_draw() -> void:
		var now: int = Time.get_ticks_usec()
		for injected_usec: int in awaiting_draw:
			max_frame_usec = maxi(max_frame_usec, now - injected_usec)
		frame_samples += awaiting_draw.size()
		awaiting_draw.clear()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var player_scene: PackedScene = load(PLAYER_PATH) as PackedScene
	if player_scene == null:
		_fail("Could not load the player scene.")
		return
	var floor: StaticBody3D = StaticBody3D.new()
	var surface: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(16.0, 1.0, 10.0)
	surface.shape = box
	surface.position.y = -0.5
	floor.add_child(surface)
	root.add_child(floor)
	var player: SpazBody = player_scene.instantiate() as SpazBody
	player.position = Vector3(-3.0, 1.0, 0.0)
	root.add_child(player)

	Engine.max_fps = 240
	OS.low_processor_usage_mode = false
	# Headless sleeps 6.9 ms every frame even so, which a real window does not.
	OS.low_processor_usage_mode_sleep_usec = 1
	Input.use_accumulated_input = false
	var rendered: bool = DisplayServer.get_name() != "headless"
	if rendered:
		_add_preview_camera()
	for frame: int in range(120):
		await physics_frame
		if not is_instance_valid(player) or not player.is_inside_tree():
			_fail("Player was removed during warmup.")
			return
	if not player.is_on_floor():
		_fail("Player did not settle on the arena platform.")
		return

	var probe: LATENCY_AUDIT.Probe = LATENCY_AUDIT.Probe.new()
	var observer: MovementObserver = MovementObserver.new()
	observer.player = player
	observer.probe = probe
	observer.measure_frames = rendered
	player.add_child(probe)
	player.add_child(observer)
	probe.finished.connect(_finish.bind(observer, rendered), CONNECT_ONE_SHOT)
	if not probe.start(ACTION, SAMPLE_COUNT, LATENCY_AUDIT.Probe.DEFAULT_INTERVAL_USEC, false):
		_fail("Could not start the movement probe.")
		return
	await create_timer(5.0).timeout
	_fail("Movement probe timed out.")


func _add_preview_camera() -> void:
	var camera: Camera3D = Camera3D.new()
	camera.position = Vector3(-0.5, 4.0, 7.0)
	var lighting: Environment = Environment.new()
	lighting.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	lighting.ambient_light_color = Color.WHITE
	lighting.ambient_light_energy = 0.7
	camera.environment = lighting
	root.add_child(camera)
	camera.look_at(Vector3(-2.0, 0.8, 0.0))


func _finish(report: Dictionary, observer: MovementObserver, rendered: bool) -> void:
	# Allow the final acknowledged motor update to reach the physics and render passes.
	await create_timer(0.1).timeout
	if not is_instance_valid(observer) or not observer.is_inside_tree():
		_fail("Movement observer was removed before the last sample.")
		return
	var frame_pass: bool = observer.frame_samples == SAMPLE_COUNT \
		and observer.max_frame_usec <= LATENCY_AUDIT.Probe.FRAME_LIMIT_USEC
	report["motion_samples"] = observer.motion_samples
	report["frames_measured"] = observer.frame_samples
	report["max_frame_usec"] = observer.max_frame_usec
	if rendered:
		report["frame_status"] = "PASS" if frame_pass else "FAIL"
	report["passed"] = report["passed"] and observer.motion_samples == SAMPLE_COUNT and (not rendered or frame_pass)
	print("T-102 MOVEMENT_LATENCY ", JSON.stringify(report))
	quit(0 if report.get("passed", false) else 1)


func _fail(message: String) -> void:
	printerr("T-102 MOVEMENT_LATENCY FAIL: ", message)
	quit(1)
