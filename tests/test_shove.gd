extends Node3D
## Characters push each other with their bodies (developer request 2026-12-21). A ball pressing on
## another ball only rubs, so a character walked into is pushed toward a set speed
## (SpazBodyConfig.shove_walk_speed / shove_run_speed), and one standing still gives way (pushed_hold_scale).
## Distances are compared with the same walk with pushing switched off, not with fixed numbers.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_shove.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")

var _checks: int = 0
var _failures: int = 0
var _fixtures: Node3D


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60.0, 1.0, 60.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	add_child(floor_body)
	var config: SpazBodyConfig = (PLAYER.instantiate() as SpazBody).config
	_check(config.shove_force > 0.0 and config.shove_walk_speed > 0.0 and config.pushed_hold_scale < 1.0, "pushing is on in the body config")
	var pushed: float = await _push(true, false)
	var blocked: float = await _push(false, false)
	_check(pushed > blocked * 3.0 and pushed > config.shove_walk_speed * 2.0 * 0.5, "a walker pushes a standing character along (%.2f m, %.2f m without pushing)" % [pushed, blocked])
	var run_pushed: float = await _push(true, true)
	_check(run_pushed >= pushed * 0.8, "a runner pushes at least about as far (%.2f m)" % run_pushed)
	# Two balls pressing on each other already let one walker give way a little; pushing must not add to it.
	var drift: float = await _head_on(true)
	var drift_before: float = await _head_on(false)
	_check(drift <= drift_before + 0.2, "two walking into each other drift no more than without pushing (%.2f m, %.2f m)" % [drift, drift_before])
	print("SHOVE %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


## How far a standing character is pushed in 2 s by another walking into it.
func _push(on: bool, run: bool) -> float:
	var pair: Array = await _pair(on)
	var walker: SpazBody = pair[0]
	var standing: SpazBody = pair[1]
	var input: ScriptedControlSource = pair[2]
	input.set_move(Vector2(0.0, -1.0))
	input.set_run(1.0 if run else 0.0)
	await _frames(120)  # walks up to it
	var start: Vector3 = standing.global_position
	await _frames(240)
	var moved: float = Vector2(standing.global_position.x - start.x, standing.global_position.z - start.z).length()
	_check(walker.global_position.is_finite() and standing.global_position.is_finite(), "positions stay finite")
	await _clear()
	return moved


## Net drift of two characters walking into each other.
func _head_on(on: bool) -> float:
	var pair: Array = await _pair(on)
	var a: SpazBody = pair[0]
	var b: SpazBody = pair[1]
	(pair[2] as ScriptedControlSource).set_move(Vector2(0.0, -1.0))
	(pair[3] as ScriptedControlSource).set_move(Vector2(0.0, 1.0))
	await _frames(120)
	var start: Vector3 = (a.global_position + b.global_position) * 0.5
	await _frames(240)
	var mid: Vector3 = (a.global_position + b.global_position) * 0.5
	await _clear()
	return Vector2(mid.x - start.x, mid.z - start.z).length()


func _pair(on: bool) -> Array:
	_fixtures = Node3D.new()
	add_child(_fixtures)
	var a: SpazBody = _actor(Vector3(0.0, 0.6, 2.0), 3, on)
	var b: SpazBody = _actor(Vector3(0.0, 0.6, 0.0), 4, on)
	await _frames(150)
	return [a, b, (a.get_node("Movement") as MovementComponent).control, (b.get_node("Movement") as MovementComponent).control]


func _actor(at: Vector3, slot: int, on: bool) -> SpazBody:
	var actor: SpazBody = PLAYER.instantiate()
	actor.config = actor.config.duplicate()
	if not on:
		actor.config.shove_force = 0.0
		actor.config.pushed_hold_scale = 1.0
	actor.position = at
	var movement := actor.get_node("Movement") as MovementComponent
	movement.player_slot = slot
	movement.control = ScriptedControlSource.new()
	_fixtures.add_child(actor)
	return actor


func _clear() -> void:
	_fixtures.queue_free()
	await _frames(4)


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("SHOVE FAIL: %s" % label)
