extends Node3D
## GODOT_MCP_RUNTIME=0 godot --path . --disable-vsync res://tests/test_m1_punch.tscn

const AUDIT = preload("res://tests/input_latency_audit.gd")
const PLAYER_PATH: String = "res://scenes/characters/player_graybox.tscn"
const ACTION: StringName = &"p1_punch"
const SAMPLES: int = 16


class StartObserver extends Node:
	var punch: PunchComponent
	var body: SpazBody
	var probe: AUDIT.Probe

	func _input(event: InputEvent) -> void:
		if event.has_meta(AUDIT.Probe.INJECTED_AT) and event.is_action_pressed(ACTION):
			_acknowledge.call_deferred(event, punch.is_punching())

	func _acknowledge(event: InputEvent, already_active: bool) -> void:
		if not already_active and is_instance_valid(punch) and punch.is_inside_tree() \
				and is_instance_valid(body) and body.is_inside_tree() and body._punch_age < 0.05 \
				and is_instance_valid(probe) and probe.is_inside_tree() and punch.is_punching():
			probe.acknowledge_action(event)


var _scene: PackedScene
var _fixtures: Node3D
var _checks: int = 0
var _failures: int = 0
var _focus: Node3D
var _hits: Array[Vector2] = []
## Speed of the target's centre of mass right after the hit.
var _launch: Vector3 = Vector3.ZERO
var _report: Dictionary = {}


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_scene = load(PLAYER_PATH) as PackedScene
	if _scene == null:
		push_error("T-104 could not load the player scene")
		get_tree().quit(1)
		return
	Input.use_accumulated_input = false
	Engine.max_fps = 240
	OS.low_processor_usage_mode = false
	OS.low_processor_usage_mode_sleep_usec = 1
	_add_floor()
	_fixtures = Node3D.new()
	add_child(_fixtures)
	EventBus.entity_hit.connect(_capture_hit)
	await _scaling_and_bounds()
	await _direction()
	await _input_and_interruptions()
	await _targets_and_lifecycle()
	await _latency()
	print("T-104 PUNCH %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)


func _scaling_and_bounds() -> void:
	# T-200b: punches scale along (speed / punch_full_speed)^punch_speed_exponent like the original.
	var feel_values: FeelConfig = MovementComponent.DEFAULT_FEEL
	var speeds: Array[float] = [0.0, 3.25, 6.5, 999999.0]
	var pushes: Array[float] = []
	var stuns: Array[float] = []
	var damages: Array[float] = []
	for speed: float in speeds:
		var ratio: float = pow(minf(speed / feel_values.punch_full_speed, 1.0), feel_values.punch_speed_exponent)
		pushes.append(lerpf(feel_values.punch_base_impulse, feel_values.punch_run_impulse, ratio))
		stuns.append(lerpf(feel_values.punch_base_stun, feel_values.punch_run_stun, ratio))
		damages.append(lerpf(feel_values.punch_damage, feel_values.punch_run_damage, ratio))
	# Shape only: the amounts belong to the PO (config/po_feel.json).
	_check(damages[1] - damages[0] < 0.5 * (damages[2] - damages[0]), "punch damage curve is steep like the original")
	for index: int in speeds.size():
		var attacker: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
		# Keep the victim standing: a knockdown is checked elsewhere.
		var victim: SpazBody = _actor(Vector3(0.0, 0.52, -0.8), 2, true)
		_focus = victim
		await _steps(60)
		attacker.velocity = Vector3(speeds[index], 37.0, 0.0)
		var punch: PunchComponent = attacker.get_node("Punch") as PunchComponent
		# Spin adds to the speed share (original angular punch momentum); a body still settling has a little.
		var ratio: float = pow(minf(speeds[index] / feel_values.punch_full_speed, 1.0), feel_values.punch_speed_exponent)
		ratio = minf(1.0, ratio + PunchComponent.spin_share(attacker.spin_momentum(), feel_values.punch_full_speed))
		pushes[index] = lerpf(feel_values.punch_base_impulse, feel_values.punch_run_impulse, ratio)
		stuns[index] = lerpf(feel_values.punch_base_stun, feel_values.punch_run_stun, ratio)
		damages[index] = lerpf(feel_values.punch_damage, feel_values.punch_run_damage, ratio)
		var accepted: bool = punch.try_punch()
		# The swing keeps the speed it was thrown with; the hit also weighs speed and spin when it lands
		# (original), and the swing itself moves the body a little, so it may land slightly harder.
		attacker.velocity = Vector3.ZERO
		await _steps(6)
		_check(accepted and _hits.is_empty(), "windup precedes contact")
		await _steps(30)
		var slack: float = 0.05
		_check(_hits.size() == 1 and _near_above(_hits[0].x, damages[index], slack * (feel_values.punch_run_damage - feel_values.punch_damage))
			and _near_above(_hits[0].y, stuns[index], slack * (feel_values.punch_run_stun - feel_values.punch_base_stun))
			and absf(_launch.length() - pushes[index]) < 0.15 + 0.02 * pushes[index] and _launch.z < 0.0,
			"one hit at speed %.2f gives %.1f damage, %.1f push and %.1f stun" % [
				speeds[index], damages[index], pushes[index], stuns[index]])
		_check(not _hits.is_empty() and is_equal_approx((victim.get_node("Health") as HealthComponent).current_health, 100.0 - _hits[0].x),
			"EventBus reaches the live health component")
		await _reset()

	# Spinning: original angular momentum while spinning hard is about 1.8; standing still it is 0.
	var spinner: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
	await _steps(60)
	var still_share: float = PunchComponent.spin_share(0.0, feel_values.punch_full_speed)
	var hard_share: float = PunchComponent.spin_share(1.8, feel_values.punch_full_speed)
	_check(still_share == 0.0 and hard_share > 0.35 and hard_share < 0.8,
		"a hard spin adds about half a full-speed punch (%.2f)" % hard_share)
	spinner.set("_spin_momentum", 1.8)
	var spun: PunchComponent = spinner.get_node("Punch") as PunchComponent
	spun.try_punch()
	var spun_damage: float = float(spun.get("_damage"))
	_check(spun_damage > feel_values.punch_damage + 0.35 * (feel_values.punch_run_damage - feel_values.punch_damage),
		"a spinning punch hurts far more than a standing one (%.1f vs %.1f)" % [spun_damage, feel_values.punch_damage])
	_check(PunchComponent.spin_share(-1.0, 5.0) == 0.0 and PunchComponent.spin_share(NAN, 5.0) == 0.0
		and PunchComponent.spin_share(1.0, 0.0) == 0.0, "spin share rejects bad input")
	await _reset()

	# Thrown standing, then spun before it lands: the original weighs the hit when it lands.
	var turner: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
	var target: SpazBody = _actor(Vector3(0.0, 0.52, -0.8), 2, true)
	_focus = target
	await _steps(60)
	var turned: PunchComponent = turner.get_node("Punch") as PunchComponent
	turned.try_punch()
	var thrown: float = float(turned.get("_damage"))
	for step: int in 36:
		turner.set("_spin_momentum", 1.8)
		await _steps(1)
	_check(_hits.size() == 1 and _hits[0].x > thrown + 0.2 * (feel_values.punch_run_damage - feel_values.punch_damage),
		"spinning after the throw makes the punch land harder (%s vs %.1f thrown)" % [_hits, thrown])
	await _reset()

	for extreme: float in [0.0, -500.0, 999999.0]:
		var attacker: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
		var victim: SpazBody = _actor(Vector3(0.0, 0.52, -0.8))
		_focus = victim
		var punch: PunchComponent = attacker.get_node("Punch") as PunchComponent
		var feel: FeelConfig = FeelConfig.new()
		feel.run_speed = 0.0
		feel.punch_base_impulse = extreme
		feel.punch_run_impulse = extreme
		punch.feel_config = feel
		await _steps(60)
		punch.try_punch()
		await _steps(36)
		# The push itself is bounded by MAX_IMPULSE, and the body then obeys the original cap (N:2371).
		_check(_hits.size() == 1 and _launch.is_finite() and _launch.length() <= WeaponResource.MAX_IMPULSE
			and (_launch.length() > 10.0 if extreme > 0.0 else _launch.length() < 0.15) and victim.velocity.length() <= victim.config.max_speed * 1.05,
			"extreme push %s stays bounded (%.2f m/s)" % [extreme, _launch.length()])
		await _reset()


## PO 2026-12-23: a hit goes where the attacker punches, whichever hand lands it and however late.
func _direction() -> void:
	for late: bool in [false, true]:
		var angles: Array[float] = []
		for right: bool in [true, false, true, false]:
			var actor: SpazBody = _actor(Vector3(0.0, 1.0, 0.0), 1, true)
			var target: SpazBody = _actor(Vector3(0.0, 1.0, -4.0 if late else -0.7), 2, true)
			await _steps(60)
			_hits.clear()
			_launch = Vector3.ZERO
			_focus = target
			var way: Vector3 = actor.facing()
			(actor.get_node("Punch") as PunchComponent).try_punch()
			actor._punch_right = right
			if late:
				await _steps(20)
				target.global_position = actor.global_position + way * 0.7
			await _steps(30)
			var sent: Vector3 = Vector3(_launch.x, 0.0, _launch.z)
			angles.append(rad_to_deg(way.angle_to(sent)) if not _hits.is_empty() and sent.length() > 0.05 else INF)
			await _reset()
		_check(angles.max() < 12.0, "%s hits push where the punch goes, with either hand (degrees off: %s)"
			% ["late" if late else "square", ", ".join(angles.map(func(a: float) -> String: return "%.0f" % a))])


func _input_and_interruptions() -> void:
	var attacker: SpazBody = _actor(Vector3(0.0, 0.52, 0.0), 2)
	var victim: SpazBody = _actor(Vector3(0.0, 0.52, -0.8))
	_focus = victim
	await _steps(60)
	var punch: PunchComponent = attacker.get_node("Punch") as PunchComponent
	_tap_key(KEY_J)
	_check(not punch.is_punching(), "player 1 input leaves player 2 idle")
	_tap_gamepad(1)
	_check(punch.is_punching(), "player 2 controller tap starts immediately")
	for index: int in range(30):
		_tap(&"p2_punch")
	await _steps(38)
	_check(_hits.size() == 1 and not punch.is_punching() and not punch.try_punch(),
		"30 taps create one hit and the cooldown survives recovery")
	await _steps(20)
	_tap_key(KEY_KP_1)
	_check(punch.is_punching(), "next keyboard press works after cooldown")
	(attacker.get_node("Ragdoll") as RagdollComponent).knock_down()
	await _steps(20)
	_check(_hits.size() == 1 and not punch.is_punching(), "knockdown cancels a pending strike")
	await _reset()

	attacker = _actor(Vector3(0.0, 0.52, 0.0))
	victim = _actor(Vector3(0.0, 0.52, -0.85))
	_focus = victim
	punch = attacker.get_node("Punch") as PunchComponent
	_box(_fixtures, Vector3(0.0, 1.0, -0.42), Vector3(3.0, 2.0, 0.10))
	await _steps(60)
	punch.try_punch()
	punch._physics_process(0.5)
	await _steps(30)
	_check(_hits.is_empty() and victim.global_position.distance_to(Vector3(0.0, 0.5, -0.85)) < 0.25, "thin wall blocks a strike through a lag spike")
	await _reset()


func _targets_and_lifecycle() -> void:
	var attacker: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
	var victim: SpazBody = _actor(Vector3(0.0, 0.52, -0.71))
	_focus = victim
	var ragdoll: RagdollComponent = victim.get_node("Ragdoll") as RagdollComponent
	ragdoll.knock_down()
	await _steps(6)
	(attacker.get_node("Punch") as PunchComponent).try_punch()
	await _steps(36)
	var torso: RigidBody3D = ragdoll.get_physics_body()
	_check(_hits.size() == 1 and is_instance_valid(torso) and torso.linear_velocity.is_finite()
		and _launch.z < -0.5 * MovementComponent.DEFAULT_FEEL.punch_base_impulse, "ragdoll limbs resolve to one health hit and the rig receives the push")
	await _reset()

	attacker = _actor(Vector3(0.0, 0.52, 0.0))
	var prop: RigidBody3D = RigidBody3D.new()
	prop.position = Vector3(0.0, 0.72, -0.63)
	prop.gravity_scale = 0.0
	prop.collision_layer = 1 << 4
	prop.collision_mask = 0
	prop.add_child(_sphere(0.225))
	_fixtures.add_child(prop)
	_focus = prop
	await _steps(6)
	(attacker.get_node("Punch") as PunchComponent).try_punch()
	await _steps(36)
	_check(_hits.is_empty() and prop.linear_velocity.z < -0.5 * MovementComponent.DEFAULT_FEEL.punch_base_impulse,
		"punch bats a bomb-class body away")
	await _reset()
	# As in the original a real bomb on the floor flies off, much faster from a run, with its fuse still lit.
	var flown: Array[float] = []
	for speed: float in [0.0, MovementComponent.DEFAULT_FEEL.punch_full_speed]:
		attacker = _actor(Vector3(0.0, 0.52, 0.0))
		await _steps(30)
		var bomb: BombBase = (load("res://scenes/weapons/bomb_basic.tscn") as PackedScene).instantiate() as BombBase
		bomb.position = Vector3(attacker.global_position.x, 0.31, attacker.global_position.z - 0.7)
		_fixtures.add_child(bomb)
		_focus = bomb
		await _steps(6)
		for part: RigidBody3D in attacker.parts:
			part.linear_velocity = Vector3(0.0, 0.0, -speed)
		(attacker.get_node("Punch") as PunchComponent).try_punch()
		var fastest: float = 0.0
		for step: int in 40:
			await _steps(1)
			if is_instance_valid(bomb):
				fastest = maxf(fastest, -bomb.linear_velocity.z)
		flown.append(fastest if is_instance_valid(bomb) and bomb.get_fuse_time_left() > 0.0 else 0.0)
		await _reset()
	_check(flown[0] > MovementComponent.DEFAULT_FEEL.punch_base_impulse and flown[1] > 2.0 * flown[0]
		and flown[1] <= PunchComponent.BOMB_MAX_SPEED and flown[1] > MovementComponent.DEFAULT_FEEL.punch_run_impulse,
		"a punched bomb flies off faster than a person would, and far faster from a run (%.1f / %.1f m/s)" % [flown[0], flown[1]])

	attacker = _actor(Vector3(0.0, 0.52, 0.0))
	victim = _actor(Vector3(0.0, 0.52, -0.8))
	_focus = victim
	EventBus.entity_hit.connect(_delete_victim, CONNECT_ONE_SHOT)
	await _steps(30)
	(attacker.get_node("Punch") as PunchComponent).try_punch()
	await _steps(36)
	_check(_hits.size() == 1 and not is_instance_valid(victim), "subscriber can queue deletion on contact")
	await _reset()
	var before: float = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	for cycle: int in range(50):
		var actor: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
		(actor.get_node("Punch") as PunchComponent).try_punch()
		actor.queue_free()
		await _steps(1)
	_check(is_equal_approx(before, Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
		"50 active punches and actor deletions add zero orphan nodes")


func _latency() -> void:
	var actor: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
	var punch: PunchComponent = actor.get_node("Punch") as PunchComponent
	var rendered: bool = DisplayServer.get_name() != "headless"
	if rendered:
		var camera: Camera3D = Camera3D.new()
		camera.position = Vector3(3.0, 2.0, -4.0)
		var lighting: Environment = Environment.new()
		lighting.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		lighting.ambient_light_color = Color.WHITE
		lighting.ambient_light_energy = 0.8
		camera.environment = lighting
		add_child(camera)
		camera.look_at(Vector3.UP)
		punch.try_punch()
		await _steps(130)
	var probe: AUDIT.Probe = AUDIT.Probe.new()
	var observer: StartObserver = StartObserver.new()
	observer.punch = punch
	observer.body = actor
	observer.probe = probe
	actor.add_child(probe)
	actor.add_child(observer)
	probe.finished.connect(_capture_latency, CONNECT_ONE_SHOT)
	if probe.start(ACTION, SAMPLES, 460_000, rendered):
		var deadline: int = Time.get_ticks_usec() + 9_000_000
		while _report.is_empty() and Time.get_ticks_usec() < deadline:
			await get_tree().process_frame
	_check(_report.get("passed", false), "punch onset respects input and frame budgets")
	print("T-104 PUNCH_LATENCY ", JSON.stringify(_report))


func _actor(at: Vector3, slot: int = 1, sturdy: bool = false) -> SpazBody:
	var actor: SpazBody = _scene.instantiate() as SpazBody
	actor.position = at
	if sturdy:
		var config: CharacterConfig = HealthComponent.DEFAULT_CHARACTER.duplicate() as CharacterConfig
		config.knockout_damage_percent = 1000.0
		(actor.get_node("Health") as HealthComponent).character_config = config
	var movement: MovementComponent = actor.get_node("Movement") as MovementComponent
	movement.player_slot = slot
	_fixtures.add_child(actor)
	movement.set_physics_process(false)
	movement.set_process_input(false)
	return actor


func _sphere(radius: float) -> CollisionShape3D:
	var collider: CollisionShape3D = CollisionShape3D.new()
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = radius
	collider.shape = sphere
	return collider


func _add_floor() -> void:
	_box(self, Vector3(0.0, -0.5, 0.0), Vector3(12.0, 1.0, 12.0))


func _box(parent: Node3D, at: Vector3, size: Vector3) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.position = at
	body.add_child(collision)
	parent.add_child(body)


func _capture_hit(entity: Node3D, damage: float, stun: float) -> void:
	if entity != _focus:
		return
	_hits.append(Vector2(damage, stun))
	var body: SpazBody = entity as SpazBody
	if body != null:
		var momentum: Vector3 = Vector3.ZERO
		for part: RigidBody3D in body.parts:
			momentum += part.mass * PhysicsServer3D.body_get_direct_state(part.get_rid()).linear_velocity
		_launch = momentum / body.total_mass()


func _delete_victim(entity: Node3D, _damage: float, _stun: float) -> void:
	if is_instance_valid(entity) and entity.is_inside_tree():
		entity.queue_free()


func _capture_latency(report: Dictionary) -> void:
	_report = report


func _tap(action: StringName) -> void:
	var press: InputEventAction = InputEventAction.new()
	press.action = action
	press.pressed = true
	press.strength = 1.0
	Input.parse_input_event(press)
	var release: InputEventAction = InputEventAction.new()
	release.action = action
	Input.parse_input_event(release)


func _tap_key(code: Key) -> void:
	var press: InputEventKey = InputEventKey.new()
	press.physical_keycode = code
	press.keycode = code
	press.pressed = true
	Input.parse_input_event(press)
	var release: InputEventKey = press.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)


func _tap_gamepad(device: int) -> void:
	var press: InputEventJoypadButton = InputEventJoypadButton.new()
	press.device = device
	press.button_index = JOY_BUTTON_X
	press.pressed = true
	Input.parse_input_event(press)
	var release: InputEventJoypadButton = press.duplicate() as InputEventJoypadButton
	release.pressed = false
	Input.parse_input_event(release)


func _steps(count: int) -> void:
	for index: int in range(count):
		await get_tree().physics_frame


func _reset() -> void:
	for child: Node in _fixtures.get_children():
		child.queue_free()
	_focus = null
	_hits.clear()
	_launch = Vector3.ZERO
	await _steps(4)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FAIL ", label)


## `value` is `wanted` or up to `slack` above it.
func _near_above(value: float, wanted: float, slack: float) -> bool:
	return value >= wanted - 0.0001 and value <= wanted + slack + 0.0001
