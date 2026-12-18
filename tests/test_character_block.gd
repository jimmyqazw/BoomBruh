extends Node3D
## PO 2026-12-18: characters block each other (layer 3 character_body in the standing mask) and the
## capsule radius is 0.36 m. A player running full speed into an idle one is stopped at the
## capsule edge and never passes through; two characters spawned on one spot stay finite.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_character_block.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const CHARACTER_LAYER: int = 1 << 2

var _checks: int = 0
var _failures: int = 0
var _fixtures: Node3D


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40.0, 1.0, 40.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	add_child(floor_body)
	_fixtures = Node3D.new()
	add_child(_fixtures)
	await _run_into()
	await _same_spot()
	print("CHARACTER_BLOCK %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _run_into() -> void:
	var runner := _actor(Vector3(-10.0, 0.6, 0.0), 1)
	var idle := _actor(Vector3(0.0, 0.6, 0.0), 2)
	var radius: float = ((runner.get_node("Collision") as CollisionShape3D).shape as CapsuleShape3D).radius
	_check(is_equal_approx(radius, 0.36) and (runner.collision_mask & CHARACTER_LAYER) != 0,
		"capsule radius %.2f m and characters in the standing mask" % radius)
	Input.action_press(&"p1_move_right")
	Input.action_press(&"p1_run")
	var min_gap: float = INF
	var passed: bool = false
	var top_speed: float = 0.0
	for i: int in 360:
		await get_tree().physics_frame
		var gap: float = Vector2(idle.global_position.x - runner.global_position.x, idle.global_position.z - runner.global_position.z).length()
		min_gap = minf(min_gap, gap)
		top_speed = maxf(top_speed, runner.velocity.length())
		passed = passed or runner.global_position.x > idle.global_position.x
	Input.action_release(&"p1_move_right")
	Input.action_release(&"p1_run")
	var walk: float = MovementComponent.DEFAULT_FEEL.walk_speed
	_check(top_speed > walk, "the runner gets past walking speed (%.1f > %.1f m/s) before the contact" % [top_speed, walk])
	_check(not passed and min_gap >= 2.0 * radius - 0.03,
		"running into a character stops at the capsules (closest %.2f m, contact %.2f m), no pass-through" % [min_gap, 2.0 * radius])
	_check(runner.global_position.is_finite() and idle.global_position.is_finite(), "both stay finite")
	runner.queue_free()
	idle.queue_free()
	await _frames(3)


func _same_spot() -> void:
	var a := _actor(Vector3(0.0, 0.6, 3.0), 1)
	var b := _actor(Vector3(0.0, 0.6, 3.0), 2)
	await _frames(60)
	_check(a.global_position.is_finite() and b.global_position.is_finite() and a.velocity.is_finite() and b.velocity.is_finite(),
		"two characters spawned on one spot stay finite")
	a.queue_free()
	b.queue_free()
	await _frames(3)


func _actor(at: Vector3, slot: int) -> CharacterBody3D:
	var actor := PLAYER.instantiate() as CharacterBody3D
	actor.position = at
	(actor.get_node("Movement") as MovementComponent).player_slot = slot
	_fixtures.add_child(actor)
	return actor


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("CHARACTER_BLOCK %s: %s" % ["PASS" if ok else "FAIL", label])
