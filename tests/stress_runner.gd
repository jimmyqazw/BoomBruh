extends Node3D
## Run with GODOT_MCP_RUNTIME=0 godot --headless --path . res://tests/test_scene.tscn
## Optional: pass -- --perf-samples=PATH to require a full M1 budget replay.
## Headless measures action latency, physics time and the fixture's object counts.
## Rendering, presented frame time, and process peak memory require external evidence.

const WEAPON = preload("res://scripts/resources/weapon_resource.gd")
const BOMB = preload("res://scenes/weapons/bomb_basic.tscn")
const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const THEME = preload("res://scripts/resources/theme_config.gd")
const BENCHMARK = preload("res://tests/m0_benchmark.tscn")
const BENCHMARK_SCRIPT = preload("res://tests/m0_benchmark.gd")
const PERF_AUDIT = preload("res://tests/perf_audit.gd")
const LATENCY_AUDIT = preload("res://tests/input_latency_audit.gd")
const WORLD_LAYER: int = 1
const CHARACTER_LAYER: int = 1 << 2
const BOMB_COUNT: int = 100
const STEP_COUNT: int = 3
const ROUND_COUNT: int = 5
const ROUND_STEPS: int = 120
const MEMORY_DRIFT_BYTES: int = 1_048_576
const ORIGIN: Vector3 = Vector3(0.0, 2.0, 0.0)
const ACTION: StringName = &"_stress_runner_action"

class LatencyTarget extends CharacterBody3D:
	var probe: LATENCY_AUDIT.Probe
	var action: StringName

	func _input(event: InputEvent) -> void:
		if not is_instance_valid(event) or not event.is_action_pressed(action):
			return
		if not event.has_meta(LATENCY_AUDIT.Probe.INJECTED_AT) or not is_instance_valid(probe) or not probe.is_inside_tree():
			return
		var previous_position: Vector3 = global_position
		move_and_collide(Vector3.RIGHT * 0.01)
		if global_position.x > previous_position.x:
			probe.acknowledge_action(event)


var _fixtures: Node3D
var _floor: StaticBody3D
var _wall: StaticBody3D
var _rows: Array[Dictionary] = []
var _failed: bool = false
var _latency_report: Dictionary = {}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	if not is_inside_tree():
		return
	var capture_path: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--perf-samples=") and capture_path.is_empty():
			capture_path = arg.trim_prefix("--perf-samples=")
			if not capture_path.is_empty():
				continue
		_record("Arguments", false, "Expected at most one --perf-samples=PATH.")
		_finish()
		return

	_floor = _static_box("Floor", Vector3(0.0, -0.1, 0.0), Vector3(24.0, 0.2, 24.0))
	_wall = _static_box("Wall", Vector3(5.0, 2.0, 0.0), Vector3(0.2, 4.0, 24.0))
	_fixtures = Node3D.new()
	add_child(_fixtures)
	var template: WEAPON = load("res://config/weapon_resource.tres") as WEAPON
	if template == null or not template.is_valid():
		_record("Weapon resource", false, "Missing or invalid base weapon.")
		_finish()
		return

	await _performance()
	await _launch_and_fuse()
	await _extreme_impulses(template)
	await _zero_distance(template)
	await _distance_falloff(template)
	await _simultaneous_blasts(template)
	await _lag_spike()
	await _destruction_during_hit(template)
	await _lifecycle()
	await _resource_swaps(template)
	await _soak(template)
	await _run_latency()
	if not capture_path.is_empty():
		_replay_performance(capture_path)
	if is_instance_valid(self) and is_inside_tree():
		_finish()


func _launch_and_fuse() -> void:
	var projectile: BombBase = _bomb(Vector3(0.0, 2.0, -4.0), null)
	projectile.collision_mask = WORLD_LAYER
	var valid: bool = (
		projectile.continuous_cd
		and is_equal_approx(projectile.get_fuse_time_left(), BombBase.DEFAULT_WEAPON.fuse_seconds)
		and not projectile.launch(Vector3.RIGHT, 0.0)
		and not projectile.launch(Vector3.RIGHT, -3.0)
		and not projectile.launch(Vector3(NAN, 0.0, 0.0))
		and projectile.launch(Vector3.RIGHT, 10.0, Vector3.FORWARD)
		and absf(projectile.linear_velocity.x - projectile.linear_velocity.y) < 0.001
		and projectile.linear_velocity.y > 7.0
		and is_equal_approx(projectile.linear_velocity.z, -1.0)
	)
	projectile.launch_elevation_degrees = 0.0
	valid = projectile.launch(Vector3.RIGHT, 999999.0) and valid
	await _physics_steps(5)
	valid = valid and _body_is_finite(projectile) and projectile.position.x > 0.2 and projectile.position.x < 4.9
	await _clear_fixtures()

	var timed_weapon: WEAPON = WEAPON.new()
	timed_weapon.fuse_seconds = 0.15
	var timed: BombBase = _bomb(ORIGIN, timed_weapon)
	var explosions: Array[int] = [0]
	var observe: Callable = func(_position: Vector3, _radius: float) -> void: explosions[0] += 1
	EventBus.explosion_occurred.connect(observe)
	await _physics_steps(3)
	valid = valid and is_instance_valid(timed) and timed.get_fuse_time_left() > 0.0 and explosions[0] == 0
	await _physics_steps(ceili(0.2 * Engine.physics_ticks_per_second))
	valid = valid and not is_instance_valid(timed) and explosions[0] == 1
	timed_weapon.fuse_seconds = 0.0
	var immediate: BombBase = _bomb(ORIGIN, timed_weapon)
	await _physics_steps(STEP_COUNT)
	valid = valid and not is_instance_valid(immediate) and explosions[0] == 2
	timed_weapon.explosion_radius = -1.0
	var invalid_radius: BombBase = _bomb(ORIGIN, timed_weapon)
	await _physics_steps(STEP_COUNT)
	valid = valid and not is_instance_valid(invalid_radius) and explosions[0] == 2
	EventBus.explosion_occurred.disconnect(observe)
	_record("Launch, fuse and CCD", valid, "Elevated launch with inherited motion, thin wall CCD, held fuse, zero-time fuse and invalid radius.")


func _extreme_impulses(template: WEAPON) -> void:
	var success: bool = true
	var velocities: Array[float] = []
	for requested: float in [0.0, -500.0, 999999.0]:
		var body: RigidBody3D = _rigid(ORIGIN + Vector3.FORWARD * 0.5, CHARACTER_LAYER)
		var weapon: WEAPON = template.duplicate() as WEAPON
		weapon.explosion_impulse = requested
		await _physics_steps(STEP_COUNT)
		if not _body_is_finite(body):
			success = false
			await _clear_fixtures()
			continue
		var expected: Vector3 = weapon.calculate_explosion_impulse(ORIGIN, body.global_position)
		var affected: int = await _detonate(ORIGIN, weapon)
		await _physics_steps(STEP_COUNT)
		if _body_is_finite(body):
			var observed: float = body.linear_velocity.length()
			velocities.append(observed)
			success = (
				success and affected == 1 and body.linear_velocity.is_equal_approx(expected)
				and observed <= WEAPON.MAX_IMPULSE + 0.001
				and ((requested <= 0.0 and is_zero_approx(observed)) or (requested > 0.0 and observed > 0.0))
			)
		else:
			success = false
		await _clear_fixtures()
	_record("Extreme impulse", success, "0/-500/999999, speeds=%s" % str(velocities))


func _zero_distance(weapon: WEAPON) -> void:
	var body: RigidBody3D = _rigid(ORIGIN, CHARACTER_LAYER)
	await _physics_steps(STEP_COUNT)
	var affected: int = await _detonate(ORIGIN, weapon)
	await _physics_steps(STEP_COUNT)
	var success: bool = (
		affected == 1 and _body_is_finite(body)
		and body.linear_velocity.is_equal_approx(weapon.calculate_explosion_impulse(ORIGIN, ORIGIN))
		and body.linear_velocity.y > 0.0 and body.global_position.y > ORIGIN.y
	)
	_record("Zero-distance overlap", success, "Coincident target receives a finite upward impulse.")
	await _clear_fixtures()


func _distance_falloff(weapon: WEAPON) -> void:
	var near: RigidBody3D = _rigid(ORIGIN + Vector3.RIGHT * 0.5, CHARACTER_LAYER)
	near.add_child(_sphere_collision(0.14))
	var far: RigidBody3D = _rigid(ORIGIN + Vector3.LEFT * 1.5, CHARACTER_LAYER)
	var outside: RigidBody3D = _rigid(ORIGIN + Vector3.RIGHT * (weapon.explosion_radius + 0.1), CHARACTER_LAYER)
	var pickup: Area3D = Area3D.new()
	pickup.collision_layer = 1 << 6
	pickup.collision_mask = 0
	pickup.position = ORIGIN + Vector3.FORWARD
	pickup.add_child(_sphere_collision(0.2))
	_fixtures.add_child(pickup)
	var hits: Dictionary[int, Vector2] = {}
	var observe: Callable = func(entity: Node3D, damage: float, stun: float) -> void:
		hits[entity.get_instance_id()] = Vector2(damage, stun)
	EventBus.entity_hit.connect(observe)
	await _physics_steps(STEP_COUNT)
	var affected: int = await _detonate(ORIGIN, weapon)
	EventBus.entity_hit.disconnect(observe)
	# T-200b: damage follows the original's curve, stun stays linear.
	var expect: Callable = func(distance: float) -> Vector2:
		return Vector2(weapon.damage * weapon.damage_falloff(distance),
			weapon.stun_amount * (1.0 - distance / weapon.explosion_radius))
	var success: bool = (
		affected == 3 and (hits.get(near.get_instance_id(), Vector2.INF) as Vector2).is_equal_approx(expect.call(0.5))
		and (hits.get(far.get_instance_id(), Vector2.INF) as Vector2).is_equal_approx(expect.call(1.5))
		and (hits.get(pickup.get_instance_id(), Vector2.INF) as Vector2).is_equal_approx(expect.call(1.0))
		and near.linear_velocity.y > far.linear_velocity.y and far.linear_velocity.y > 0.0
		and near.linear_velocity.length() > far.linear_velocity.length() and outside.linear_velocity == Vector3.ZERO
	)
	_record("Distance falloff", success, "Body/area overlap, per-body deduplication, lift, and linear push, damage and stun.")
	await _clear_fixtures()


func _simultaneous_blasts(template: WEAPON) -> void:
	var weapon: WEAPON = template.duplicate() as WEAPON
	weapon.explosion_impulse = 999999.0
	var bombs: Array[BombBase] = []
	for index: int in range(BOMB_COUNT):
		bombs.append(_bomb(ORIGIN + Vector3.RIGHT * 0.25, weapon))
	var target: RigidBody3D = _rigid(ORIGIN, CHARACTER_LAYER)
	await _physics_steps(STEP_COUNT)
	var frames: Array[int] = []
	var event_hits: Array[int] = [0]
	var observe_blast: Callable = func(_position: Vector3, _radius: float) -> void:
		frames.append(Engine.get_physics_frames())
	var observe_hit: Callable = func(entity: Node3D, _damage: float, _stun: float) -> void:
		if entity == target:
			event_hits[0] += 1
	EventBus.explosion_occurred.connect(observe_blast)
	EventBus.entity_hit.connect(observe_hit)
	var requested: bool = true
	for bomb: BombBase in bombs:
		requested = bomb.request_explosion() and requested
	await _physics_steps(STEP_COUNT)
	EventBus.explosion_occurred.disconnect(observe_blast)
	EventBus.entity_hit.disconnect(observe_hit)
	var speed: float = target.linear_velocity.length() if _body_is_finite(target) else -1.0
	var success: bool = (
		requested and frames.size() == BOMB_COUNT and frames.all(func(frame: int) -> bool: return frame == frames[0])
		and event_hits[0] == BOMB_COUNT and absf(speed - WEAPON.MAX_IMPULSE) < 0.01
	)
	for bomb: BombBase in bombs:
		success = success and not is_instance_valid(bomb)
	_record("Simultaneous explosions", success, "%d blasts, %d hits, target speed %.3f m/s" % [frames.size(), event_hits[0], speed])
	await _clear_fixtures()


func _lag_spike() -> void:
	var toward_floor: CharacterBody3D = _mover(Vector3(-2.0, 3.0, 0.0))
	var toward_wall: CharacterBody3D = _mover(Vector3(0.0, 2.0, 2.0))
	await _physics_steps(STEP_COUNT)
	var delta: float = 0.5
	var speed: float = clampf(100.0, 0.0, WEAPON.MAX_IMPULSE)
	var success: bool = false
	if _body_is_finite(toward_floor) and _body_is_finite(toward_wall):
		var floor_hit: KinematicCollision3D = toward_floor.move_and_collide(Vector3.DOWN * speed * delta)
		var wall_hit: KinematicCollision3D = toward_wall.move_and_collide(Vector3.RIGHT * speed * delta)
		success = (
			floor_hit != null and wall_hit != null
			and floor_hit.get_collider() == _floor and wall_hit.get_collider() == _wall
			and _body_is_finite(toward_floor) and _body_is_finite(toward_wall)
			and toward_floor.global_position.y >= 0.24 and toward_wall.global_position.x <= 4.66
		)
	_record("Lag spike / no tunneling", success, "Swept 50 m with delta=0.5 against the Jolt floor and wall.")
	await _clear_fixtures()
	# A real character thrown at the cap: no part may pass the floor or the wall.
	success = true
	for velocity: Vector3 in [Vector3.DOWN, Vector3.RIGHT, Vector3(1.0, -1.0, 0.0)]:
		var actor: SpazBody = PLAYER.instantiate() as SpazBody
		actor.position = Vector3(2.5, 2.0, 0.0)
		_fixtures.add_child(actor)
		await _physics_steps(1)
		actor.velocity = velocity * 999999.0
		actor._physics_process(0.5)
		await _physics_steps(60)
		for part: RigidBody3D in actor.parts:
			success = success and _body_is_finite(part) and part.global_position.y > 0.0 and part.global_position.x < 5.0
		await _clear_fixtures()
	_record("Character at extreme speed", success, "999999 m/s down, sideways and diagonal: every part stays inside.")
	await _clear_fixtures()


func _destruction_during_hit(weapon: WEAPON) -> void:
	var targets: Array[RigidBody3D] = []
	for offset: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD]:
		targets.append(_rigid(ORIGIN + offset * 0.4, CHARACTER_LAYER))
	await _physics_steps(STEP_COUNT)
	var destroy_targets: Callable = func(_hit: Node3D, _damage: float, _stun: float) -> void:
		for target: RigidBody3D in targets:
			if is_instance_valid(target) and target.is_inside_tree():
				target.queue_free()
	EventBus.entity_hit.connect(destroy_targets, CONNECT_ONE_SHOT)
	var affected: int = await _detonate(ORIGIN, weapon)
	if EventBus.entity_hit.is_connected(destroy_targets):
		EventBus.entity_hit.disconnect(destroy_targets)
	await _physics_steps(STEP_COUNT)
	var success: bool = affected == 1
	for target: RigidBody3D in targets:
		success = success and not is_instance_valid(target)
	_record("Destruction during hit", success, "First subscriber queues all three targets inside the blast loop.")
	await _clear_fixtures()


func _lifecycle() -> void:
	var baseline: float = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var actor: RigidBody3D = _rigid(ORIGIN, CHARACTER_LAYER)
	var receiver: Array[int] = [0]
	var observe: Callable = func(_actor: Node3D, _damage: float, _stun: float) -> void:
		receiver[0] += 1
	EventBus.entity_hit.connect(observe)
	var success: bool = (
		not EventBus.publish_entity_hit(null, 0.0, 0.0)
		and not EventBus.publish_entity_hit(actor, -1.0, 0.0)
		and not EventBus.publish_entity_hit(actor, NAN, 0.0)
	)
	var started: int = Time.get_ticks_usec()
	for index: int in range(30):
		success = EventBus.publish_entity_hit(actor, 0.0, 0.0) and success
	success = success and receiver[0] == 30 and Time.get_ticks_usec() - started <= 50_000
	EventBus.entity_hit.disconnect(observe)
	await _clear_fixtures()
	var spam_bomb: BombBase = _bomb(ORIGIN, null)
	var accepted: int = 0
	for index: int in range(30):
		accepted += int(spam_bomb.request_explosion())
	await _physics_steps(STEP_COUNT)
	success = success and accepted == 1 and not is_instance_valid(spam_bomb)
	for cycle: int in range(50):
		var body: BombBase = _bomb(ORIGIN, null)
		success = success and _body_is_finite(body)
		body.queue_free()
		await get_tree().process_frame
		if not is_instance_valid(self) or not is_inside_tree():
			return
		success = success and not is_instance_valid(body)
	var orphan_delta: float = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) - baseline
	_record("Boundary values / lifecycle", success and is_zero_approx(orphan_delta), "30 events, 50 lifecycles, orphan delta=%s" % orphan_delta)


func _resource_swaps(template: WEAPON) -> void:
	var fixture: BENCHMARK_SCRIPT = BENCHMARK.instantiate() as BENCHMARK_SCRIPT
	_fixtures.add_child(fixture)
	var original: THEME = BENCHMARK_SCRIPT.DEFAULT_THEME
	var alternate: THEME = THEME.new()
	alternate.theme_id = &"m0_test_theme"
	alternate.key_light_energy = 0.5
	var light: DirectionalLight3D = fixture.get_node("KeyLight") as DirectionalLight3D
	var swapped: bool = (
		is_instance_valid(light) and light.is_inside_tree()
		and not fixture.apply_theme(null)
		and is_equal_approx(light.light_energy, original.key_light_energy)
		and fixture.apply_theme(alternate)
		and is_equal_approx(light.light_energy, alternate.key_light_energy)
		and fixture.apply_theme(original)
		and is_equal_approx(light.light_energy, original.key_light_energy)
	)
	await _clear_fixtures()
	if not is_instance_valid(self) or not is_inside_tree():
		return
	var test_weapon: WEAPON = WEAPON.new()
	test_weapon.weapon_id = &"m0_test_weapon"
	test_weapon.explosion_impulse = 12.0
	var target: RigidBody3D = _rigid(ORIGIN, CHARACTER_LAYER)
	await _physics_steps(STEP_COUNT)
	var initial_impulse: float = template.explosion_impulse
	var hits: int = await _detonate(ORIGIN, test_weapon)
	await _physics_steps(STEP_COUNT)
	var weapon_valid: bool = (
		test_weapon.is_valid() and hits == 1 and _body_is_finite(target)
		and target.linear_velocity.is_equal_approx(test_weapon.calculate_explosion_impulse(ORIGIN, ORIGIN))
		and is_equal_approx(template.explosion_impulse, initial_impulse)
	)
	await _clear_fixtures()
	_record("Resource decoupling", swapped and weapon_valid, "Theme swap and restore: %s; independent weapon hit: %s." % [swapped, weapon_valid])


func _soak(template: WEAPON) -> void:
	var baseline_nodes: float = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	var baseline_orphans: float = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var baseline_memory: float = 0.0
	var peak_drift: float = 0.0
	var round_ends: Array[int] = []
	var observe: Callable = func(winning_ids: Array[int]) -> void:
		round_ends.append_array(winning_ids)
	EventBus.round_ended.connect(observe)
	var success: bool = true
	for round_id: int in range(1, ROUND_COUNT + 1):
		await _simultaneous_blasts(template)
		if not is_instance_valid(self) or not is_inside_tree():
			return
		var winners: Array[int] = [round_id]
		var settled: bool = EventBus.publish_round_end(winners)
		await _physics_steps(ROUND_STEPS)
		if not is_instance_valid(self) or not is_inside_tree():
			return
		var memory: float = Performance.get_monitor(Performance.MEMORY_STATIC)
		if round_id == 1:
			baseline_memory = memory
		peak_drift = maxf(peak_drift, memory - baseline_memory)
		success = (
			success and settled and round_ends.size() == round_id and round_ends.back() == round_id
			and is_equal_approx(Performance.get_monitor(Performance.OBJECT_NODE_COUNT), baseline_nodes)
			and is_equal_approx(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), baseline_orphans)
		)
	EventBus.round_ended.disconnect(observe)
	_record("Five-round soak", success and baseline_memory > 0.0 and peak_drift <= MEMORY_DRIFT_BYTES,
		"%d settlements, no node or orphan growth, post-round static memory drift %.0f B." % [round_ends.size(), peak_drift])


func _performance() -> void:
	var bodies: Array[RigidBody3D] = []
	for index: int in range(8):
		bodies.append(_rigid(Vector3(float(index) - 4.0, 2.0, 4.0), CHARACTER_LAYER))
	# Let the bodies and the previous chaos case settle before measuring.
	var settle_at: int = Time.get_ticks_usec() + 2_200_000
	while Time.get_ticks_usec() < settle_at:
		await get_tree().process_frame
		if not is_instance_valid(self) or not is_inside_tree():
			return

	var physics: PERF_AUDIT.PhysicsStepMeter = PERF_AUDIT.PhysicsStepMeter.new()
	physics.start(get_tree())
	var active_peak: int = 0
	var finite: bool = true
	var deadline: int = Time.get_ticks_usec() + 1_200_000
	while Time.get_ticks_usec() < deadline:
		await get_tree().process_frame
		if not is_instance_valid(self) or not is_inside_tree():
			return
		var active: int = 0
		for body: RigidBody3D in bodies:
			if not _body_is_finite(body):
				finite = false
			elif not body.sleeping and not body.freeze:
				active += 1
		active_peak = maxi(active_peak, active)

	# Gate the mean step cost, matching perf_audit.gd; single OS hitches do not fail.
	physics.stop()
	var sample: Dictionary = {"physics_ms": physics.mean_ms(), "active_bodies": active_peak, "active_particles": 0}
	var report: Dictionary = PERF_AUDIT.evaluate_samples([sample], "m1")
	var metrics: Dictionary = report.get("metrics", {})
	var measured_pass: bool = finite and active_peak == bodies.size()
	for key: String in ["physics_ms", "active_bodies", "active_particles"]:
		measured_pass = measured_pass and _metric_status(metrics, key) == "PASS"
	for key: String in ["frame_ms", "render_ms", "draw_calls", "visible_triangles", "memory_bytes"]:
		measured_pass = measured_pass and _metric_status(metrics, key) == "MISSING"
	# Also verify that the auditor rejects a budget overrun through the same API.
	sample["active_bodies"] = int(metrics.get("active_bodies", {}).get("limit", 0)) + 1
	var over_budget: Dictionary = PERF_AUDIT.evaluate_samples([sample], "m1")
	var over_budget_metrics: Dictionary = over_budget.get("metrics", {})
	measured_pass = measured_pass and _metric_status(over_budget_metrics, "active_bodies") == "FAIL"
	_record("Performance audit / available metrics", measured_pass, "Physics mean %.3f ms per step (max %.3f ms), peak %d active bodies, 0 active particles." % [physics.mean_ms(), physics.max_ms(), active_peak])
	_rows.append({"case": "Performance audit / hardware metrics", "status": "SKIPPED",
		"detail": "Frame/render time, draw calls, visible triangles, and process peak RAM require a separate capture."})
	await _clear_fixtures()


func _replay_performance(path: String) -> void:
	var input: FileAccess = FileAccess.open(path, FileAccess.READ)
	var parser: JSON = JSON.new()
	if input == null or parser.parse(input.get_as_text()) != OK:
		_record("Performance audit / capture replay", false, "Could not read valid JSON at " + path)
		return
	var report: Dictionary = PERF_AUDIT.evaluate_samples(parser.data, "m1")
	_record("Performance audit / capture replay", report.get("status") == "PASS", JSON.stringify(report))


func _run_latency() -> void:
	if InputMap.has_action(ACTION):
		_record("Input latency", false, "Test action already exists; its mapping is reserved by the runner.")
		return
	InputMap.add_action(ACTION)
	var target: LatencyTarget = LatencyTarget.new()
	target.probe = LATENCY_AUDIT.Probe.new()
	target.action = ACTION
	target.position = Vector3(-2.0, 2.0, 4.0)
	target.collision_layer = CHARACTER_LAYER
	target.collision_mask = WORLD_LAYER
	target.add_child(_sphere_collision(0.25))
	target.add_child(target.probe)
	var rendered: bool = DisplayServer.get_name() != "headless"
	if rendered:
		var marker: MeshInstance3D = MeshInstance3D.new()
		marker.mesh = BoxMesh.new()
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		marker.material_override = material
		target.add_child(marker)
		var camera: Camera3D = Camera3D.new()
		camera.position = Vector3(-1.4, 2.0, 7.0)
		_fixtures.add_child(camera)
		camera.make_current()
	_fixtures.add_child(target)
	if rendered:
		# Draw the marker before measuring movement so its first shader compilation
		# is part of scene setup, like the performance benchmark warmup.
		for frame: int in range(3):
			await get_tree().process_frame
			if not is_instance_valid(self) or not is_inside_tree():
				return
		if not is_instance_valid(target) or not target.is_inside_tree():
			InputMap.erase_action(ACTION)
			_record("Input latency", false, "The rendered target was removed during warmup.")
			return
	_latency_report = {}
	target.probe.finished.connect(_receive_latency, CONNECT_ONE_SHOT)
	var previous_frame_cap: int = Engine.max_fps
	var previous_sleep_mode: bool = OS.low_processor_usage_mode
	var previous_accumulation: bool = Input.use_accumulated_input
	# Capture an applied kinematic move on the 60 Hz fixture input callback.
	Engine.max_fps = 240
	OS.low_processor_usage_mode = false
	Input.use_accumulated_input = false
	if target.probe.start(ACTION, 120, LATENCY_AUDIT.Probe.DEFAULT_INTERVAL_USEC, rendered):
		var deadline: int = Time.get_ticks_usec() + 5_000_000
		while _latency_report.is_empty() and Time.get_ticks_usec() < deadline:
			await get_tree().process_frame
			if not is_instance_valid(self) or not is_inside_tree():
				break
	Engine.max_fps = previous_frame_cap
	OS.low_processor_usage_mode = previous_sleep_mode
	Input.use_accumulated_input = previous_accumulation
	await _clear_fixtures()
	InputMap.erase_action(ACTION)
	_record("Input latency / action, drops and scheduling", _latency_report.get("passed", false), JSON.stringify(_latency_report))
	if not rendered:
		_rows.append({"case": "Input latency / presented frame", "status": "SKIPPED",
			"detail": "Headless cannot measure submitted GPU frames."})


func _receive_latency(report: Dictionary) -> void:
	_latency_report = report


func _detonate(at: Vector3, weapon: WEAPON) -> int:
	var bomb: BombBase = _bomb(at, weapon)
	var affected: Array[int] = [0]
	var observe: Callable = func(_target: Node3D, _damage: float, _stun: float) -> void:
		affected[0] += 1
	EventBus.entity_hit.connect(observe)
	var requested: bool = bomb.request_explosion()
	await _physics_steps(STEP_COUNT)
	EventBus.entity_hit.disconnect(observe)
	return affected[0] if requested and not is_instance_valid(bomb) else -1


func _bomb(at: Vector3, weapon: WEAPON) -> BombBase:
	var bomb: BombBase = BOMB.instantiate() as BombBase
	bomb.position = at
	bomb.weapon = weapon
	bomb.freeze = true
	bomb.collision_mask = 0
	_fixtures.add_child(bomb)
	return bomb


func _rigid(at: Vector3, layer: int) -> RigidBody3D:
	var body: RigidBody3D = RigidBody3D.new()
	body.position = at
	body.collision_layer = layer
	body.collision_mask = WORLD_LAYER
	body.gravity_scale = 0.0
	body.can_sleep = false
	body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	body.linear_damp = 0.0
	body.add_child(_sphere_collision(0.225))
	_fixtures.add_child(body)
	return body


func _mover(at: Vector3) -> CharacterBody3D:
	var body: CharacterBody3D = CharacterBody3D.new()
	body.position = at
	body.collision_layer = CHARACTER_LAYER
	body.collision_mask = WORLD_LAYER
	body.add_child(_sphere_collision(0.25))
	_fixtures.add_child(body)
	return body


func _static_box(body_name: String, at: Vector3, size: Vector3) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = body_name
	body.position = at
	body.collision_layer = WORLD_LAYER
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	add_child(body)
	return body


func _sphere_collision(radius: float) -> CollisionShape3D:
	var shape: SphereShape3D = SphereShape3D.new()
	shape.radius = radius
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = shape
	return collision


func _body_is_finite(body: PhysicsBody3D) -> bool:
	if not is_instance_valid(body) or not body.is_inside_tree() or not body.global_transform.is_finite():
		return false
	if body is RigidBody3D:
		return body.linear_velocity.is_finite() and body.angular_velocity.is_finite()
	if body is CharacterBody3D:
		return body.velocity.is_finite()
	return true


func _clear_fixtures() -> void:
	if not is_instance_valid(_fixtures) or not _fixtures.is_inside_tree():
		return
	for child: Node in _fixtures.get_children():
		if is_instance_valid(child) and child.is_inside_tree():
			child.queue_free()
	await get_tree().process_frame


func _physics_steps(count: int) -> void:
	for step: int in range(count):
		if not is_instance_valid(self) or not is_inside_tree():
			return
		await get_tree().physics_frame


func _metric_status(metrics: Dictionary, key: String) -> String:
	var metric: Dictionary = metrics.get(key, {})
	return metric.get("status", "")


func _record(label: String, passed: bool, detail: String) -> void:
	_rows.append({"case": label, "status": "PASS" if passed else "FAIL", "detail": detail})
	_failed = _failed or not passed


func _finish() -> void:
	print("\nSTRESS AUDIT SUMMARY")
	for row: Dictionary in _rows:
		print("%-7s %s | %s" % [row["status"], row["case"], row["detail"]])
	print("STRESS_AUDIT ", "FAIL" if _failed else "PASS")
	get_tree().quit(1 if _failed else 0)
