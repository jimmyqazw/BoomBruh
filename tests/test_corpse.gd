extends Node3D
## A dead body can be punched, blown about, picked up and thrown until it is gone (as in the original).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_corpse.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")

var _checks: int = 0
var _failures: int = 0
var _deaths: int = 0


func _ready() -> void:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(80, 1, 80)
	shape.shape = slab
	ground.add_child(shape)
	ground.position.y = -0.5
	add_child(ground)
	EventBus.character_died.connect(func(_who: Node3D, _killer: Node3D) -> void: _deaths += 1)
	await _punched()
	var living: float = await _grabbed(false)
	var dead: float = await _grabbed(true)
	_check(dead > living * 0.8, "a dead body flies like a living one (%.1f, %.1f m/s)" % [dead, living])
	await _living_first()
	await _dies_in_hand()
	print("CORPSE %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(mini(_failures, 1))


func _punched() -> void:
	var one: SpazBody = _spawn(Vector3(0, 1, 0))
	var two: SpazBody = _spawn(Vector3(0, 1, -0.6))
	await _seconds(0.8)
	two.global_position = one.global_position - one.global_basis.z * 0.55
	await _seconds(0.1)
	_kill(two)
	var hits: Array[int] = [0]
	var on_hit := func(who: Node3D, _d: float, _s: float, _by: Node3D, weapon: StringName) -> void:
		if who == two and weapon == &"punch":
			hits[0] += 1
	EventBus.entity_damaged.connect(on_hit)
	(one.get_node("Punch") as PunchComponent).try_punch()
	var fastest: float = 0.0
	for i: int in Engine.physics_ticks_per_second / 2:
		await get_tree().physics_frame
		fastest = maxf(fastest, two.head().linear_velocity.length())
	EventBus.entity_damaged.disconnect(on_hit)
	_check(hits[0] == 1, "a punch lands on a dead body once (%d)" % hits[0])
	_check(fastest > 1.0, "and shoves it (%.1f m/s)" % fastest)
	_check(_deaths == 1 and (two.get_node("Health") as HealthComponent).is_dead, "it does not die again (%d)" % _deaths)
	await _clear([one, two])


func _grabbed(dead: bool) -> float:
	var one: SpazBody = _spawn(Vector3(0, 1, 0))
	var two: SpazBody = _spawn(Vector3(0, 1, -0.6))
	await _seconds(0.8)
	if dead:
		_kill(two)
	await _seconds(0.2)
	var carry := one.get_node("Carry") as CarryComponent
	_lay_before(two, one)
	await _seconds(0.1)
	carry._grab_nearest()
	_check(SpazBody.of(carry.held_body()) == two, "a %s body is picked up" % ["dead" if dead else "living"])
	await _seconds(0.7)
	_check(SpazBody.of(carry.held_body()) == two and two.torso().global_position.y > one.torso().global_position.y,
		"and held up (%.2f over %.2f)" % [two.torso().global_position.y, one.torso().global_position.y])
	carry.request_throw()
	var speed: float = 0.0
	for i: int in 24:
		await get_tree().physics_frame
		var mean: Vector3 = Vector3.ZERO
		for part: RigidBody3D in two.parts:
			mean += part.linear_velocity * part.mass / two.total_mass()
		speed = maxf(speed, mean.length())
	_check(carry.held_body() == null and speed > 1.0, "and thrown (%.1f m/s)" % speed)
	await _seconds(0.5)
	_lay_before(two, one)
	await _seconds(0.1)
	carry._grab_nearest()
	var again: bool = SpazBody.of(carry.held_body()) == two
	two.queue_free()
	await _seconds(0.2)
	_check(again and carry.held_body() == null and not one.is_holding(), "the hands are empty once it is gone")
	await _clear([one])
	return speed


func _living_first() -> void:
	var one: SpazBody = _spawn(Vector3(0, 1, 0))
	var dead: SpazBody = _spawn(Vector3(0, 1, -3))
	var alive: SpazBody = _spawn(Vector3(0, 1, 3))
	await _seconds(0.8)
	_kill(dead)
	await _seconds(0.1)
	_lay_before(dead, one)
	alive.global_position = one.global_position - one.global_basis.z * 0.6
	await get_tree().physics_frame
	await get_tree().physics_frame
	var carry := one.get_node("Carry") as CarryComponent
	carry._grab_nearest()
	_check(SpazBody.of(carry.held_body()) == alive, "someone alive is grabbed before a dead body")
	await _clear([one, dead, alive])


func _dies_in_hand() -> void:
	var one: SpazBody = _spawn(Vector3(0, 1, 0))
	var two: SpazBody = _spawn(Vector3(0, 1, -0.6))
	await _seconds(0.8)
	var carry := one.get_node("Carry") as CarryComponent
	carry._attach(two.torso())
	await _seconds(0.3)
	_kill(two)
	await _seconds(0.4)
	_check(SpazBody.of(carry.held_body()) == two, "someone who dies while held stays in the hands")
	await _clear([one, two])


func _lay_before(body: SpazBody, one: SpazBody) -> void:
	var move: Vector3 = one.global_position - one.global_basis.z * 0.4 - body.torso().global_position
	for part: RigidBody3D in body.parts:
		part.global_position += move
		part.linear_velocity = Vector3.ZERO


func _kill(body: SpazBody) -> void:
	(body.get_node("Health") as HealthComponent).kill()


func _spawn(at: Vector3) -> SpazBody:
	var actor := PLAYER.instantiate() as SpazBody
	actor.position = at
	add_child(actor)
	return actor


func _clear(bodies: Array) -> void:
	for body: Node in bodies:
		body.queue_free()
	await _seconds(0.1)


func _seconds(s: float) -> void:
	for i: int in roundi(s * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("CORPSE %s: %s" % ["PASS" if ok else "FAIL", label])
