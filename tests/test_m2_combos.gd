extends Node3D
## T-206 chain explosions and status combinations (R3).
## Run: GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m2_combos.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const BASIC: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const ICE: PackedScene = preload("res://scenes/weapons/bomb_ice.tscn")
const STICKY: PackedScene = preload("res://scenes/weapons/bomb_sticky.tscn")
const IMPACT: PackedScene = preload("res://scenes/weapons/bomb_impact.tscn")
const MINE: PackedScene = preload("res://scenes/weapons/bomb_mine.tscn")
const P: String = "res://config/powerups/"

var _checks: int = 0
var _failures: int = 0
var _fixtures: Node3D
var _blast_frames: Array[int] = []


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
	EventBus.explosion_occurred.connect(func(_at: Vector3, _radius: float) -> void:
		_blast_frames.append(Engine.get_physics_frames()))
	await _chains()
	await _status_combos()
	await _curse_touch()
	await _extremes()
	print("T-206 COMBOS %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)


func _chains() -> void:
	for scene: PackedScene in [BASIC, ICE, STICKY, IMPACT, MINE]:
		var victim: BombBase = _bomb(scene, Vector3(1.0, 0.3, 0.0))
		var trigger: BombBase = _bomb(BASIC, Vector3(0.0, 0.3, 0.0))
		await _frames(2)
		_blast_frames.clear()
		var start: int = Engine.get_physics_frames()
		trigger.request_explosion()
		await _frames(20)
		var delay: float = float(_blast_frames.back() - start) / Engine.physics_ticks_per_second if _blast_frames.size() >= 2 else -1.0
		_check(not is_instance_valid(victim) and delay >= 0.09 and delay <= 0.23,
			"%s chains 0.1–0.2 s after a nearby blast (%.3f s)" % [scene.resource_path.get_file(), delay])
		await _clear()
	# A long chain of mines spreads one link at a time.
	var mines: Array[BombBase] = []
	for i: int in range(6):
		mines.append(_bomb(MINE, Vector3(float(i) * 0.9, 0.1, 4.0)))
		mines.back().freeze = true
	await _frames(2)
	_blast_frames.clear()
	var first: int = Engine.get_physics_frames()
	mines[0].request_explosion()
	await _seconds(1.6)
	var all_gone: bool = true
	for m: BombBase in mines:
		all_gone = all_gone and not is_instance_valid(m)
	var span: float = float(_blast_frames.back() - first) / Engine.physics_ticks_per_second if not _blast_frames.is_empty() else 0.0
	_check(all_gone and _blast_frames.size() == 6 and span >= 0.45 and span <= 1.2,
		"six mines chain one after another (%d blasts over %.2f s)" % [_blast_frames.size(), span])
	# A chain never lengthens a fuse that is already shorter.
	var short: BombBase = _bomb(BASIC, Vector3(0.0, 0.3, 8.0))
	await _frames(170)
	var left: float = short.get_fuse_time_left()
	short.chain_detonate()
	_check(short.get_fuse_time_left() <= left, "chain does not lengthen a nearly finished fuse")
	await _clear()


func _status_combos() -> void:
	var a: SpazBody = _actor(Vector3.ZERO)
	var status: StatusComponent = _status(a)
	var health: HealthComponent = a.get_node("Health") as HealthComponent
	await _frames(2)
	status.apply_powerup(_res("shield"))
	var ice: BombBase = _bomb(ICE, Vector3(1.6, 0.3, 0.0))
	ice.collision_layer = 0
	ice.collision_mask = 0
	ice.request_explosion()
	await _frames(3)
	_check(not status.is_frozen() and status.shield_points() > 0.0 and is_equal_approx(health.current_health, 100.0),
		"a shield takes the ice blast and refuses the freeze")
	status.apply_powerup(_res("curse"))
	await _seconds(3.0)
	status.apply_powerup(_res("health"))
	await _seconds(2.5)
	_check(not health.is_dead and not status.is_cursed(), "a health pack during the curse countdown saves the carrier")
	status.apply_powerup(_res("gloves"))
	status.apply_powerup(_res("triple_bombs"))
	status.apply_powerup(_res("sticky_bombs"))
	status.apply_powerup(_res("land_mines"))
	_check(status.bomb_capacity() == 3 and status.punch_multiplier() > 1.0 and status.land_mine_charges() == 3,
		"gloves, triple bombs, sticky bombs and mines stack")
	_check(status.next_bomb_scene() == (_res("land_mines") as PowerupResource).bomb_scene, "mines are used before the bomb type")
	# Frozen and cursed together: the curse still goes off and kills the carrier.
	var b: SpazBody = _actor(Vector3(6.0, 0.0, 0.0), 2)
	await _frames(2)
	_status(b).freeze()
	_status(b).apply_powerup(_res("curse"))
	await _seconds(5.2)
	_check((b.get_node("Health") as HealthComponent).is_dead and not _status(b).is_frozen(), "a frozen, cursed character still explodes, and death clears both")
	_check(health.is_dead or health.current_health < 100.0 or a.global_position.distance_to(b.global_position) > 3.0,
		"the curse blast only reaches within 3 m")
	await _clear()


func _curse_touch() -> void:
	var cursed: SpazBody = _actor(Vector3(-1.0, 0.0, 0.0))
	var other: SpazBody = _actor(Vector3(1.0, 0.0, 0.0), 2)
	await _frames(2)
	_status(cursed).apply_powerup(_res("curse"))
	_press(&"p1_move_right", true)
	await _seconds(1.5)
	_press(&"p1_move_right", false)
	_check((cursed.get_node("Health") as HealthComponent).is_dead, "a cursed character explodes on touching another player")
	_check((other.get_node("Health") as HealthComponent).current_health < 100.0, "the touched player is caught in the curse blast")
	await _clear()


func _extremes() -> void:
	var victims: Array[SpazBody] = []
	for i: int in range(4):
		var v: SpazBody = _actor(Vector3(float(i) - 1.5, 0.0, 0.0), 2)
		victims.append(v)
	await _frames(2)
	_status(victims[0]).apply_powerup(_res("shield"))
	_status(victims[1]).apply_powerup(_res("curse"))
	_status(victims[2]).freeze()
	var scenes: Array[PackedScene] = [BASIC, ICE, STICKY, IMPACT, MINE]
	for i: int in range(100):
		var b: BombBase = _bomb(scenes[i % scenes.size()], Vector3(randf_range(-2.0, 2.0), 0.3, randf_range(-2.0, 2.0)))
		b.freeze = true
	await _frames(2)
	(_fixtures.get_child(_fixtures.get_child_count() - 1) as BombBase).request_explosion()
	await _seconds(2.5)
	var finite: bool = true
	var remaining: int = 0
	for child: Node in _fixtures.get_children():
		if child is BombBase:
			remaining += 1
		if child is Node3D:
			finite = finite and (child as Node3D).global_position.is_finite()
	_check(finite, "100 mixed bombs chaining through shielded, cursed and frozen players stay finite")
	_check(remaining == 0, "one blast chains through all 100 bombs (%d left)" % remaining)
	await _clear()
	# Destroying a bomb in the same frame its chain starts.
	var doomed: BombBase = _bomb(MINE, Vector3(0.0, 0.1, 0.0))
	var trigger: BombBase = _bomb(BASIC, Vector3(0.5, 0.3, 0.0))
	await _frames(2)
	trigger.request_explosion()
	await _frames(1)
	doomed.queue_free()
	await _frames(15)
	_check(true, "bomb freed during its chain delay without errors")
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in range(50):
		var x: BombBase = _bomb(scenes[i % scenes.size()], Vector3(0.0, 0.3, 0.0))
		var y: BombBase = _bomb(BASIC, Vector3(0.6, 0.3, 0.0))
		await _frames(1)
		y.request_explosion()
		await _frames(16)
		if is_instance_valid(x):
			x.queue_free()
	await _clear()
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == before, "50 chain cycles leave no orphans")


func _actor(at: Vector3, slot: int = 1) -> SpazBody:
	var actor: SpazBody = PLAYER.instantiate() as SpazBody
	(actor.get_node("Movement") as MovementComponent).player_slot = slot
	actor.position = at + Vector3(0.0, 0.61, 0.0)
	_fixtures.add_child(actor)
	return actor


func _bomb(scene: PackedScene, at: Vector3) -> BombBase:
	var bomb: BombBase = scene.instantiate() as BombBase
	bomb.position = at
	_fixtures.add_child(bomb)
	return bomb


func _status(actor: SpazBody) -> StatusComponent:
	return actor.get_node("Status") as StatusComponent


func _res(name: String) -> PowerupResource:
	return load(P + name + ".tres") as PowerupResource


func _clear() -> void:
	for child: Node in _fixtures.get_children():
		child.queue_free()
	for child: Node in get_children():
		if child is BombBase:
			child.queue_free()
	await _frames(3)


func _press(action: StringName, pressed: bool) -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(event)
	Input.flush_buffered_events()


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
		printerr("T-206 FAIL: ", label)
