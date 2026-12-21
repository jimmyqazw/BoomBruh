extends Node3D
## T-510 performance prototype: eight active ragdolls brawl while bombs keep going off.
## SPAZ_COUNT=<n> characters, SPAZ_BOMBS=<n> blasts per second (default 4).
## GODOT_MCP_RUNTIME=0 godot --headless --path . --max-fps 0 --script res://tests/perf_audit.gd
##   -- --profile m1 --scene res://tests/perf_spaz_body.tscn --seconds 20

const BODY: PackedScene = preload("res://scenes/characters/spaz_body.tscn")
const ARENA: float = 7.0
const FUSE: float = 1.2
const BLAST_RADIUS: float = 2.5
const BLAST_SPEED: float = 16.0  ## 2000 (bomb.py) x 8 ms, rigid_body.cc:889
const MEMORY_MONITOR: StringName = &"perf_audit/peak_memory_bytes"
const COLORS: Array[Color] = [Color.CORAL, Color.CORNFLOWER_BLUE, Color.GOLD, Color.MEDIUM_SEA_GREEN,
	Color.ORCHID, Color.SANDY_BROWN, Color.TURQUOISE, Color.LIGHT_PINK]

var fighters: Array[SpazBody] = []
var _bombs: Array[RigidBody3D] = []
var _fuses: PackedFloat32Array = []
var _hit_ids: Array[Dictionary] = []
var _cooldowns: PackedFloat32Array = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _interval: float = 0.25
var _next_bomb: float = 1.0
var _peak_memory: int = 0
var _punches: int = 0
var _hits: int = 0
var _blasts: int = 0
var _bad: int = 0
var _steps: int = 0
var _brain_usec: int = 0


func _ready() -> void:
	_rng.seed = 510
	if DisplayServer.get_name() == "headless":
		# With nothing to draw the engine sleeps 6.9 ms per frame, which would read as frame time.
		OS.low_processor_usage_mode_sleep_usec = 1
	var count: int = clampi(_env("SPAZ_COUNT", 8), 1, 16)
	var rate: int = _env("SPAZ_BOMBS", 4)
	_interval = 1.0 / float(rate) if rate > 0 else INF
	_next_bomb = 1.0 if rate > 0 else INF
	_add_box(Vector3(ARENA * 2.0, 1.0, ARENA * 2.0), Vector3(0.0, -0.5, 0.0), true)
	for side: float in [-1.0, 1.0]:
		_add_box(Vector3(ARENA * 2.0, 12.0, 0.5), Vector3(0.0, 6.0, side * ARENA), false)
		_add_box(Vector3(0.5, 12.0, ARENA * 2.0), Vector3(side * ARENA, 6.0, 0.0), false)
	_add_box(Vector3(ARENA * 2.0, 0.5, ARENA * 2.0), Vector3(0.0, 12.0, 0.0), false)
	for index: int in count:
		var fighter: SpazBody = BODY.instantiate()
		fighter.body_color = COLORS[index % COLORS.size()]
		var angle: float = TAU * float(index) / float(count)
		fighter.position = Vector3(cos(angle), 0.0, sin(angle)) * 3.0 + Vector3.UP * SpazBody.STAND_HEIGHT
		add_child(fighter)
		fighters.append(fighter)
		_hit_ids.append({})
		_cooldowns.append(0.0)
	var camera: Camera3D = Camera3D.new()
	camera.position = Vector3(0.0, 8.0, 9.0)
	add_child(camera)
	camera.look_at(Vector3.ZERO)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-60.0, 30.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	if not Performance.has_custom_monitor(MEMORY_MONITOR):
		Performance.add_custom_monitor(MEMORY_MONITOR, func() -> int: return _peak_memory)


func _exit_tree() -> void:
	if Performance.has_custom_monitor(MEMORY_MONITOR):
		Performance.remove_custom_monitor(MEMORY_MONITOR)
	print("T-510 PERF steps=%d punches=%d hits=%d blasts=%d bad=%d brain_us=%.1f" % [
		_steps, _punches, _hits, _blasts, _bad, float(_brain_usec) / float(maxi(1, _steps))])


func _process(_delta: float) -> void:
	_peak_memory = maxi(_peak_memory, int(OS.get_static_memory_peak_usage()))


func _physics_process(delta: float) -> void:
	var begin: int = Time.get_ticks_usec()
	_steps += 1
	for index: int in fighters.size():
		_fight(index, delta)
	_next_bomb -= delta
	if _next_bomb <= 0.0:
		_next_bomb += _interval
		_drop_bomb()
	for index: int in range(_bombs.size() - 1, -1, -1):
		_fuses[index] -= delta
		if _fuses[index] <= 0.0:
			_explode(_bombs[index].global_position)
			_bombs[index].queue_free()
			_bombs.remove_at(index)
			_fuses.remove_at(index)
	_brain_usec += Time.get_ticks_usec() - begin


func _fight(index: int, delta: float) -> void:
	var fighter: SpazBody = fighters[index]
	var at: Vector3 = fighter.torso().global_position
	if not at.is_finite():
		_bad += 1
		return
	var best: Vector3 = Vector3(INF, 0.0, 0.0)
	for other: SpazBody in fighters:
		if other != fighter:
			var offset: Vector3 = other.torso().global_position - at
			if offset.length_squared() < best.length_squared():
				best = offset
	var flat: Vector2 = Vector2(best.x, best.z) if best.is_finite() else Vector2.ZERO
	fighter.move_input = flat.normalized() if flat.length_squared() > 0.16 else Vector2.ZERO
	fighter.run_input = 1.0 if flat.length_squared() > 2.0 else 0.0
	_cooldowns[index] -= delta
	if _cooldowns[index] <= 0.0 and flat.length_squared() < 1.2:
		_cooldowns[index] = _rng.randf_range(0.4, 0.9)
		if fighter.punch():
			_punches += 1
			_hit_ids[index].clear()
	elif _cooldowns[index] <= 0.0 and _rng.randf() < 0.004:
		fighter.jump()
	if not fighter.is_punch_live():
		return
	var fist: Vector3 = fighter.fist_position() - Vector3(0.0, 0.1, 0.0)
	for other: SpazBody in fighters:
		if other == fighter or _hit_ids[index].has(other.get_instance_id()):
			continue
		var head_gap: float = other.parts[SpazBody.Part.HEAD].global_position.distance_squared_to(fist)
		var torso_gap: float = other.parts[SpazBody.Part.TORSO].global_position.distance_squared_to(fist)
		if minf(head_gap - 0.23, torso_gap - 0.16) > 0.0:
			continue
		_hit_ids[index][other.get_instance_id()] = true
		_hits += 1
		var push: Vector3 = (other.torso().global_position - at).normalized() * 5.0 + Vector3.UP * 1.5
		other.apply_part_velocity(SpazBody.Part.HEAD if head_gap < torso_gap else SpazBody.Part.TORSO, push)
		if _rng.randf() < 0.3:
			other.knock_out(0.7)


func _drop_bomb() -> void:
	var bomb: RigidBody3D = RigidBody3D.new()
	bomb.collision_layer = 1 << 4
	bomb.collision_mask = 1 | 1 << 2 | 1 << 3 | 1 << 4
	bomb.mass = 1.0
	var collision: CollisionShape3D = CollisionShape3D.new()
	var ball: SphereShape3D = SphereShape3D.new()
	ball.radius = 0.3
	collision.shape = ball
	bomb.add_child(collision)
	var visual: MeshInstance3D = MeshInstance3D.new()
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = 0.3
	mesh.height = 0.6
	mesh.radial_segments = 12
	mesh.rings = 6
	visual.mesh = mesh
	bomb.add_child(visual)
	var near: Vector3 = fighters[_rng.randi_range(0, fighters.size() - 1)].torso().global_position
	bomb.position = Vector3(clampf(near.x + _rng.randf_range(-1.5, 1.5), -6.0, 6.0), 2.5, clampf(near.z + _rng.randf_range(-1.5, 1.5), -6.0, 6.0))
	add_child(bomb)
	_bombs.append(bomb)
	_fuses.append(FUSE)


func _explode(origin: Vector3) -> void:
	_blasts += 1
	for fighter: SpazBody in fighters:
		if fighter.apply_blast(origin, BLAST_RADIUS, BLAST_SPEED):
			fighter.knock_out(1.0)


func _add_box(size: Vector3, at: Vector3, shown: bool) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = size
	collision.shape = box
	body.add_child(collision)
	if shown:
		var visual: MeshInstance3D = MeshInstance3D.new()
		var mesh: BoxMesh = BoxMesh.new()
		mesh.size = size
		visual.mesh = mesh
		body.add_child(visual)
	body.position = at
	add_child(body)


func _env(key: String, fallback: int) -> int:
	var text: String = OS.get_environment(key)
	return text.to_int() if text.is_valid_int() else fallback
