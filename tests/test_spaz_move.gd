extends Node3D
## T-511 R3: walking, running, turning, stopping and jumping on the rolling ball.
## godot --headless --path . res://tests/test_spaz_move.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")

var _failed: int = 0
var _jumps: int = 0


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
	EventBus.character_jumped.connect(func(_who: Node3D) -> void: _jumps += 1)
	await _every_direction()
	await _spin()
	await _run_and_stop()
	await _jump()
	await _bad_tuning()
	await _moved_from_outside()
	await _spawn_cycles()
	print("test_spaz_move: %s (%d failed)" % ["PASS" if _failed == 0 else "FAIL", _failed])
	get_tree().quit(0 if _failed == 0 else 1)


## The stick decides the heading, whatever way the ball has rolled before.
func _every_direction() -> void:
	var body: SpazBody = await _spawn()
	var pad: ScriptedControlSource = _pad(body)
	var feel: FeelConfig = _feel(body)
	for index: int in 12:
		var stick: Vector2 = Vector2.from_angle(index * 2.4)
		pad.set_move(stick)
		await _steps(90)
		var flat: Vector2 = Vector2(body.velocity.x, body.velocity.z)
		_check("walks toward %.1v" % stick, flat.normalized().dot(stick) > 0.95 and absf(flat.length() - feel.walk_speed) < 0.45)
		var ahead: Vector3 = -body.global_basis.z
		_check("faces %.1v" % stick, Vector2(ahead.x, ahead.z).dot(stick) > 0.9)
	body.free()
	for yaw: float in [PI * 0.5, PI, -2.1]:
		var turned: SpazBody = await _spawn(90, yaw)
		_pad(turned).set_move(Vector2.RIGHT)
		await _steps(60)
		_check("walks straight when spawned facing %.1f" % yaw, turned.global_position.x > 0.6 and absf(turned.global_position.z) < 0.1)
		turned.free()


## Circling the stick spins the body as fast as the stick goes, up to dizziness. Measured in the
## original (bs_probe spin_walk_*, 3 reps): 2 turns a second spin at 12.5 rad/s and 3 at 18.7, and
## both knock the spinner out dizzy after about 1.1 s.
func _spin() -> void:
	for turns: float in [2.0, 3.0]:
		var body: SpazBody = await _spawn()
		var pad: ScriptedControlSource = _pad(body)
		var total: float = 0.0
		var last: float = NAN
		var dizzy_at: float = -1.0
		for step: int in 240:
			pad.set_move(Vector2.from_angle(TAU * turns * step / 120.0))
			await _steps(1)
			var ahead: Vector3 = -body.torso().global_basis.z
			var yaw: float = atan2(ahead.x, ahead.z)
			if step >= 30 and dizzy_at < 0.0 and is_finite(last):
				total += absf(angle_difference(last, yaw))
			last = yaw
			if dizzy_at < 0.0 and body.knockout_left > 0.0:
				dizzy_at = step / 120.0
		var rate: float = total / maxf(0.01, (dizzy_at if dizzy_at > 0.0 else 2.0) - 0.25)
		var want: float = TAU * turns
		_check("circling the stick %d times a second spins at %.1f rad/s (stick %.1f)" % [turns, rate, want], absf(rate - want) < want * 0.15)
		_check("and gets dizzy after about a second (%.2f s, original 1.1 s)" % dizzy_at, dizzy_at > 0.8 and dizzy_at < 1.5)
		body.queue_free()
		await _steps(4)


func _run_and_stop() -> void:
	var body: SpazBody = await _spawn()
	var pad: ScriptedControlSource = _pad(body)
	pad.set_move(Vector2.RIGHT)
	pad.set_run(1.0)
	await _steps(480)
	var top: float = body.velocity.x
	_check("runs at the tuned top speed (%.2f m/s)" % top, absf(top - _feel(body).run_speed) < _feel(body).run_speed * 0.1)
	pad.set_move(Vector2.ZERO)
	pad.set_run(0.0)
	var from: float = body.global_position.x
	await _steps(90)
	_check("stops within 1.2 m (%.2f m)" % (body.global_position.x - from), body.global_position.x - from < 1.2 and absf(body.velocity.x) < 0.5)
	_check("still on its feet", body.torso().global_basis.y.y > 0.8 and body.is_on_floor())
	body.free()


func _jump() -> void:
	var body: SpazBody = await _spawn()
	var pad: ScriptedControlSource = _pad(body)
	_jumps = 0
	var ball: RigidBody3D = body.parts[SpazBody.Part.ROLLER]
	var rest: float = ball.global_position.y
	for press: int in 10:
		pad.press(ControlSource.JUMP)
	_check("ten presses in one step jump once", _jumps == 1)
	var top: float = rest
	for step: int in 120:
		await get_tree().physics_frame
		top = maxf(top, ball.global_position.y)
	_check("jumps %.2f m high" % (top - rest), absf(top - rest - _feel(body).jump_height) < 0.08)
	_check("lands on its feet", body.is_on_floor() and body.torso().global_basis.y.y > 0.8)
	body.free()


func _bad_tuning() -> void:
	for value: float in [0.0, -500.0, 999999.0, NAN]:
		var body: SpazBody = await _spawn()
		var movement: MovementComponent = body.get_node("Movement") as MovementComponent
		var feel: FeelConfig = movement.feel_config.duplicate() as FeelConfig
		movement.feel_config = feel
		feel.run_speed = value
		feel.walk_speed = value
		feel.jump_height = value
		var pad: ScriptedControlSource = _pad(body)
		pad.set_move(Vector2(value, 1.0))
		pad.set_run(value)
		pad.press(ControlSource.JUMP)
		var sane: bool = true
		for step: int in 90:
			await get_tree().physics_frame
			sane = sane and _finite(body)
		_check("speed and jump of %s stay finite" % value, sane)
		body.free()


func _moved_from_outside() -> void:
	var body: SpazBody = await _spawn()
	body.global_position += Vector3(5.0, 1.0, -3.0)
	await _steps(2)
	_check("moving the root moves every part", body.head().global_position.distance_to(body.global_position) < 0.7
		and body.torso().global_position.distance_to(Vector3(5.0, 1.5, -3.0)) < 0.2)
	body.velocity = Vector3(0.0, 4.0, 0.0)
	await _steps(2)
	_check("setting the velocity moves every part", body.parts[SpazBody.Part.FOOT_L].linear_velocity.y > 2.0)
	await _steps(120)
	_check("lands and stands", body.is_on_floor() and _finite(body))
	body.free()


func _spawn_cycles() -> void:
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for cycle: int in 20:
		var body: SpazBody = await _spawn(2)
		_pad(body).press(ControlSource.JUMP)
		body.free()
	_check("20 spawns leave no orphans", int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == before
		and int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) == nodes)


func _spawn(settle: int = 90, yaw: float = 0.0) -> SpazBody:
	var body: SpazBody = PLAYER.instantiate() as SpazBody
	body.position.y = SpazBody.STAND_HEIGHT + 0.02
	body.rotation.y = yaw
	add_child(body)
	await _steps(settle)
	return body


func _pad(body: SpazBody) -> ScriptedControlSource:
	var pad: ScriptedControlSource = ScriptedControlSource.new()
	(body.get_node("Movement") as MovementComponent).control = pad
	return pad


func _feel(body: SpazBody) -> FeelConfig:
	return (body.get_node("Movement") as MovementComponent).feel_config


func _steps(count: int) -> void:
	for step: int in count:
		await get_tree().physics_frame


func _finite(body: SpazBody) -> bool:
	for part: RigidBody3D in body.parts:
		if not part.global_transform.is_finite() or not part.linear_velocity.is_finite():
			return false
	return true


func _check(label: String, ok: bool) -> void:
	print("  %s %s" % ["ok  " if ok else "FAIL", label])
	if not ok:
		_failed += 1
