extends Node3D
## T-205 powerup spawner and box checks (R2).
## Run: GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m2_powerups.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const BASIC: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")

var _checks: int = 0
var _failures: int = 0
var _spawner: PowerupSpawner
var _fixtures: Node3D


func _ready() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(60.0, 1.0, 60.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position.y = -0.5
	add_child(floor_body)
	_fixtures = Node3D.new()
	add_child(_fixtures)
	_spawner = PowerupSpawner.new()
	_spawner.active = false
	_spawner.random_seed = 20261216
	add_child(_spawner)
	await _frames(1)
	await _weights()
	await _drop_and_expire()
	await _pickup()
	await _timer()
	await _boundaries()
	print("T-205 POWERUPS %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)


func _weights() -> void:
	var expected: Dictionary = {&"triple_bombs": 3.0, &"ice_bombs": 3.0, &"gloves": 3.0, &"impact_bombs": 3.0,
		&"sticky_bombs": 3.0, &"land_mines": 2.0, &"shield": 2.0, &"health": 1.0, &"curse": 1.0}
	var counts: Dictionary = {}
	var after_curse_ok: bool = true
	var draws: int = 10000
	var previous: StringName = &""
	for i: int in range(draws):
		var picked: PowerupResource = _spawner.pick_powerup()
		if previous == &"curse" and picked.powerup_id != &"health":
			after_curse_ok = false
		previous = picked.powerup_id
		counts[picked.powerup_id] = int(counts.get(picked.powerup_id, 0)) + 1
	_check(after_curse_ok, "every curse is followed by a health pack")
	_check(not counts.has(&"speed"), "speed boots (weight 0) never drop")
	# Weights sum to 21. Each curse adds one forced health pack, so every share is weight / 22
	# and health gets one extra slot: 2 / 22.
	var worst: float = 0.0
	for id: StringName in expected:
		var share: float = (expected[id] + (1.0 if id == &"health" else 0.0)) / 22.0
		worst = maxf(worst, absf(float(counts.get(id, 0)) / float(draws) - share))
	_check(worst <= 0.01, "10,000 draws match the weights within 1 point (worst %.4f)" % worst)


func _drop_and_expire() -> void:
	var box: PowerupBox = _spawner.spawn_box(Vector3(0.0, 0.0, 0.0))
	_check(box != null and box.global_position.y > 2.5, "box drops in from above")
	var bounced: bool = false
	var landed: bool = false
	for i: int in range(120):
		await _frames(1)
		if not is_instance_valid(box):
			break
		if box.linear_velocity.y < -2.0:
			landed = true
		elif landed and box.linear_velocity.y > 0.3:
			bounced = true
	_check(bounced, "box bounces when it lands")
	_check(is_instance_valid(box) and box.global_position.y < 0.5, "box comes to rest on the floor")
	await _seconds(5.5 - box.age() + 0.05)
	_check(box.is_flashing(), "box flashes from 5.5 s")
	await _seconds(1.4)
	_check(is_instance_valid(box) and box.age() < 7.0, "box is still there before 7 s")
	await _seconds(0.3)
	_check(not is_instance_valid(box), "box vanishes at 7 s")


func _pickup() -> void:
	var actor: SpazBody = _actor(Vector3(4.0, 0.0, 0.0))
	await _frames(2)
	var box: PowerupBox = _spawner.spawn_box(Vector3(4.0, -2.4, 0.0), load("res://config/powerups/triple_bombs.tres") as PowerupResource)
	await _frames(20)
	var status: StatusComponent = actor.get_node("Status") as StatusComponent
	_check(not is_instance_valid(box) and status.bomb_capacity() == 3, "touching a box applies its powerup")
	var dead: SpazBody = _actor(Vector3(8.0, 0.0, 0.0), 2)
	await _frames(2)
	(dead.get_node("Health") as HealthComponent).kill()
	var kept: PowerupBox = _spawner.spawn_box(Vector3(8.0, -2.4, 0.0), load("res://config/powerups/shield.tres") as PowerupResource)
	await _frames(20)
	_check(is_instance_valid(kept), "dead characters do not pick boxes up")
	var blast: BombBase = BASIC.instantiate() as BombBase
	blast.position = kept.global_position + Vector3(0.5, 0.0, 0.0)
	_fixtures.add_child(blast)
	blast.collision_layer = 0
	blast.collision_mask = 0
	blast.request_explosion()
	await _frames(4)
	_check(not is_instance_valid(kept), "a blast destroys a box")
	for child: Node in _fixtures.get_children():
		child.queue_free()
	await _frames(3)


func _timer() -> void:
	var timed: PowerupSpawner = PowerupSpawner.new()
	timed.random_seed = 7
	add_child(timed)
	var marker: Marker3D = Marker3D.new()
	marker.position = Vector3(-6.0, 0.5, 0.0)
	timed.add_child(marker)
	var spawned: Array[float] = []
	var start: int = Engine.get_physics_frames()
	timed.box_spawned.connect(func(_box: PowerupBox) -> void: spawned.append(float(Engine.get_physics_frames() - start) / Engine.physics_ticks_per_second))
	await _seconds(16.5)
	_check(spawned.size() == 3 and absf(spawned[1] - spawned[0] - 8.0) < 0.05, "a box drops at start and then every 8 s (%s)" % str(spawned))
	timed.queue_free()
	await _frames(3)


func _boundaries() -> void:
	var empty: PowerupSpawner = PowerupSpawner.new()
	empty.catalog = []
	empty.active = false
	empty.interval_seconds = NAN
	empty.drop_height = INF
	add_child(empty)
	_check(empty.pick_powerup() == null and empty.spawn_box(Vector3.ZERO) == null, "empty catalog spawns nothing")
	_check(_spawner.spawn_box(Vector3(NAN, 0.0, 0.0)) == null, "NaN position is refused")
	var nulls: PowerupSpawner = PowerupSpawner.new()
	nulls.catalog = [null, null]
	nulls.active = false
	add_child(nulls)
	_check(nulls.pick_powerup() == null, "null catalog entries are skipped")
	for i: int in range(100):
		_spawner.spawn_box(Vector3(float(i % 10) - 5.0, 0.0, 12.0))
	_check(_spawner.live_box_count() <= PowerupSpawner.MAX_BOXES, "rapid spawning is capped at %d boxes" % PowerupSpawner.MAX_BOXES)
	empty.queue_free()
	nulls.queue_free()
	var spawned: Array[int] = [0]
	_spawner.box_spawned.connect(func(_box: PowerupBox) -> void: spawned[0] += 1)
	var stale: PowerupBox = _spawner.spawn_box(Vector3(0.0, 0.0, -14.0))
	var marker: Marker3D = Marker3D.new()
	marker.position = Vector3(0.0, 0.5, 14.0)
	_spawner.add_child(marker)
	spawned[0] = 0
	_spawner.active = true
	get_tree().call_group(&"round_reset", &"reset_round")
	await _frames(3)
	_check(not is_instance_valid(stale) and _spawner.live_box_count() == 1 and spawned[0] == 1,
		"a round reset clears old boxes and drops one fresh box")
	_spawner.active = false
	marker.queue_free()
	await _seconds(7.3)
	_check(_spawner.live_box_count() == 0, "every box expires")
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in range(50):
		var box: PowerupBox = _spawner.spawn_box(Vector3(0.0, 0.0, -10.0))
		await _frames(1)
		box.queue_free()
		await _frames(1)
	await _frames(3)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == before, "50 box lifecycles leave no orphans")


func _actor(at: Vector3, slot: int = 1) -> SpazBody:
	var actor: SpazBody = PLAYER.instantiate() as SpazBody
	(actor.get_node("Movement") as MovementComponent).player_slot = slot
	actor.position = at + Vector3(0.0, 0.61, 0.0)
	_fixtures.add_child(actor)
	return actor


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
		printerr("T-205 FAIL: ", label)
