extends Node3D
## PO 2026-12-18: a short flurry of light hits knocks a character down. Stun from each hit adds up
## and only starts draining CharacterConfig.stun_decay_delay_seconds after the last one, so four
## standing punches at the punch cooldown knock down, while the same hits spread out do not.
## Also: blast launch force and lift raised by 1.2 (PO).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_stun_flurry.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const FEEL: FeelConfig = preload("res://config/feel_config.tres")
const CHARACTER: CharacterConfig = preload("res://config/character_config.tres")
const BASIC_BLAST: WeaponResource = preload("res://config/weapon_resource.tres")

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
	_check(is_equal_approx(BASIC_BLAST.explosion_impulse, 35.0) and is_equal_approx(BASIC_BLAST.upward_lift, 0.2),
		"blast launch force and lift match config/po_feel.json (35 and 0.2)")
	_check(CHARACTER.is_valid() and CHARACTER.stun_decay_delay_seconds > 0.0, "character config valid with stun decay delay")
	await _flurry_knocks_down()
	await _spread_hits_do_not()
	await _real_punches()
	print("STUN_FLURRY %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _flurry_knocks_down() -> void:
	var target := await _spawn(Vector3.ZERO, 5)
	var health := target.get_node("Health") as HealthComponent
	var rig := target.get_node("Ragdoll") as RagdollComponent
	var hits: int = ceili(CHARACTER.stun_threshold / FEEL.punch_base_stun)
	for i: int in hits:
		_check(not rig.is_ragdolled(), "still standing before hit %d" % (i + 1))
		health.apply_hit(FEEL.punch_damage, FEEL.punch_base_stun)
		await _seconds(FEEL.punch_cooldown_seconds + 0.05)
	_check(rig.is_ragdolled(), "%d standing punches at the cooldown knock down" % hits)
	await _seconds(CHARACTER.ragdoll_recovery_seconds + 1.0)
	_check(not rig.is_ragdolled() and is_zero_approx(health.current_stun), "gets up with the stun cleared")
	await _clear()


func _spread_hits_do_not() -> void:
	var target := await _spawn(Vector3.ZERO, 5)
	var health := target.get_node("Health") as HealthComponent
	var rig := target.get_node("Ragdoll") as RagdollComponent
	var spacing: float = CHARACTER.stun_decay_delay_seconds + CHARACTER.stun_decay_seconds + 0.2
	for i: int in 6:
		health.apply_hit(FEEL.punch_damage, FEEL.punch_base_stun)
		await _seconds(spacing)
	_check(not rig.is_ragdolled() and health.current_stun < FEEL.punch_base_stun, "hits spread out drain away and never knock down")
	await _clear()


func _real_punches() -> void:
	var target := await _spawn(Vector3.ZERO, 5)
	var puncher := await _spawn(Vector3(0.0, 0.0, 0.8), 6)
	var input := ScriptedControlSource.new()
	(puncher.get_node("Movement") as MovementComponent).control = input
	puncher.rotation.y = 0.0  # face -Z, toward the target
	var rig := target.get_node("Ragdoll") as RagdollComponent
	var landed: Array[int] = [0]  # lambdas capture locals by value: count through an array
	var on_damage := func(entity: Node3D, _d: float, _s: float, source: Node3D, _w: StringName) -> void:
		if entity == target and source == puncher:
			landed[0] += 1
	EventBus.entity_damaged.connect(on_damage)
	for i: int in 8:
		if rig.is_ragdolled():
			break
		input.press(ControlSource.PUNCH)
		await _seconds(FEEL.punch_cooldown_seconds + 0.05)
	EventBus.entity_damaged.disconnect(on_damage)
	_check(rig.is_ragdolled() and landed[0] >= 2, "a flurry of real standing punches knocks down (%d landed)" % landed[0])
	_check(target.global_position.is_finite() and puncher.global_position.is_finite(), "positions stay finite")
	await _clear()


func _spawn(at: Vector3, slot: int) -> SpazBody:
	if _fixtures == null or not is_instance_valid(_fixtures):
		_fixtures = Node3D.new()
		add_child(_fixtures)
	var actor := PLAYER.instantiate() as SpazBody
	actor.position = at + Vector3(0.0, 0.52, 0.0)
	(actor.get_node("Movement") as MovementComponent).player_slot = slot
	_fixtures.add_child(actor)
	await _seconds(1.2)  # past spawn protection
	return actor


func _clear() -> void:
	_fixtures.queue_free()
	_fixtures = null
	await _frames(3)


func _seconds(seconds: float) -> void:
	await _frames(roundi(seconds * Engine.physics_ticks_per_second))


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print(("PASS " if ok else "FAIL ") + label)
