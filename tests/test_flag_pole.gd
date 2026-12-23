extends Node3D
## The flag pole sways and rights itself as in the original, and is carried by its foot.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_flag_pole.tscn

const FLAG: PackedScene = preload("res://scenes/items/game_flag.tscn")
const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")


class Walk extends ControlSource:
	var way: Vector2 = Vector2.ZERO
	func move_vector() -> Vector2:
		return way


var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(80, 1, 80)
	shape.shape = slab
	ground.add_child(shape)
	ground.position.y = -0.5
	add_child(ground)
	await _standing()
	await _carried()
	print("FLAG_POLE %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(mini(_failures, 1))


func _standing() -> void:
	var flag := FLAG.instantiate() as GameFlag
	flag.position = Vector3(0, 0.6, 0)
	add_child(flag)
	await _seconds(2.0)
	_check(_lean(flag) < 5.0 and absf(flag.global_position.y - 0.5) < 0.05, "left alone it stands upright (%.1f deg)" % _lean(flag))
	flag.knock(flag.global_position + Vector3(-1, 1, 0), Vector3(5, 0, 0))
	var most: float = 0.0
	var turns: int = 0
	var side: float = 1.0
	for i: int in Engine.physics_ticks_per_second * 2:
		await get_tree().physics_frame
		most = maxf(most, _lean(flag))
		var x: float = flag.global_basis.y.x
		if absf(x) > 0.02 and signf(x) != side:
			side = signf(x)
			turns += 1
	_check(most > 10.0 and most < 90.0, "a hit near the top tips it (%.0f deg)" % most)
	_check(turns >= 1, "and it swings back past upright (%d times)" % turns)
	await _seconds(2.0)
	_check(_lean(flag) < 5.0, "then stands again (%.1f deg)" % _lean(flag))
	flag.global_transform = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 0.3, 0))
	flag.sleeping = false
	await _seconds(3.0)
	_check(_lean(flag) < 5.0, "laid flat it rises by itself (%.1f deg)" % _lean(flag))
	flag.knock(Vector3(NAN, 0, 0), Vector3.ONE)
	flag.angular_velocity = Vector3(1e5, -1e5, 1e5)
	await _seconds(4.0)
	_check(flag.global_transform.is_finite() and _lean(flag) < 10.0, "a broken hit and a wild spin settle again")
	flag.queue_free()
	await _seconds(0.1)


func _carried() -> void:
	var actor := PLAYER.instantiate() as SpazBody
	actor.position = Vector3(0, 1, 0)
	add_child(actor)
	actor.model = load("res://assets/models/characters/teddy_bear/teddy_bear.glb")
	var walk := Walk.new()
	(actor.get_node("Movement") as MovementComponent).control = walk
	await _seconds(1.0)
	var flag := FLAG.instantiate() as GameFlag
	flag.position = actor.global_position - actor.global_basis.z * 0.5
	add_child(flag)
	await _seconds(0.1)
	var carry := actor.get_node("Carry") as CarryComponent
	carry._attach(flag)
	await _seconds(1.5)
	_check(flag.holder() == actor and _lean(flag) < 25.0, "held, it stays up (%.0f deg)" % _lean(flag))
	_check(_hands_off(actor, flag) < 0.12, "both drawn hands are on its base plate (%.2f m off)" % _hands_off(actor, flag))
	var most: float = 0.0
	var off: float = 0.0
	for way: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
		walk.way = way
		for i: int in Engine.physics_ticks_per_second:
			await get_tree().physics_frame
			most = maxf(most, _lean(flag))
			if i % 10 == 0:
				off = maxf(off, _hands_off(actor, flag))
	_check(most > 8.0, "running about sways it (%.0f deg)" % most)
	_check(flag.holder() == actor and off < 0.12, "and the hands stay on it (%.2f m off)" % off)
	walk.way = Vector2.ZERO
	carry.request_throw()
	await _seconds(4.0)
	_check(flag.holder() == null and _lean(flag) < 5.0, "thrown, it lands and stands up (%.1f deg)" % _lean(flag))
	# PO 2026-12-23: a bomb is held up clear of the head, on both hands.
	carry._spawn_bomb()
	await _seconds(1.0)
	var bomb := carry.held_body() as BombBase
	var clear: float = bomb.global_position.y - 0.3 - actor.head().global_position.y if bomb != null else -INF
	var apart: float = 0.0
	for out: float in [-1.0, 1.0]:
		var drawn: Transform3D = actor.visual._draw_arm(SpazBody.Part.LOWER_ARM_L if out < 0.0 else SpazBody.Part.LOWER_ARM_R)
		var hand: Vector3 = drawn * Vector3(0.0, 0.0, SpazVisual.ELBOW_TOP - SpazVisual.LOWER_LENGTH)
		apart = maxf(apart, hand.distance_to(bomb.global_position) - 0.3 if bomb != null else INF)
	_check(clear > 0.1 and apart < 0.05, "a bomb is held above the head (%.2f m over its middle) with both hands on it (%.2f m off)" % [clear, apart])


## How far the farther drawn hand is from the surface of the base plate (0.15 wide).
func _hands_off(actor: SpazBody, flag: GameFlag) -> float:
	var visual: SpazVisual = actor.visual
	var worst: float = 0.0
	for out: float in [-1.0, 1.0]:
		var drawn: Transform3D = visual._draw_arm(SpazBody.Part.LOWER_ARM_L if out < 0.0 else SpazBody.Part.LOWER_ARM_R)
		var hand: Vector3 = drawn * Vector3(0.0, 0.0, SpazVisual.ELBOW_TOP - SpazVisual.LOWER_LENGTH)
		var local: Vector3 = flag.get_global_transform_interpolated().affine_inverse() * hand
		worst = maxf(worst, maxf(Vector2(local.x, local.z).length() - 0.15, absf(local.y + 0.5) - 0.04))
	return worst


func _lean(flag: GameFlag) -> float:
	return rad_to_deg(flag.global_basis.y.angle_to(Vector3.UP))


func _seconds(s: float) -> void:
	for i: int in roundi(s * Engine.physics_ticks_per_second):
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("FLAG_POLE %s: %s" % ["PASS" if ok else "FAIL", label])
