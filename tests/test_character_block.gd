extends Node3D
## PO 2026-12-18: characters block each other. A player running full speed into an idle one is
## stopped at its body and never passes through; two characters spawned on one spot stay finite.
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
	var radius: float = runner.config.torso_radius
	_check((runner.torso().collision_mask & CHARACTER_LAYER) != 0 and (runner.torso().collision_layer & CHARACTER_LAYER) != 0,
		"characters collide with each other (torso radius %.2f m)" % radius)
	Input.action_press(&"p1_move_right")
	Input.action_press(&"p1_run")
	var min_gap: float = INF
	var passed: bool = false
	var touching: int = 0
	var top_speed: float = 0.0
	for i: int in 6 * Engine.physics_ticks_per_second:
		await get_tree().physics_frame
		var gap: float = Vector2(idle.global_position.x - runner.global_position.x, idle.global_position.z - runner.global_position.z).length()
		min_gap = minf(min_gap, gap)
		top_speed = maxf(top_speed, runner.velocity.length())
		if gap < 0.7:
			touching += 1
		# Pushing on for seconds slides a round body off sideways; the stop is judged over the first second.
		if touching <= Engine.physics_ticks_per_second:
			passed = passed or runner.global_position.x > idle.global_position.x
	Input.action_release(&"p1_move_right")
	Input.action_release(&"p1_run")
	var walk: float = MovementComponent.DEFAULT_FEEL.walk_speed
	_check(top_speed > walk, "the runner gets past walking speed (%.1f > %.1f m/s) before the contact" % [top_speed, walk])
	_check(touching > 0 and not passed and min_gap >= 2.0 * radius - 0.03,
		"running into a character stops at the bodies (closest %.2f m, contact %.2f m), no pass-through" % [min_gap, 2.0 * radius])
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


func _actor(at: Vector3, slot: int) -> SpazBody:
	var actor := PLAYER.instantiate() as SpazBody
	actor.position = at
	(actor.get_node("Movement") as MovementComponent).player_slot = slot
	_fixtures.add_child(actor)
	return actor


## Counts are in 60ths of a second.
func _frames(n: int) -> void:
	for i: int in roundi(n * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("CHARACTER_BLOCK %s: %s" % ["PASS" if ok else "FAIL", label])
