extends Node
## GODOT_MCP_RUNTIME=0 godot --headless --path . res://tests/test_m1_health_ragdoll.tscn

const WEAPON: WeaponResource = preload("res://config/weapon_resource.tres")

var _player_scene: PackedScene
var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_player_scene = load("res://scenes/characters/player_graybox.tscn") as PackedScene
	var arena: PackedScene = load("res://scenes/arenas/arena_graybox.tscn") as PackedScene
	add_child(arena.instantiate())
	await _ground_recovery()
	await _air_and_fall()
	await _burst_and_lifecycle()
	await _dead_look()
	print("T-103 HP/STUN/RAGDOLL %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)


func _ground_recovery() -> void:
	var actor: SpazBody = _spawn(Vector3(0.0, 1.0, 0.0), null, true)
	var health: HealthComponent = actor.get_node("Health") as HealthComponent
	var rag: RagdollComponent = actor.get_node("Ragdoll") as RagdollComponent
	await _steps(100)
	_check(_live(actor) and actor.is_on_floor(), "actor settled on Layer 1")
	if not _live(actor):
		return
	_check(health.current_health == 100.0 and health.current_stun == 0.0, "null config falls back")
	_check(not health.apply_hit(-1.0, 0.0) and not health.apply_hit(0.0, -1.0)
		and not health.apply_hit(INF, 0.0) and not health.apply_hit(0.0, NAN)
		and not EventBus.publish_entity_hit(null, 1.0, 1.0)
		and health.apply_hit(0.0, 0.0), "invalid and zero payloads")
	health.apply_hit(15.0, 0.0)
	health.apply_hit(0.0, 40.0)
	_check(health.current_health == 85.0 and health.current_stun == 40.0, "independent HP and stun")
	# Stun holds for stun_decay_delay_seconds after the last hit (PO 2026-12-18), then drains.
	await _steps(roundi(HealthComponent.DEFAULT_CHARACTER.stun_decay_delay_seconds * Engine.physics_ticks_per_second) - 12)
	_check(is_equal_approx(health.current_stun, 40.0), "stun holds right after the hit")
	await _steps(36)
	_check(health.current_stun < 40.0 and health.current_stun > 0.0, "partial stun decays")
	for hit: int in range(3):
		EventBus.publish_entity_hit(actor, 0.0, 25.0)
	_check(rag.is_ragdolled() and health.current_health == 85.0
		and not actor.jump() and not actor.punch(), "light hits accumulate and disable input immediately")
	await _steps(72)
	var torso: RigidBody3D = rag.get_physics_body()
	_check(_live(torso) and _finite_body(actor) and actor.balance == 0.0, "muscles are off while down")
	_check(not _live(torso) or (torso.global_basis.y.dot(Vector3.UP) < 0.80 and actor.head().global_position.y < 0.7),
		"a stationary character actually tips over")
	var ceiling: StaticBody3D = _box(Vector3(0.0, 1.24, 0.0), Vector3(4.0, 0.22, 4.0))
	await _steps(60)
	_check(_live(actor) and _finite_body(actor) and actor.head().global_position.y < 1.14, "a low ceiling stays above the head")
	ceiling.queue_free()
	_check(await _wait_until_up(actor, rag, 120), "gets up by itself")
	if not _live(actor):
		return
	_check(await _wait_until_standing(actor), "stands with its muscles back")
	for hit: int in range(4):
		EventBus.publish_entity_hit(actor, 0.0, 25.0)
	EventBus.publish_entity_hit(actor, 5.0, 0.0)
	var slept: int = 0
	while _live(actor) and actor.knockout_left > 0.05 and slept < 600:
		slept += 1
		await get_tree().physics_frame
	EventBus.publish_entity_hit(actor, 0.0, 25.0)
	_check(rag.is_ragdolled() and actor.knockout_left > 0.2 and health.current_health == 80.0, "a hit while down keeps it down longer")
	var stood: bool = false
	var carried_speed: float = 0.0
	for frame: int in range(360):
		await get_tree().physics_frame
		if not _live(actor):
			break
		if not rag.is_ragdolled():
			stood = true
			carried_speed = actor.velocity.x
			break
		if actor.knockout_left < 0.1:
			actor.velocity = Vector3(0.75, actor.velocity.y, actor.velocity.z)
	_check(stood and health.current_stun == 0.0, "back in control with the stun cleared")
	_check(stood and carried_speed > 0.25, "get-up retains horizontal momentum")
	_check(await _wait_until_standing(actor), "stands again")
	if _live(actor):
		var input: InputEventAction = InputEventAction.new()
		input.action = &"p1_move_up"
		input.pressed = true
		actor.velocity = Vector3.ZERO
		Input.parse_input_event(input)
		Input.flush_buffered_events()
		await _steps(2)
		var ball: RID = actor.parts[SpazBody.Part.ROLLER].get_rid()
		var spin: Vector3 = PhysicsServer3D.body_get_state(ball, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY)
		_check(spin.x < -0.2, "first movement input rolls the recovered character's ball within one frame")
		var release: InputEventAction = InputEventAction.new()
		release.action = input.action
		Input.parse_input_event(release)
		Input.flush_buffered_events()
		actor.queue_free()
	await get_tree().process_frame


func _air_and_fall() -> void:
	var config: CharacterConfig = CharacterConfig.new()
	config.max_health = 275.0
	config.stun_threshold = 36.0
	config.ragdoll_recovery_seconds = 0.75
	var grounded: SpazBody = _spawn(Vector3(0.0, 0.84, 0.0), config)
	var airborne: SpazBody = _spawn(Vector3(2.0, 14.0, 0.0), config)
	var grounded_rag: RagdollComponent = grounded.get_node("Ragdoll") as RagdollComponent
	var airborne_rag: RagdollComponent = airborne.get_node("Ragdoll") as RagdollComponent
	var air_health: HealthComponent = airborne.get_node("Health") as HealthComponent
	EventBus.publish_entity_hit(grounded, 1.0, 36.0)
	EventBus.publish_entity_hit(airborne, 1.0, 36.0)
	var ground_started: bool = await _wait_until_up(grounded, grounded_rag, 150)
	_check(ground_started and _live(airborne)
		and airborne_rag.is_ragdolled()
		and airborne.knockout_left > 0.10 and air_health.current_health == 274.0,
		"resource thresholds and slower airborne recovery")
	EventBus.publish_entity_hit(grounded, 999999.0, 0.0)
	airborne.queue_free()
	await _steps(240)
	_check(_live(grounded) and grounded_rag.is_ragdolled() and grounded.dead
		and grounded.balance == 0.0, "lethal hit: never gets up again")
	grounded.queue_free()
	var falling: SpazBody = _spawn(Vector3(9.0, 0.8, 0.0))
	var falling_health: HealthComponent = falling.get_node("Health") as HealthComponent
	var falling_rag: RagdollComponent = falling.get_node("Ragdoll") as RagdollComponent
	EventBus.publish_entity_hit(falling, 0.0, 100.0)
	await _steps(190)
	_check(_live(falling) and falling_health.is_dead and falling_health.current_health == 0.0
		and falling_rag.is_ragdolled(), "arena hazard kills a falling ragdoll")
	falling.queue_free()
	await get_tree().process_frame


func _burst_and_lifecycle() -> void:
	var actor: SpazBody = _spawn(Vector3(0.0, 3.0, 0.0))
	var health: HealthComponent = actor.get_node("Health") as HealthComponent
	var rag: RagdollComponent = actor.get_node("Ragdoll") as RagdollComponent
	var weapon: WeaponResource = WEAPON.duplicate() as WeaponResource
	var bounded: bool = true
	for force: float in [0.0, -500.0, 999999.0]:
		weapon.explosion_impulse = force
		var impulse: Vector3 = weapon.calculate_explosion_impulse(actor.global_position, actor.global_position)
		var expected: Vector3 = Vector3.UP * clampf(force, 0.0, WeaponResource.MAX_IMPULSE)
		bounded = bounded and impulse.is_finite() and impulse.is_equal_approx(expected)
	_check(bounded, "extreme impulses and zero-distance up direction")
	var same_frame: int = Engine.get_physics_frames()
	for hit: int in range(100):
		actor.velocity += weapon.calculate_explosion_impulse(actor.global_position, actor.global_position)
		EventBus.publish_entity_hit(actor, 0.0, 100.0)
	_check(Engine.get_physics_frames() == same_frame and rag.is_ragdolled(), "100 simultaneous hit deliveries")
	await _steps(12)
	_check(_finite_body(actor), "burst leaves every part finite and speed-bounded")
	for hit: int in range(30):
		EventBus.publish_entity_hit(actor, 0.0, 1.0)
		await _steps(6)
	_check(_live(actor) and not health.is_dead and _finite_body(actor), "30 repeated hit events at 0.05 s intervals")
	actor.queue_free()
	var falling: SpazBody = _spawn(Vector3(0.0, 3.0, 0.0))
	var falling_rag: RagdollComponent = falling.get_node("Ragdoll") as RagdollComponent
	falling.velocity.y = -120.0
	falling_rag.knock_down()
	falling._physics_process(0.5)
	await _steps(16)
	var landed: RigidBody3D = falling_rag.get_physics_body()
	_check(_live(landed) and landed.global_position.y > 0.0 and landed.global_position.y < 1.2
		and _finite_body(falling), "0.5 s processing spike and high-speed contact keep the rig above the floor")
	falling.queue_free()
	await get_tree().process_frame
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for cycle: int in range(50):
		# Alternate subscriber order so deletion happens both before and after HP processes the hit.
		if cycle % 2 == 0:
			EventBus.entity_hit.connect(_delete_on_hit, CONNECT_ONE_SHOT)
		var victim: SpazBody = _spawn(Vector3(0.0, 1.0, 0.0))
		if cycle % 2 == 1:
			var victim_rag: RagdollComponent = victim.get_node("Ragdoll") as RagdollComponent
			victim_rag.knock_down()
			await _steps(4)
			EventBus.entity_hit.connect(_delete_on_hit, CONNECT_ONE_SHOT)
		EventBus.publish_entity_hit(victim, 50.0, 100.0)
		await _steps(4)
		if is_instance_valid(victim):
			_check(false, "same-frame deletion")
			victim.queue_free()
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans,
		"same-frame deletion in both subscriber orders and zero new orphans in 50 cycles")


func _delete_on_hit(entity: Node3D, _damage: float, _stun: float) -> void:
	if _live(entity):
		entity.queue_free()


## A dead body stays whole (like the original), burns to charcoal by 0.8 s and shrinks away from
## 1.75 s, gone at 2 s like the original (N:4740-4760).
func _dead_look() -> void:
	var actor: SpazBody = _spawn(Vector3(-9.0, 0.6, 4.0))
	await _steps(60)
	var torso_to_head: float = actor.torso().global_position.distance_to(actor.head().global_position)
	EventBus.publish_entity_hit(actor, 1000.0, 100.0)
	await _steps(2)
	var health: HealthComponent = actor.get_node("Health") as HealthComponent
	_check(health.is_dead and actor.dead, "a lethal hit kills")
	await _steps(roundi(0.4 * Engine.physics_ticks_per_second))
	var burnt: float = float(actor.visual.get("_burnt"))
	_check(burnt > 0.2 and burnt < 0.9 and actor.visual.death_scale == 1.0,
		"at 0.4 s it is burning (%.2f), still full size" % burnt)
	await _steps(roundi(0.6 * Engine.physics_ticks_per_second))
	var whole: bool = actor.torso().global_position.distance_to(actor.head().global_position) < torso_to_head + 0.1
	_check(whole, "the dead body stays in one piece (head %.2f m from the torso, %.2f alive)" % [
		actor.torso().global_position.distance_to(actor.head().global_position), torso_to_head])
	burnt = float(actor.visual.get("_burnt"))
	_check(burnt == 1.0, "at 1 s it is charcoal black (%.2f)" % burnt)
	await _steps(roundi(0.7 * Engine.physics_ticks_per_second))
	burnt = float(actor.visual.get("_burnt"))
	_check(burnt == 1.0 and actor.visual.death_scale == 1.0, "at 1.7 s it is still black, not yet shrinking")
	await _steps(roundi(0.2 * Engine.physics_ticks_per_second))
	_check(actor.visual.death_scale < 0.7, "at 1.9 s it shrinks away (scale %.2f)" % actor.visual.death_scale)
	actor.queue_free()
	await get_tree().process_frame


func _spawn(at: Vector3, config: CharacterConfig = null, override_config: bool = false) -> SpazBody:
	var actor: SpazBody = _player_scene.instantiate() as SpazBody
	var health: HealthComponent = actor.get_node("Health") as HealthComponent
	if override_config or is_instance_valid(config):
		health.character_config = config
	actor.position = at
	add_child(actor)
	return actor


func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	body.position = at
	add_child(body)
	return body


func _wait_until_up(actor: SpazBody, rag: RagdollComponent, frames: int) -> bool:
	for frame: int in range(frames):
		await get_tree().physics_frame
		if not _live(actor) or not _live(rag):
			return false
		if not rag.is_ragdolled():
			return true
	return false


## Upright on its feet within a second of getting its muscles back.
func _wait_until_standing(actor: SpazBody) -> bool:
	for frame: int in range(120):
		await get_tree().physics_frame
		if not _live(actor):
			return false
		if actor.is_on_floor() and actor.torso().global_basis.y.y > 0.9 and actor.head().global_position.y > 0.8 and actor.balance > 200.0:
			return true
	return false


func _finite_body(actor: SpazBody) -> bool:
	for part: RigidBody3D in actor.parts:
		if not part.global_transform.is_finite() or not part.angular_velocity.is_finite() \
				or not part.linear_velocity.is_finite() or part.linear_velocity.length() > 120.01:
			return false
	return actor.parts.size() == SpazBody.PART_NAMES.size()


func _steps(frames: int) -> void:
	for frame: int in range(frames):
		await get_tree().physics_frame


func _live(node: Node) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()


func _check(passed: bool, label: String) -> void:
	_checks += 1
	if not passed:
		_failures += 1
		printerr("T-103 FAIL: ", label)
