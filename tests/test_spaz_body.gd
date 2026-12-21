extends Node3D
## T-510 R3: the active ragdoll body under normal and absurd input.
## godot --headless --path . res://tests/test_spaz_body.tscn

const BODY: PackedScene = preload("res://scenes/characters/spaz_body.tscn")

var _failed: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var collision: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(200.0, 1.0, 200.0)
	collision.shape = box
	floor_body.add_child(collision)
	floor_body.position.y = -0.5
	add_child(floor_body)
	await _stands_and_turns()
	await _invalid_input()
	await _rapid_input()
	await _falls_and_stands_up()
	await _extreme_blasts()
	await _freed_inside_blast()
	await _spawn_and_free()
	print("test_spaz_body: %s (%d failed)" % ["PASS" if _failed == 0 else "FAIL", _failed])
	get_tree().quit(0 if _failed == 0 else 1)


func _stands_and_turns() -> void:
	var body: SpazBody = await _spawn(1.0)
	var lowest: float = INF
	for step: int in 120:
		await get_tree().physics_frame
		lowest = minf(lowest, body.parts[SpazBody.Part.HEAD].global_position.y)
	_check("stands for a second, head above 0.8", lowest > 0.8)
	_check("torso upright", body.torso().global_basis.y.y > 0.9)
	_check("stays in place", Vector2(body.torso().global_position.x, body.torso().global_position.z).length() < 0.3)
	body.move_input = Vector2(1.0, 0.0)
	await _steps(120)
	_check("walks where the stick points", body.torso().global_position.x > 1.0)
	_check("faces where it walks", (-body.torso().global_basis.z).x > 0.8)
	_check("limbs stay attached", _spread(body) < 1.5)
	_check("no part of the character collides with its own core", body.parts[SpazBody.Part.LOWER_ARM_L].get_collision_exceptions().size() >= SpazBody.CORE_COUNT)
	body.free()


func _invalid_input() -> void:
	var body: SpazBody = await _spawn(0.5)
	body.move_input = Vector2(NAN, INF)
	body.run_input = -INF
	await _steps(20)
	body.move_input = Vector2(-99999.0, 99999.0)
	body.run_input = 99999.0
	await _steps(60)
	_check("absurd sticks stay below the speed cap", body.torso().linear_velocity.length() < 12.0)
	body.move_input = Vector2.ZERO
	body.run_input = 0.0
	body.knock_out(NAN)
	body.knock_out(-5.0)
	body.knock_out(0.0)
	_check("bad knockout times are ignored", not body.is_knocked_out())
	body.apply_part_velocity(-1, Vector3.ONE)
	body.apply_part_velocity(99, Vector3.ONE)
	body.apply_part_velocity(0, Vector3(NAN, 0.0, 0.0))
	body.teleport(Transform3D(Basis.IDENTITY, Vector3(INF, 0.0, 0.0)))
	_check("bad blasts are ignored", not body.apply_blast(Vector3.ZERO, 0.0, 5.0)
		and not body.apply_blast(Vector3.ZERO, -2.0, 5.0) and not body.apply_blast(Vector3(NAN, 0.0, 0.0), 2.0, 5.0))
	await _steps(30)
	_check("finite after bad input", _finite(body))
	body.free()
	var plain: SpazBody = BODY.instantiate()
	plain.config = null
	plain.position.y = SpazBody.STAND_HEIGHT
	add_child(plain)
	await _steps(10)
	_check("null config falls back", plain.parts.size() == SpazBody.PART_NAMES.size() and _finite(plain))
	plain.free()


func _rapid_input() -> void:
	var body: SpazBody = await _spawn(1.0)
	var jumps: int = 0
	var punches: int = 0
	for press: int in 10:
		jumps += int(body.jump())
		punches += int(body.punch())
		await _steps(6)
	_check("ten presses in 0.5 s give at most two punches and two jumps", punches in [1, 2] and jumps in [1, 2])
	await _steps(120)
	_check("stands again after mashing", body.parts[SpazBody.Part.HEAD].global_position.y > 0.8 and _finite(body))
	body.free()


func _falls_and_stands_up() -> void:
	var body: SpazBody = await _spawn(1.0)
	body.knock_out(1.5)
	await _steps(120)
	_check("lies down when knocked out", body.parts[SpazBody.Part.HEAD].global_position.y < 0.7)
	_check("cannot act while down", not body.jump() and not body.punch())
	await _steps(240)
	_check("stands up by itself", not body.is_knocked_out() and body.parts[SpazBody.Part.HEAD].global_position.y > 0.8)
	body.free()


func _extreme_blasts() -> void:
	for speed: float in [0.0, -500.0, 999999.0]:
		var body: SpazBody = await _spawn(0.3)
		body.apply_blast(body.torso().global_position + Vector3(0.3, -0.2, 0.1), 2.5, speed)
		var sane: bool = true
		for step: int in 60:
			await get_tree().physics_frame
			sane = sane and _finite(body)
		_check("blast speed %s stays finite" % speed, sane)
		body.free()
	var overlapped: SpazBody = await _spawn(0.3)
	_check("zero distance blast hits", overlapped.apply_blast(overlapped.torso().global_position, 2.5, 16.0))
	await _steps(20)
	_check("zero distance blast throws it up", _finite(overlapped) and overlapped.torso().global_position.y > 1.0)
	overlapped.free()


func _freed_inside_blast() -> void:
	var bodies: Array[SpazBody] = []
	for index: int in 4:
		var body: SpazBody = BODY.instantiate()
		body.position = Vector3(index * 0.6, SpazBody.STAND_HEIGHT, 0.0)
		add_child(body)
		bodies.append(body)
	await _steps(10)
	for index: int in bodies.size():
		bodies[index].apply_blast(Vector3.ZERO, 4.0, 16.0)
		if index % 2 == 0:
			bodies[index].queue_free()
	await _steps(30)
	_check("survivors are fine when others are freed in the blast", not is_instance_valid(bodies[0]) and _finite(bodies[1]) and _finite(bodies[3]))
	bodies[1].free()
	bodies[3].free()


func _spawn_and_free() -> void:
	await _steps(2)
	var orphans: float = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var nodes: float = Performance.get_monitor(Performance.OBJECT_NODE_COUNT)
	for round_index: int in 20:
		var body: SpazBody = BODY.instantiate()
		add_child(body)
		await _steps(2)
		body.apply_blast(body.torso().global_position, 2.0, 16.0)
		body.queue_free()
		await get_tree().process_frame
	await _steps(2)
	_check("no orphans after 20 rounds", Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == orphans
		and Performance.get_monitor(Performance.OBJECT_NODE_COUNT) == nodes)


func _spawn(settle: float) -> SpazBody:
	var body: SpazBody = BODY.instantiate()
	body.position.y = SpazBody.STAND_HEIGHT
	add_child(body)
	await _steps(roundi(settle * 120.0))
	return body


func _steps(count: int) -> void:
	for step: int in count:
		await get_tree().physics_frame


func _finite(body: SpazBody) -> bool:
	for part: RigidBody3D in body.parts:
		if not part.global_transform.is_finite() or not part.linear_velocity.is_finite() or not part.angular_velocity.is_finite():
			return false
	return true


func _spread(body: SpazBody) -> float:
	var farthest: float = 0.0
	for part: RigidBody3D in body.parts:
		farthest = maxf(farthest, part.global_position.distance_to(body.torso().global_position))
	return farthest


func _check(label: String, passed: bool) -> void:
	print("  %s %s" % ["ok  " if passed else "FAIL", label])
	_failed += 0 if passed else 1
