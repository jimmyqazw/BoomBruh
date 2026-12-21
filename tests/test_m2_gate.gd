extends Node3D
## T-299 M2 M-GATE chaos: 100 mixed bombs + 30 powerup boxes + players carrying every status,
## all set off in one frame, five times over; plus the extension decoupling check.
## Run: GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m2_gate.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const SCENES: Array[String] = ["res://scenes/weapons/bomb_basic.tscn", "res://scenes/weapons/bomb_ice.tscn",
	"res://scenes/weapons/bomb_sticky.tscn", "res://scenes/weapons/bomb_impact.tscn", "res://scenes/weapons/bomb_mine.tscn"]
const EFFECTS: Array[String] = ["shield", "curse", "gloves", "triple_bombs", "ice_bombs", "land_mines", "speed", "health"]

var _checks: int = 0
var _failures: int = 0
var _fixtures: Node3D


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
	var spawner: PowerupSpawner = PowerupSpawner.new()
	spawner.active = false
	spawner.random_seed = 99
	_fixtures.add_child(spawner)
	await _frames(2)
	var nodes_before: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var memory_before: float = Performance.get_monitor(Performance.MEMORY_STATIC)
	var all_finite: bool = true
	for round_index: int in range(5):
		var actors: Array[SpazBody] = []
		for i: int in range(8):
			var actor: SpazBody = PLAYER.instantiate() as SpazBody
			(actor.get_node("Movement") as MovementComponent).player_slot = 1 + i % 2
			actor.position = Vector3(float(i % 4) * 1.2 - 1.8, 0.61, float(i / 4) * 1.2 - 0.6)
			_fixtures.add_child(actor)
			actors.append(actor)
		await _frames(2)
		for i: int in range(actors.size()):
			var status: StatusComponent = actors[i].get_node("Status") as StatusComponent
			status.apply_powerup(load("res://config/powerups/%s.tres" % EFFECTS[i]) as PowerupResource)
			if i % 3 == 0:
				status.freeze()
		for i: int in range(30):
			spawner.spawn_box(Vector3(randf_range(-3.0, 3.0), -2.0, randf_range(-3.0, 3.0)))
		var bombs: Array[BombBase] = []
		for i: int in range(100):
			var bomb: BombBase = (load(SCENES[i % SCENES.size()]) as PackedScene).instantiate() as BombBase
			bomb.position = Vector3(randf_range(-3.0, 3.0), 0.3, randf_range(-3.0, 3.0))
			_fixtures.add_child(bomb)
			bombs.append(bomb)
		await _frames(1)
		for bomb: BombBase in bombs:
			if is_instance_valid(bomb):
				bomb.request_explosion()
		for f: int in range(60):
			await _frames(1)
			for child: Node in _fixtures.get_children():
				if child is Node3D and not (child as Node3D).global_position.is_finite():
					all_finite = false
		for child: Node in _fixtures.get_children():
			if child != spawner:
				child.queue_free()
		await _frames(3)
	_check(all_finite, "five rounds of 100 mixed bombs + 30 boxes + every status stay finite")
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans_before, "no orphan nodes after five rounds")
	_check(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) <= nodes_before, "node count back to its starting level")
	var growth: float = (Performance.get_monitor(Performance.MEMORY_STATIC) - memory_before) / 1048576.0
	_check(growth < 16.0, "static memory growth under 16 MB (%.2f MB)" % growth)
	# Extension decoupling: a brand-new WeaponResource and PowerupResource work without core edits.
	var custom: WeaponResource = WeaponResource.new()
	custom.weapon_id = &"test_custom"
	custom.explosion_radius = 1.0
	custom.damage = 10.0
	var bomb: BombBase = (load(SCENES[0]) as PackedScene).instantiate() as BombBase
	bomb.weapon = custom
	bomb.position = Vector3(0.0, 0.3, 0.0)
	_fixtures.add_child(bomb)
	var target: SpazBody = PLAYER.instantiate() as SpazBody
	target.position = Vector3(0.5, 0.61, 0.0)
	_fixtures.add_child(target)
	await _frames(2)
	bomb.request_explosion()
	await _frames(3)
	var hp: float = (target.get_node("Health") as HealthComponent).current_health
	_check(hp < 100.0 and hp > 85.0, "a new WeaponResource drives damage without code changes (hp %.1f)" % hp)
	var boots: PowerupResource = PowerupResource.new()
	boots.powerup_id = &"test_boots"
	boots.status_effect = &"speed"
	boots.duration_seconds = 2.0
	boots.magnitude = 2.0
	var status: StatusComponent = target.get_node("Status") as StatusComponent
	_check(status.apply_powerup(boots) and is_equal_approx(status.speed_multiplier(), 2.0), "a new PowerupResource applies without code changes")
	print("T-299 M2_GATE %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)


## Counts are in 60ths of a second.
func _frames(count: int) -> void:
	for i: int in roundi(count * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("T-299 FAIL: ", label)
