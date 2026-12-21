extends Node3D
## T-202 ice, T-203 sticky, T-204 impact and land mine checks (R3).
## Run: GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m2_bombs.tscn
## Optional: -- --only=ice|sticky|impact|mine|stress

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const ICE: PackedScene = preload("res://scenes/weapons/bomb_ice.tscn")
const STICKY: PackedScene = preload("res://scenes/weapons/bomb_sticky.tscn")
const IMPACT: PackedScene = preload("res://scenes/weapons/bomb_impact.tscn")
const MINE: PackedScene = preload("res://scenes/weapons/bomb_mine.tscn")
const BASIC: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")

var _checks: int = 0
var _failures: int = 0
var _fixtures: Node3D
var _hits: Dictionary = {}
var _blasts: Array[float] = []


func _ready() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(80.0, 1.0, 80.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position.y = -0.5
	add_child(floor_body)
	_fixtures = Node3D.new()
	add_child(_fixtures)
	EventBus.entity_hit.connect(func(entity: Node3D, damage: float, _stun: float) -> void:
		if is_instance_valid(entity):
			_hits[entity.get_instance_id()] = float(_hits.get(entity.get_instance_id(), 0.0)) + damage)
	EventBus.explosion_occurred.connect(func(_at: Vector3, radius: float) -> void: _blasts.append(radius))
	var only: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.substr(7)
	if only == "" or only == "ice":
		await _ice()
	if only == "" or only == "sticky":
		await _sticky()
	if only == "" or only == "impact":
		await _impact()
	if only == "" or only == "mine":
		await _mine()
	if only == "" or only == "stress":
		await _stress()
	print("T-202..204 BOMBS %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)


# ---------------------------------------------------------------------- ice
func _ice() -> void:
	var near: SpazBody = _actor(Vector3(1.0, 0.0, 0.0))
	var far: SpazBody = _actor(Vector3(2.6, 0.0, 3.0), 2)
	var shielded: SpazBody = _actor(Vector3(-1.0, 0.0, 0.0), 2)
	await _frames(2)
	_status(shielded).apply_powerup(load("res://config/powerups/shield.tres") as PowerupResource)
	var ice: BombBase = _bomb(ICE, Vector3(0.0, 0.3, 0.0))
	ice.request_explosion()
	await _frames(3)
	_check(_status(near).is_frozen(), "ice blast freezes a character inside its radius")
	_check(not _status(far).is_frozen(), "ice blast leaves characters outside its radius alone")
	_check(not _status(shielded).is_frozen(), "a shield refuses the ice freeze")
	_check(_blasts.has(_radius("ice_bomb")), "ice blast radius is the configured %.2f" % _radius("ice_bomb"))
	var hp: float = (near.get_node("Health") as HealthComponent).current_health
	var ice_damage: float = (load("res://config/weapons/ice_bomb.tres") as WeaponResource).damage
	_check(hp > 100.0 - ice_damage and hp < 100.0, "ice blast deals half-strength damage (near hp %.1f)" % hp)
	# A frozen character hit hard shatters and its parts scatter.
	var rig: RagdollComponent = near.get_node("Ragdoll") as RagdollComponent
	var basic: BombBase = _bomb(BASIC, near.global_position + Vector3(-0.4, -0.3, 0.0))
	basic.collision_layer = 0
	basic.collision_mask = 0
	basic.request_explosion()
	# Pieces fly until they land; give them half a second.
	await _frames(30)
	var health: HealthComponent = near.get_node("Health") as HealthComponent
	var spread: float = 0.0
	for part: RigidBody3D in near.parts:
		spread = maxf(spread, part.global_position.distance_to(rig.get_physics_body().global_position))
	_check(health.is_dead and spread > 0.8, "frozen character shatters and the pieces scatter (spread %.2f m)" % spread)
	await _clear()


# ------------------------------------------------------------------- sticky
func _sticky() -> void:
	var bomb: BombSticky = _bomb(STICKY, Vector3(0.0, 2.0, 0.0)) as BombSticky
	bomb.linear_velocity = Vector3(1.0, 0.0, 0.0)
	await _frames(40)
	var rest: Vector3 = bomb.global_position
	await _frames(20)
	_check(bomb.is_stuck() and bomb.global_position.distance_to(rest) < 0.01, "sticky bomb sticks to the floor")
	var runner: SpazBody = _actor(Vector3(0.0, 0.0, 5.0))
	await _frames(2)
	var stuck: BombSticky = _bomb(STICKY, runner.global_position + Vector3(-1.2, 0.2, 0.0)) as BombSticky
	stuck.gravity_scale = 0.0
	stuck.linear_velocity = Vector3(8.0, 0.0, 0.0)
	await _frames(15)
	_check(SpazBody.of(stuck.stuck_target()) == runner, "sticky bomb sticks to a character")
	var part: Node3D = stuck.stuck_target()
	var gap: Vector3 = part.to_local(stuck.global_position) if part != null else Vector3.INF
	runner.global_position += Vector3(0.0, 0.0, 2.0)
	await _frames(2)
	_check(part != null and part.to_local(stuck.global_position).distance_to(gap) < 0.05 and stuck.global_position.z > 6.0, "sticky bomb rides along with the character")
	runner.queue_free()
	await _frames(3)
	_check(is_instance_valid(stuck) and not stuck.is_stuck() and not stuck.freeze, "target destroyed: the bomb drops off safely")
	# Thrower immunity for 0.25 s.
	var thrower: SpazBody = _actor(Vector3(6.0, 0.0, 0.0))
	await _frames(2)
	var carry: CarryComponent = thrower.get_node("Carry") as CarryComponent
	carry.bomb_scene = STICKY
	_tap(&"p1_bomb")
	await _frames(3)
	var own: BombSticky = carry.held_body() as BombSticky
	_tap(&"p1_bomb")
	await _frames(8)
	_check(own != null and own.stuck_target() != thrower, "a fresh throw does not stick to its own thrower")
	_check(bomb._can_explode() or not is_instance_valid(bomb), "sticking does not reset the fuse")
	await _seconds(3.2)
	_check(not is_instance_valid(bomb), "a stuck bomb still explodes on its fuse")
	await _clear()


# ------------------------------------------------------------------- impact
func _impact() -> void:
	var thrower: SpazBody = _actor(Vector3.ZERO)
	await _frames(2)
	var carry: CarryComponent = thrower.get_node("Carry") as CarryComponent
	carry.bomb_scene = IMPACT
	_tap(&"p1_bomb")
	await _frames(3)
	var bomb: BombImpact = carry.held_body() as BombImpact
	_check(bomb != null, "carrier spawns an impact bomb")
	await _seconds(0.5)
	_blasts.clear()
	_press(&"p1_move_right", true)
	_tap(&"p1_bomb")
	_press(&"p1_move_right", false)
	await _seconds(1.5)
	_check(not is_instance_valid(bomb) and _blasts.has(_radius("impact_bomb")), "thrown impact bomb explodes when it lands (configured radius)")
	_check(not (thrower.get_node("Health") as HealthComponent).is_dead, "the thrower survives its own throw")
	var young: BombImpact = _bomb(IMPACT, Vector3(4.0, 0.31, 0.0)) as BombImpact
	await _frames(6)
	_check(is_instance_valid(young), "contacts in the first 0.2 s do not trigger")
	var resting: BombImpact = _bomb(IMPACT, Vector3(8.0, 1.0, 0.0)) as BombImpact
	await _frames(40)
	_check(not is_instance_valid(resting), "an old impact bomb hitting the floor explodes")
	var puncher: SpazBody = _actor(Vector3(10.0, 0.0, 0.0), 2)
	puncher.rotation.y = -PI * 0.5
	var target: BombImpact = _bomb(IMPACT, Vector3(10.55, 0.75, 0.0)) as BombImpact
	target.freeze = true
	await _seconds(0.4)
	_tap(&"p2_punch")
	await _frames(12)
	_check(not is_instance_valid(target), "a punch sets off an impact bomb")
	var backup: BombImpact = _bomb(IMPACT, Vector3(14.0, 0.31, 0.0)) as BombImpact
	backup.freeze = true
	await _seconds(18.4)
	_check(is_instance_valid(backup) and backup.is_warning(), "the 20 s backup fuse warns in its last 1.7 s")
	await _seconds(1.8)
	_check(not is_instance_valid(backup), "the backup fuse explodes at 20 s")
	await _clear()


# --------------------------------------------------------------------- mine
func _mine() -> void:
	var mine: BombMine = _bomb(MINE, Vector3(0.0, 0.1, 0.0)) as BombMine
	await _seconds(1.2)
	_check(not mine.is_arming() and not mine.is_armed(), "a mine is not arming before 1.25 s")
	await _seconds(0.15)
	_check(mine.is_arming(), "a mine shows its arming hint after 1.25 s")
	await _seconds(0.2)
	_check(mine.is_armed(), "a mine is live 0.25 s later")
	var other: BombMine = _bomb(MINE, Vector3(0.0, 0.5, 0.0)) as BombMine
	await _frames(20)
	_check(is_instance_valid(mine), "another mine landing on it does not trigger it")
	other.queue_free()
	var walker: SpazBody = _actor(Vector3(-1.5, 0.0, 0.0))
	await _frames(2)
	_press(&"p1_move_right", true)
	_blasts.clear()
	await _seconds(1.5)
	_press(&"p1_move_right", false)
	_check(not is_instance_valid(mine) and _blasts.has(_radius("land_mine")), "a player walking onto a live mine sets it off")
	var health: HealthComponent = walker.get_node("Health") as HealthComponent
	var mine_damage: float = (load("res://config/weapons/land_mine.tres") as WeaponResource).damage
	_check(health.is_dead or health.current_health < 100.0 - 0.25 * mine_damage, "the mine blast is 2.5 times a standard bomb")
	# Chain: a blast sets off an unarmed mine after 0.1–0.2 s.
	var chained: BombMine = _bomb(MINE, Vector3(5.0, 0.1, 0.0)) as BombMine
	await _frames(2)
	var trigger: BombBase = _bomb(BASIC, Vector3(5.0, 0.3, 1.0))
	trigger.collision_layer = 0
	trigger.collision_mask = 0
	trigger.request_explosion()
	await _frames(3)
	_check(is_instance_valid(chained), "chained mine waits for the chain delay")
	await _frames(12)
	_check(not is_instance_valid(chained), "chained mine explodes within 0.2 s")
	await _clear()


# ------------------------------------------------------------------- stress
## One blast pushes every part on its own but costs health once.
func _one_hit_per_body() -> void:
	var actor: SpazBody = _actor(Vector3(-20.0, 0.0, 0.0))
	await _frames(30)
	var bomb: BombBase = _bomb(BASIC, actor.global_position + Vector3(0.6, -0.2, 0.0))
	bomb.collision_layer = 0
	bomb.collision_mask = 0
	var hits: Array[float] = []
	var count := func(entity: Node3D, damage: float, _stun: float) -> void:
		if entity == actor:
			hits.append(damage)
	EventBus.entity_hit.connect(count)
	bomb.request_explosion()
	await _frames(1)
	EventBus.entity_hit.disconnect(count)
	var pushed: int = 0
	for part: RigidBody3D in actor.parts:
		pushed += int(part.linear_velocity.length() > 2.0)
	_check(hits.size() == 1 and pushed == actor.parts.size(), "one blast: every part pushed, one hit (%d parts, %d hits)" % [pushed, hits.size()])
	await _clear()


func _stress() -> void:
	await _one_hit_per_body()
	var scenes: Array[PackedScene] = [ICE, STICKY, IMPACT, MINE, BASIC]
	var victims: Array[SpazBody] = []
	for i: int in range(6):
		victims.append(_actor(Vector3(float(i) * 0.4 - 1.0, 0.0, 0.5), 2))
	await _frames(2)
	var bombs: Array[BombBase] = []
	for i: int in range(100):
		var b: BombBase = _bomb(scenes[i % scenes.size()], Vector3(randf_range(-1.0, 1.0), 0.3, randf_range(-1.0, 1.0)))
		b.collision_layer = 0
		b.collision_mask = 0
		bombs.append(b)
	for b: BombBase in bombs:
		b.request_explosion()
	await _frames(30)
	var finite: bool = true
	for v: SpazBody in victims:
		if is_instance_valid(v):
			finite = finite and v.global_position.is_finite() and v.velocity.is_finite()
	_check(finite, "100 mixed bombs exploding in one frame stay finite")
	var zero: BombBase = _bomb(ICE, Vector3(20.0, 0.61, 0.0))
	var on_top: SpazBody = _actor(Vector3(20.0, 0.0, 0.0))
	await _frames(1)
	zero.request_explosion()
	await _frames(5)
	_check(on_top.global_position.is_finite(), "zero-distance ice blast stays finite")
	await _clear()
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in range(50):
		var b: BombBase = _bomb(scenes[i % scenes.size()], Vector3(0.0, 1.0, 0.0))
		await _frames(1)
		b.queue_free()
		await _frames(1)
	await _frames(3)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == before, "50 bomb lifecycles leave no orphans")


# ------------------------------------------------------------------ helpers
func _actor(at: Vector3, slot: int = 1) -> SpazBody:
	var actor: SpazBody = PLAYER.instantiate() as SpazBody
	(actor.get_node("Movement") as MovementComponent).player_slot = slot
	actor.position = at + Vector3(0.0, 0.61, 0.0)
	actor.rotation.y = -PI * 0.5
	_fixtures.add_child(actor)
	return actor


func _bomb(scene: PackedScene, at: Vector3) -> BombBase:
	var bomb: BombBase = scene.instantiate() as BombBase
	bomb.position = at
	_fixtures.add_child(bomb)
	return bomb


func _status(actor: SpazBody) -> StatusComponent:
	return actor.get_node("Status") as StatusComponent


func _clear() -> void:
	for child: Node in _fixtures.get_children():
		child.queue_free()
	await _frames(3)


func _press(action: StringName, pressed: bool) -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap(action: StringName) -> void:
	_press(action, true)
	_press(action, false)


## Counts are in 60ths of a second.
func _frames(count: int) -> void:
	for i: int in roundi(count * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame


func _seconds(seconds: float) -> void:
	await _frames(maxi(1, int(round(seconds * 60.0))))


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("T-202..204 FAIL: ", label)


## Blast radius from the weapon resource (PO tunes it in config/, po_feel.json).
func _radius(weapon: String) -> float:
	return (load("res://config/weapons/%s.tres" % weapon) as WeaponResource).explosion_radius
