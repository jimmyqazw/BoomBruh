extends Node3D
## T-522: the cloth of the flags moves by wind, carrying, touch and blasts, and never touches the game's own physics.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_flag_cloth.tscn

const FLAG: PackedScene = preload("res://scenes/items/game_flag.tscn")

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	await _wind_and_carry()
	await _touch()
	await _blasts()
	await _extremes()
	await _same_physics()
	await _qualities()
	await _glow()
	await _orphans()
	print("T-522 FLAG_CLOTH %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _wind_and_carry() -> void:
	var flag: GameFlag = _flag()
	var cloth: FlagCloth = _cloth(flag)
	_check(cloth.points().size() == FlagCloth.COUNT and _find_material(flag) != null, "the cloth is dressed with its shader")
	var least: float = INF
	var moved: float = 0.0
	var last: Vector3 = _tip(cloth)
	await _steps(120)
	for i: int in 300:
		await get_tree().physics_frame
		least = minf(least, _tip(cloth).x)
		moved += _tip(cloth).distance_to(last)
		last = _tip(cloth)
	_check(least > FlagCloth.SIZE.x * 0.5, "standing: the breeze keeps it spread, never nearer than %.2f m" % least)
	_check(moved > 0.5, "standing: it flutters (%.2f m)" % moved)
	_check(_stretch(cloth) < 0.12, "it does not stretch (%.3f)" % _stretch(cloth))
	for way: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		for i: int in 150:
			flag.global_position += way * 5.0 / Engine.physics_ticks_per_second
			await get_tree().physics_frame
		_check(_tip(cloth).dot(way) < -0.3, "carried towards %s it streams behind (%.2f)" % [way, _tip(cloth).dot(way)])
		_check(_stretch(cloth) < 0.2, "running does not stretch it (%.3f)" % _stretch(cloth))
	await _remove(flag)


func _touch() -> void:
	var flag: GameFlag = _flag()
	var cloth: FlagCloth = _cloth(flag)
	await _steps(120)
	var ball: RigidBody3D = RigidBody3D.new()
	ball.freeze = true
	ball.collision_layer = 4
	var shape: CollisionShape3D = CollisionShape3D.new()
	var round_shape: SphereShape3D = SphereShape3D.new()
	round_shape.radius = 0.2
	shape.shape = round_shape
	ball.add_child(shape)
	add_child(ball)
	ball.global_position = cloth.global_position + Vector3(0.45, FlagCloth.BOTTOM + 0.3, 0.0)
	await _steps(60)
	var nearest: float = INF
	for point: Vector3 in cloth.points():
		nearest = minf(nearest, point.distance_to(ball.global_position))
	_check(nearest > 0.18, "a body in the cloth pushes it aside (nearest %.2f m)" % nearest)
	ball.free()  # gone in the middle of a touch
	await _steps(4)
	_check(_finite(cloth), "a body freed while touching is no trouble")
	await _remove(flag)


func _blasts() -> void:
	var flag: GameFlag = _flag()
	var cloth: FlagCloth = _cloth(flag)
	await _steps(120)
	var before: Vector3 = _tip(cloth)
	EventBus.publish_explosion(cloth.global_position + Vector3(0.6, 0.6, 1.0), 2.0)
	var farthest: float = 0.0
	for i: int in 30:
		await get_tree().physics_frame
		farthest = maxf(farthest, before.z - _tip(cloth).z)
	_check(farthest > 0.25, "a blast throws it away from the explosion (%.2f m)" % farthest)
	await _steps(300)
	_check(_tip(cloth).x > 0.4 and _stretch(cloth) < 0.12, "and it settles again")
	before = _tip(cloth)
	cloth.blast(cloth.global_position + Vector3(0, 30, 0), 2.0)
	cloth.blast(Vector3(NAN, 0, 0), 2.0)
	cloth.blast(Vector3.ZERO, -500.0)
	cloth.blast(Vector3.ZERO, INF)
	cloth.blast(cloth.points()[20], 999999.0)
	for i: int in 10:
		cloth.blast(cloth.points()[12], 3.0)
	await _steps(60)
	_check(_finite(cloth) and _stretch(cloth) < 0.6, "broken, huge and zero-distance blasts keep it whole")
	await _remove(flag)


func _extremes() -> void:
	var flag: GameFlag = _flag()
	var cloth: FlagCloth = _cloth(flag)
	await _steps(10)
	flag.global_position += Vector3(500, 80, -300)
	await _steps(4)
	_check(_finite(cloth) and _stretch(cloth) < 0.12, "a teleport takes it along")
	flag.freeze = false
	flag.linear_velocity = Vector3(999999, -999999, 999999)
	await _steps(30)
	_check(_finite(cloth), "an extreme speed keeps it finite")
	flag.global_position = Vector3.ZERO
	for i: int in FlagCloth.COUNT:
		cloth._points[i] = Vector3.ZERO if i % 2 == 0 else Vector3(NAN, 0, 0)
	await _steps(30)
	_check(_finite(cloth) and _stretch(cloth) < 0.3, "it recovers from broken points")
	flag.queue_free()
	EventBus.publish_explosion(Vector3.ZERO, 2.0)
	await _steps(4)
	_check(not is_instance_valid(flag), "freed in the frame of a blast")


## The flag's body falls and lands the same with and without its cloth.
func _same_physics() -> void:
	var paths: Array[PackedVector3Array] = []
	for with_cloth: bool in [true, false]:
		var floor_body: StaticBody3D = StaticBody3D.new()
		var shape: CollisionShape3D = CollisionShape3D.new()
		var slab: BoxShape3D = BoxShape3D.new()
		slab.size = Vector3(40, 1, 40)
		shape.shape = slab
		floor_body.add_child(shape)
		floor_body.position.y = -0.5
		add_child(floor_body)
		var flag: GameFlag = FLAG.instantiate() as GameFlag
		if not with_cloth:
			var cloth: Node = flag.get_node(^"ClothPhysics")
			flag.remove_child(cloth)
			cloth.free()
		flag.position = Vector3(0, 2, 0)
		add_child(flag)
		flag.linear_velocity = Vector3(3, 4, 1)
		var path: PackedVector3Array = PackedVector3Array()
		for i: int in 200:
			await get_tree().physics_frame
			path.append(flag.global_position)
		paths.append(path)
		await _remove(flag)
		await _remove(floor_body)
	var apart: float = 0.0
	for i: int in paths[0].size():
		apart = maxf(apart, paths[0][i].distance_to(paths[1][i]))
	_check(apart < 0.001, "the cloth does not change how the flag flies and lands (%.5f m)" % apart)


func _qualities() -> void:
	var flag: GameFlag = _flag()
	for i: int in 10:
		ModelQuality.level = (i % 3) as ModelQuality.Level
		ModelSkin.shapes_only = i % 4 == 3
		ModelSkin.refresh_all(get_tree())
		await get_tree().physics_frame
		if not ModelSkin.shapes_only and _find_material(flag) == null:
			_check(false, "quality %d has its cloth" % ModelQuality.level)
	ModelQuality.level = ModelQuality.Level.LOW
	ModelSkin.shapes_only = false
	ModelSkin.refresh_all(get_tree())
	await _steps(2)
	_check(_find_material(flag) != null, "ten quick changes of quality leave the cloth dressed")
	await _remove(flag)


## The light at a flag's base: on the floor only, and safe with broken values.
func _glow() -> void:
	var ledge: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var slab: BoxShape3D = BoxShape3D.new()
	slab.size = Vector3(2, 1, 4)
	shape.shape = slab
	ledge.add_child(shape)
	add_child(ledge)
	ledge.global_position = Vector3(-1, -0.5, 0)  # its edge is at x 0
	await _steps(2)
	var glow: FloorGlow = FloorGlow.create(1.2, Color.RED, 0.4, 0.4)
	add_child(glow)
	glow.lay(Vector3(-0.3, 0, 0))
	var parts: Array = glow.mesh.surface_get_arrays(0)
	var wrong: int = 0
	var dark: int = 0
	for i: int in (parts[Mesh.ARRAY_VERTEX] as PackedVector3Array).size():
		var at: Vector3 = glow.global_transform * (parts[Mesh.ARRAY_VERTEX] as PackedVector3Array)[i]
		var lit: bool = (parts[Mesh.ARRAY_COLOR] as PackedColorArray)[i].a > 0.5
		dark += 0 if lit else 1
		if absf(at.x) > 0.02 and lit != (at.x < 0.0):
			wrong += 1
	_check(dark > 0 and wrong == 0, "the light ends at the edge of the floor (%d dark points, %d wrong)" % [dark, wrong])
	glow.lay(Vector3(NAN, 0, 0))
	glow.follow(Vector3.ZERO, Vector3.ZERO)
	glow.follow(Vector3.ZERO, Vector3(NAN, 1, 0))
	_check(glow.global_transform.is_finite(), "broken places and slopes keep it finite")
	for radius: float in [0.0, -500.0, 999999.0, NAN]:
		var odd: FloorGlow = FloorGlow.create(radius, Color.BLUE, INF, -1.0)
		add_child(odd)
		_check(odd.scale.is_finite() and odd.scale.x > 0.0, "radius %s gives a usable size" % radius)
		odd.free()
	await _remove(glow)
	await _remove(ledge)


func _orphans() -> void:
	await _steps(4)
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 20:
		var flag: GameFlag = _flag()
		await get_tree().physics_frame
		flag.queue_free()
	await _steps(4)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) <= before, "20 flags come and go without orphans")


func _flag() -> GameFlag:
	var flag: GameFlag = FLAG.instantiate() as GameFlag
	flag.freeze = true
	add_child(flag)
	return flag


func _cloth(flag: GameFlag) -> FlagCloth:
	return flag.get_node(^"ClothPhysics") as FlagCloth


func _find_material(flag: GameFlag) -> ShaderMaterial:
	var mesh: MeshInstance3D = flag.get_node(^"Model").find_child("Cloth", true, false) as MeshInstance3D
	return mesh.material_override as ShaderMaterial if mesh != null else null


## The middle of the free edge, seen from the pole.
func _tip(cloth: FlagCloth) -> Vector3:
	var middle: int = FlagCloth.ROWS / 2 * FlagCloth.COLUMNS
	return cloth.points()[middle + FlagCloth.COLUMNS - 1] - cloth.points()[middle]


## The largest change of length between neighbours along the cloth, as a share.
func _stretch(cloth: FlagCloth) -> float:
	var worst: float = 0.0
	var even: float = FlagCloth.SIZE.x / (FlagCloth.COLUMNS - 1)
	for i: int in FlagCloth.COUNT:
		if i % FlagCloth.COLUMNS > 0:
			worst = maxf(worst, cloth.points()[i].distance_to(cloth.points()[i - 1]) / even - 1.0)
	return worst


func _finite(cloth: FlagCloth) -> bool:
	for point: Vector3 in cloth.points():
		if not point.is_finite():
			return false
	return true


func _remove(node: Node) -> void:
	node.queue_free()
	await _steps(2)


func _steps(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("T-522 %s: %s" % ["PASS" if ok else "FAIL", label])
