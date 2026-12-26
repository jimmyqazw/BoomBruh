extends Node3D
## GODOT_MCP_RUNTIME=0 godot --path . --disable-vsync res://tests/test_m1_carry.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const AUDIT = preload("res://tests/input_latency_audit.gd")
const AUDIT_ACTION: StringName = &"p1_bomb"


class InputObserver extends Node:
	var received: Callable

	func _input(event: InputEvent) -> void:
		if event.has_meta(AUDIT.Probe.INJECTED_AT) and event.is_action_pressed(AUDIT_ACTION):
			received.call(event)

var _fixtures: Node3D
var _checks: int = 0
var _failures: int = 0
var _pending_inputs: Array[InputEvent] = []
var _probe: AUDIT.Probe
var _report: Dictionary = {}
var _last_held: RigidBody3D
var _landings: Array[Vector3] = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Input.use_accumulated_input = false
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	_box(self, Vector3(0.0, -0.5, 0.0), Vector3(64.0, 1.0, 64.0))
	_fixtures = Node3D.new()
	add_child(_fixtures)
	await _controls()
	await _throws()
	await _grapple()
	await _grab_choice()
	await _no_ladder()
	await _cleanup_and_collision()
	await _ledge_hold()
	await _latency()
	print("T-106 CARRY %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)


func _controls() -> void:
	var actor: SpazBody = _actor(Vector3(0.0, 0.52, 0.0), 2)
	var carry: CarryComponent = actor.get_node("Carry") as CarryComponent
	var punch: PunchComponent = actor.get_node("Punch") as PunchComponent
	await _steps(12)
	_tap(&"p1_bomb")
	await _steps(4)
	_check(carry.held_body() == null, "player 1 input does not arm player 2")
	# Following the grip, not the bow on pulling it out (checked in test_m2_bombs).
	carry.pull_nod_speed = 0.0
	_tap(&"p2_bomb")
	await _steps(4)
	var bomb: BombBase = carry.held_body() as BombBase
	_check(_live(bomb) and _at_grip(bomb, carry, 0.2),
		"bomb button spawns a bomb at the grip")
	if not _live(bomb):
		await _reset()
		return
	var start: Vector3 = carry.global_position
	var fuse_start: float = bomb.get_fuse_time_left()
	Input.action_press(&"p2_move_right")
	await _steps(36)
	Input.action_release(&"p2_move_right")
	# A quarter of what the walk speed covers in 0.3 s, so PO feel changes never fail this.
	var expected: float = 0.25 * MovementComponent.DEFAULT_FEEL.walk_speed * 0.3
	_check(_at_grip(bomb, carry, 0.35)
		and carry.global_position.distance_to(start) > expected and bomb.get_fuse_time_left() < fuse_start,
		"bomb follows translation and turning while its fuse counts down")
	_tap(&"p2_punch")
	await _steps(4)
	_check(carry.held_body() == null and not punch.is_punching()
		and bomb.linear_velocity.y > 0.0, "punch button throws a held bomb instead of starting a swing")
	_tap(&"p2_bomb")
	await _steps(4)
	_check(carry.held_body() == null, "active spawned bomb occupies the player's bomb slot")
	_tap(&"p2_punch")
	_check(punch.is_punching(), "empty-handed punch still reaches T-104")
	await _reset()


func _throws() -> void:
	var neutral: Vector3 = await _sample_throw(Vector3.ZERO, 0.0, 10.0, true)
	var run: Vector3 = await _sample_throw(Vector3.FORWARD * 6.5, 0.0, 10.0, true)
	var jump: Vector3 = await _sample_throw(Vector3.UP * 2.97, 0.0, 10.0, true)
	var left: Vector3 = await _sample_throw(Vector3.ZERO, 0.09, 10.0, true)
	var right: Vector3 = await _sample_throw(Vector3.ZERO, -0.09, 10.0, true)
	_check(absf(neutral.y - sqrt(50.0)) < 0.25 and absf(neutral.z + sqrt(50.0)) < 0.25,
		"stationary throw uses the configured 45 degree launch")
	_check(absf(run.z - neutral.z + 6.5) < 0.25 and absf(run.y - neutral.y) < 0.25,
		"running momentum is inherited once")
	_check(absf(jump.y - neutral.y - 2.97) < 0.25, "jump momentum is inherited once")
	# The grip is overhead like the original (T-200b), so the spin lever arm is short.
	# Measured against the straight throw: an idle character sways a little.
	var swing: Vector2 = Vector2(left.x - neutral.x, right.x - neutral.x)
	_check(swing.x < -0.05 and swing.y > 0.05 and absf(swing.x + swing.y) < 0.1,
		"opposite yaw rates add opposite tangential velocity")
	_check(_landings.size() == 5 and _landings[1].z < _landings[0].z - 2.0
		and _landings[2].z < _landings[0].z - 0.5
		and _landings[3].x < _landings[0].x - 0.05 and _landings[4].x > _landings[0].x + 0.05,
		"running, jumping, and spin produce distinct landings")
	for speed: float in [0.0, -500.0, 999999.0]:
		var launch: Vector3 = await _sample_throw(Vector3.ZERO, 0.0, speed)
		_check(launch.is_finite() and launch.length() <= 120.1
			and (launch.length() < 0.25 if speed <= 0.0 else launch.y > 80.0), "extreme throw speed %.0f" % speed)


func _sample_throw(velocity: Vector3, yaw: float, speed: float, record_landing: bool = false) -> Vector3:
	var actor: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
	var movement: MovementComponent = actor.get_node("Movement") as MovementComponent
	movement.set_physics_process(false)
	var carry: CarryComponent = actor.get_node("Carry") as CarryComponent
	# Throw maths only: no bow on pulling the bomb out (that is checked in test_m2_bombs).
	carry.pull_nod_speed = 0.0
	await _steps(60)
	_tap(AUDIT_ACTION)
	await _steps(60)
	var bomb: BombBase = carry.held_body() as BombBase
	if not _live(bomb):
		await _reset()
		return Vector3(INF, INF, INF)
	var sample: Array[Vector3] = []
	carry.held_changed.connect(func(_body: RigidBody3D) -> void:
		if _live(bomb):
			sample.append(bomb.linear_velocity)
	, CONNECT_ONE_SHOT)
	var contacts: Array[Vector3] = []
	if record_landing:
		bomb.max_contacts_reported = 1
		bomb.contact_monitor = true
		bomb.body_entered.connect(func(body: Node) -> void:
			if _live(bomb) and body is StaticBody3D and contacts.is_empty():
				contacts.append(bomb.global_position)
		)
	var mover: MovementComponent = actor.get_node("Movement") as MovementComponent
	var tuned: FeelConfig = mover.feel_config.duplicate() as FeelConfig
	mover.feel_config = tuned
	# T-106 checks the throw mechanics with one plain 45 degree throw: no idle/aimed split, quick-throw
	# factor or partial momentum (T-200b parity values are checked by tests/parity).
	tuned.idle_throw_elevation = 45.0
	tuned.bomb_throw_elevation = 45.0
	tuned.quick_throw_seconds = 0.0
	tuned.quick_throw_lift_speed = 0.0
	tuned.throw_velocity_inherit_ratio = 1.0
	# Mutate after assignment so the carry guards, not the config validator, see the extreme value.
	tuned.throw_speed = speed
	tuned.idle_throw_speed = speed
	actor.velocity = velocity
	actor.rotation.y = yaw
	_tap(&"p1_grab")
	await _steps(4)
	var measured: Vector3 = sample[0] if not sample.is_empty() else Vector3(INF, INF, INF)
	if record_landing:
		for frame: int in range(330):
			if not _live(bomb) or not contacts.is_empty():
				break
			await get_tree().physics_frame
		if not contacts.is_empty():
			_landings.append(contacts[0])
	await _reset()
	return measured


func _grapple() -> void:
	var actor: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
	var victim: SpazBody = _actor(Vector3(0.0, 0.52, -0.70), 2)
	var carry: CarryComponent = actor.get_node("Carry") as CarryComponent
	var rag: RagdollComponent = victim.get_node("Ragdoll") as RagdollComponent
	await _steps(10)
	(victim.get_node("Health") as HealthComponent).grant_spawn_protection()
	_tap(&"p1_grab")
	await _catch()
	_check(carry.held_body() == null and not rag.is_ragdolled(), "a spawn-protected opponent cannot be grabbed")
	(victim.get_node("Health") as HealthComponent).grant_spawn_protection(0.0)
	rag.knock_down()
	await _cooldown()
	_tap(&"p1_grab")
	await _catch()
	# The original grabs the head or the torso, whichever the pickup sphere reaches first.
	var torso: RigidBody3D = carry.held_body() if carry.held_body() in [victim.head(), victim.torso()] else rag.get_physics_body()
	_check(_live(torso) and carry.held_body() == torso, "stunned head or torso follows the grip")
	if not _live(torso) or carry.held_body() != torso:
		await _reset()
		return
	var rival: SpazBody = _actor(Vector3(0.30, 0.52, 0.05), 2)
	var rival_carry: CarryComponent = rival.get_node("Carry") as CarryComponent
	# Standing players can be grabbed now (T-200b); protect the holder so only the torso is in reach.
	(actor.get_node("Health") as HealthComponent).grant_spawn_protection()
	_tap(&"p2_grab")
	await _catch()
	_check(rival_carry.held_body() == null and carry.held_body() == torso, "one target has one holder")
	rival.queue_free()
	await _steps(164)
	# The knockout may wear off while held (the original does not know it is held), but with no footing
	# in the air the balance stays at zero, so it cannot stand.
	_check(victim.balance == 0.0 and not victim.footing and _at_grip(torso, carry, 0.5) and carry.held_body() == torso,
		"the suspended character does not stand before release")
	_tap(&"p1_grab")
	await _steps(6)
	# Held by the head, the head swings back toward the body; the body as a whole flies up.
	_check(carry.held_body() == null and victim.torso().linear_velocity.y > 0.0
		and victim.torso().linear_velocity.is_finite(), "the stunned character is thrown as a live rig")
	await _reset()


## PO 2026-12-25: two who hold and throw each other cannot climb into the air together: whoever is thrown lets go of the
## thrower, and with neither on the ground a throw is weak.
func _no_ladder() -> void:
	var fast: Array[float] = []
	var let_go: bool = true
	for up: float in [0.0, 6.0]:
		var low: SpazBody = _actor(Vector3(0.0, 0.52 + up, 0.0))
		var high: SpazBody = _actor(Vector3(0.0, 0.52 + up, -0.70), 2)
		await _steps(20 if up == 0.0 else 3)
		var holder: CarryComponent = low.get_node("Carry") as CarryComponent
		var held: CarryComponent = high.get_node("Carry") as CarryComponent
		holder._attach(high.torso())
		held._attach(low.torso())
		await _steps(8)
		var speeds: Array[float] = []
		held.held_changed.connect(func(_body: RigidBody3D) -> void: speeds.append(low.velocity.y - high.velocity.y), CONNECT_ONE_SHOT)
		held.request_throw()
		await _steps(3)
		let_go = let_go and holder.held_body() == null and held.held_body() == null
		fast.append(speeds[0] if not speeds.is_empty() else INF)
		await _reset()
	print("  thrown up by the one they hold: %.1f m/s from the ground, %.1f in the air" % [fast[0], fast[1]])
	_check(let_go, "one thrown by the character they hold lets go")
	_check(fast[1] < fast[0] * 0.6, "in the air a character is thrown weakly")


## PO 2026-12-23: people are held by the body, never the head. When they hold something, a grab face
## to face at arm's length takes the thing; up close, or from the side or behind, the person.
func _grab_choice() -> void:
	var by_body: bool = true
	for gap: float in [0.6, 0.8, 1.0]:
		var hunter: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
		var prey: SpazBody = _actor(Vector3(0.0, 0.52, -gap), 2)
		await _steps(30)
		_tap(&"p1_grab")
		await _catch()
		by_body = by_body and (hunter.get_node("Carry") as CarryComponent).held_body() == prey.torso()
		await _reset()
	_check(by_body, "a character is held by the body, not the head")
	# [distance, way the holder faces, whether the thing is taken]
	var cases: Array[Array] = [[0.95, PI, true], [0.5, PI, false], [0.95, 0.0, false], [0.95, PI * 0.5, false]]
	var wrong: PackedStringArray = []
	for thing: String in ["bomb", "flag"]:
		for entry: Array in cases:
			var taker: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
			var holder: SpazBody = _actor(Vector3(0.0, 0.52, -1.6), 2)
			holder.rotation.y = entry[1]
			await _steps(20)
			var carry: CarryComponent = holder.get_node("Carry") as CarryComponent
			var item: RigidBody3D
			if thing == "bomb":
				item = _bomb(carry.global_position)
			else:
				item = (load("res://scenes/items/game_flag.tscn") as PackedScene).instantiate() as RigidBody3D
				item.position = carry.global_position
				_fixtures.add_child(item)
				CarryComponent.register_grabbable(item)
			carry._attach(item)
			await _steps(40)
			# Put the taker at the wanted distance from where the holder ended up.
			var shift: Vector3 = holder.torso().global_position + Vector3(0.0, 0.0, entry[0]) - taker.torso().global_position
			shift.y = 0.0
			for part: RigidBody3D in taker.parts:
				part.global_position += shift
			await _steps(1)
			_tap(&"p1_grab")
			await _catch()
			var got: RigidBody3D = (taker.get_node("Carry") as CarryComponent).held_body()
			var fine: bool = got == item and carry.held_body() == null if entry[2] else got == holder.torso() and carry.held_body() == item
			if not fine:
				wrong.append("%s %.2f m %d deg" % [thing, entry[0], roundi(rad_to_deg(entry[1]))])
			await _reset()
	_check(wrong.is_empty(), "face to face at arm's length takes the bomb or flag, up close or from elsewhere the person (wrong: %s)" % ", ".join(wrong))
	var thief: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
	var safe: SpazBody = _actor(Vector3(0.0, 0.52, -0.95), 2)
	safe.rotation.y = PI
	await _steps(20)
	var safe_carry: CarryComponent = safe.get_node("Carry") as CarryComponent
	var kept: BombBase = _bomb(safe_carry.global_position)
	safe_carry._attach(kept)
	(safe.get_node("Health") as HealthComponent).grant_spawn_protection()
	await _steps(10)
	_tap(&"p1_grab")
	await _catch()
	_check((thief.get_node("Carry") as CarryComponent).held_body() == null and safe_carry.held_body() == kept,
		"nothing is taken from a spawn-protected holder")
	await _reset()


func _cleanup_and_collision() -> void:
	var actor: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
	var carry: CarryComponent = actor.get_node("Carry") as CarryComponent
	var bomb: BombBase = _bomb(Vector3(0.0, 0.40, -0.78))
	var wall: StaticBody3D = _box(_fixtures, Vector3(0.0, 1.0, -0.60), Vector3(3.0, 2.0, 0.04))
	await _steps(6)
	_tap(&"p1_grab")
	carry._physics_process(0.5)
	await _steps(4)
	_check(carry.held_body() == null, "thin obstacle prevents a grab during a 0.5 s spike")
	wall.queue_free()
	await _cooldown()
	_tap(&"p1_grab")
	await _catch()
	_check(carry.held_body() == bomb, "loose bomb can be grabbed once the path is open")
	EventBus.publish_entity_hit(actor, 1.0, 0.0)
	await _steps(4)
	_check(carry.held_body() == null and not bomb.has_meta(CarryComponent.HOLDER_META),
		"holder damage drops and unlocks the bomb")
	bomb.queue_free()
	await _steps(4)
	_tap(AUDIT_ACTION)
	await _steps(4)
	bomb = carry.held_body() as BombBase
	if _live(bomb):
		var barrier: StaticBody3D = _box(_fixtures, Vector3(0.4, 1.8, -0.4), Vector3(0.04, 0.9, 0.9))
		await _steps(4)
		actor.position.x += 0.8
		carry._physics_process(0.5)
		_check(carry.held_body() == null and bomb.global_position.x < 0.4,
			"carried bomb does not tunnel through a thin obstacle on a lag spike")
		barrier.queue_free()
		bomb.queue_free()
		await _steps(4)
	else:
		_check(false, "carried bomb available for lag spike")
	for press: int in range(30):
		_tap(AUDIT_ACTION)
		await _steps(6)
	_check(_live(actor) and (carry.held_body() == null or actor.is_holding()),
		"30 button presses at 0.05 s intervals keep the hold state coherent")
	await _reset()

	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var cleared: bool = true
	for cycle: int in range(50):
		actor = _actor(Vector3(0.0, 0.52, 0.0))
		carry = actor.get_node("Carry") as CarryComponent
		_tap(AUDIT_ACTION)
		await _steps(4)
		bomb = carry.held_body() as BombBase
		cleared = cleared and _live(bomb)
		if not _live(bomb):
			await _reset()
			continue
		if cycle % 3 == 0:
			bomb.queue_free()
			carry.request_throw()
			await _steps(4)
			cleared = cleared and carry.held_body() == null
		elif cycle % 3 == 1:
			actor.queue_free()
			await _steps(4)
			cleared = cleared and _live(bomb) and not bomb.has_meta(CarryComponent.HOLDER_META)
		else:
			bomb.request_explosion()
			await _steps(6)
			cleared = cleared and not is_instance_valid(bomb) and carry.held_body() == null
		await _reset()
	_check(cleared and int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans,
		"50 cycles of target deletion, holder deletion, and held detonation leave no orphans")


func _latency() -> void:
	var actor: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
	var carry: CarryComponent = actor.get_node("Carry") as CarryComponent
	if DisplayServer.get_name() != "headless":
		_camera()
	await _steps(120)
	_probe = AUDIT.Probe.new()
	add_child(_probe)
	var observer: InputObserver = InputObserver.new()
	observer.received = _record_input
	add_child(observer)
	carry.held_changed.connect(_acknowledge_change)
	_probe.finished.connect(_finish_probe, CONNECT_ONE_SHOT)
	var rendered: bool = DisplayServer.get_name() != "headless"
	_check(_probe.start(AUDIT_ACTION, 120, AUDIT.Probe.DEFAULT_INTERVAL_USEC, rendered), "start carry latency probe")
	var deadline: SceneTreeTimer = get_tree().create_timer(5.0)
	while _report.is_empty() and deadline.time_left > 0.0:
		await get_tree().process_frame
	print("T-106 CARRY_LATENCY ", JSON.stringify(_report))
	_check(_report.get("passed", false) and _report.get("acknowledged", 0) == 120,
		"120 mapped inputs meet action, frame, and drop budgets")
	await _reset()


func _record_input(event: InputEvent) -> void:
	_pending_inputs.append(event)


func _acknowledge_change(body: RigidBody3D) -> void:
	if not _pending_inputs.is_empty() and _live(_probe):
		_probe.acknowledge_action(_pending_inputs.pop_front())
	if body == null and _live(_last_held):
		_last_held.queue_free()
	_last_held = body


func _finish_probe(report: Dictionary) -> void:
	_report = report


func _camera() -> void:
	var camera: Camera3D = Camera3D.new()
	camera.position = Vector3(3.0, 3.0, 5.0)
	var environment: Environment = Environment.new()
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 0.75
	camera.environment = environment
	add_child(camera)
	camera.look_at(Vector3(0.0, 0.8, -0.3))


## Original: holding someone never breaks by itself, so a ledge lip between the holder and someone
## hanging over it keeps the hold.
func _ledge_hold() -> void:
	var actor: SpazBody = _actor(Vector3(0.0, 0.52, 0.0))
	var victim: SpazBody = _actor(Vector3(0.0, 0.52, -0.8), 2)
	var carry: CarryComponent = actor.get_node("Carry") as CarryComponent
	await _steps(60)
	_tap(&"p1_grab")
	await _catch()
	var held: RigidBody3D = carry.held_body()
	_check(held != null and SpazBody.of(held) == victim, "a character is grabbed for the ledge check")
	if held == null:
		await _reset()
		return
	_box(_fixtures, (held.global_position + carry.global_position) * 0.5, Vector3(3.0, 0.1, 0.1))
	var kept: bool = true
	for frame: int in range(120):
		if carry.held_body() == null:
			kept = false
			break
		held.apply_central_force(Vector3(0.0, -400.0, -150.0))
		await get_tree().physics_frame
	_check(kept, "a held character dragged over a ledge lip is not let go")
	await _reset()


func _actor(at: Vector3, slot: int = 1) -> SpazBody:
	var actor: SpazBody = PLAYER.instantiate() as SpazBody
	var movement: MovementComponent = actor.get_node("Movement") as MovementComponent
	movement.player_slot = slot
	actor.position = at
	_fixtures.add_child(actor)
	return actor


func _bomb(at: Vector3) -> BombBase:
	var bomb: BombBase = BOMB.instantiate() as BombBase
	bomb.position = at
	_fixtures.add_child(bomb)
	return bomb


func _box(parent: Node, at: Vector3, size: Vector3) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	body.position = at
	parent.add_child(body)
	return body


func _tap(action: StringName) -> void:
	var press: InputEventAction = InputEventAction.new()
	press.action = action
	press.pressed = true
	Input.parse_input_event(press)
	var release: InputEventAction = InputEventAction.new()
	release.action = action
	Input.parse_input_event(release)
	Input.flush_buffered_events()


func _reset() -> void:
	for child: Node in _fixtures.get_children():
		child.queue_free()
	await _steps(4)


## Original pickup: the catch comes a few steps after the press, and grabs have a cooldown.
func _catch() -> void:
	await _steps(ceili(CarryComponent.PICKUP_CATCH_DELAY * Engine.physics_ticks_per_second) + 2)


func _cooldown() -> void:
	await _steps(ceili(CarryComponent.PICKUP_COOLDOWN * Engine.physics_ticks_per_second) + 1)


func _steps(frames: int) -> void:
	for frame: int in range(frames):
		await get_tree().physics_frame


## Held bodies hang on a spring, so they swing around the grip.
func _at_grip(body: RigidBody3D, carry: CarryComponent, slack: float) -> bool:
	return body.global_position.distance_to(carry.global_position) < slack


func _live(node: Variant) -> bool:
	return is_instance_valid(node) and node is Node and node.is_inside_tree() and not node.is_queued_for_deletion()


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("T-106 FAIL: ", label)
