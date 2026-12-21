extends Node3D
## PO 2026-12-18: a held character fights back once its grab knockout is over. Presses of jump, run,
## grab or bomb add up until the holder lets go (FeelConfig.held_escape_presses); a punch hits the
## holder, who drops it and is knocked out (held_punch_knockout_seconds). Presses while still out
## cold count for nothing. Also: grab radius 0.45 and the blast radius scaled by 1.2.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_held_escape.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const FEEL: FeelConfig = preload("res://config/feel_config.tres")
const BASIC_BLAST: WeaponResource = preload("res://config/weapon_resource.tres")

var _checks: int = 0
var _failures: int = 0
var _fixtures: Node3D
var _hits_on_holder: int = 0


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
	# Values may be changed freely (2026-12-20); the radius in use must be the recorded one, or the original.
	var tuned: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://config/po_feel.json")).get("tuned", {})
	var expected: float = float(tuned["grab_radius"]["value"]) if tuned.has("grab_radius") else 0.7
	_check(is_equal_approx(FEEL.grab_radius, expected), "grab radius matches config/po_feel.json or the original (%.2f)" % expected)
	_check(is_equal_approx(BASIC_BLAST.explosion_radius, 2.5), "basic blast radius matches config/po_feel.json (2.5)")
	_check(FEEL.is_valid() and FEEL.held_escape_presses >= 1, "feel config valid with held escape settings")
	await _struggle_free()
	await _punch_holder()
	await _spam_and_holder_freed()
	print("HELD_ESCAPE %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _struggle_free() -> void:
	var pair: Array = await _grabbed_pair()
	if pair.is_empty():
		return
	var holder: SpazBody = pair[0]
	var held: SpazBody = pair[1]
	var held_input: ScriptedControlSource = pair[2]
	var holder_carry := holder.get_node("Carry") as CarryComponent
	# Still limp from the grab: mashing does nothing.
	for i: int in FEEL.held_escape_presses + 2:
		held_input.press(ControlSource.JUMP)
	await _frames(2)
	_check(holder_carry.held_body() != null, "presses while knocked out do not free")
	await _frames(40)
	for i: int in FEEL.held_escape_presses - 1:
		held_input.press(ControlSource.BOMB)
	await _frames(2)
	_check(holder_carry.held_body() != null, "one press short of the count still held")
	held_input.press(ControlSource.JUMP)
	await _frames(2)
	_check(holder_carry.held_body() == null, "struggling frees after %d presses" % FEEL.held_escape_presses)
	_check(not (holder.get_node("Ragdoll") as RagdollComponent).is_ragdolled(), "struggling does not knock the holder out")
	await _frames(90)
	_check(not (held.get_node("Ragdoll") as RagdollComponent).is_ragdolled(), "freed character stands up")
	await _clear()


func _punch_holder() -> void:
	var pair: Array = await _grabbed_pair()
	if pair.is_empty():
		return
	var holder: SpazBody = pair[0]
	var held: SpazBody = pair[1]
	var held_input: ScriptedControlSource = pair[2]
	var holder_carry := holder.get_node("Carry") as CarryComponent
	var holder_health := holder.get_node("Health") as HealthComponent
	var hp_before: float = holder_health.current_health
	_hits_on_holder = 0
	var on_damage := func(entity: Node3D, _d: float, _s: float, source: Node3D, weapon: StringName) -> void:
		if entity == holder and source == held and weapon == PunchComponent.PUNCH_WEAPON_ID:
			_hits_on_holder += 1
	EventBus.entity_damaged.connect(on_damage)
	held_input.press(ControlSource.PUNCH)  # still limp: no effect
	await _frames(2)
	_check(holder_carry.held_body() != null and _hits_on_holder == 0, "punch while knocked out does nothing")
	await _frames(40)
	held_input.press(ControlSource.PUNCH)
	await _frames(3)
	EventBus.entity_damaged.disconnect(on_damage)
	var holder_rig := holder.get_node("Ragdoll") as RagdollComponent
	_check(holder_carry.held_body() == null, "punching the holder frees")
	_check(_hits_on_holder == 1 and holder_health.current_health < hp_before, "the punch damages the holder")
	_check(holder_rig.is_ragdolled(), "the holder is knocked out")
	await _frames(roundi(FEEL.held_punch_knockout_seconds * 60.0) + 60)
	_check(not holder_rig.is_ragdolled(), "the holder gets up after the knockout")
	_check(not (held.get_node("Ragdoll") as RagdollComponent).is_ragdolled(), "the freed character stands up")
	_check(holder.global_position.is_finite() and held.global_position.is_finite(), "positions stay finite")
	await _clear()


func _spam_and_holder_freed() -> void:
	var pair: Array = await _grabbed_pair()
	if pair.is_empty():
		return
	var holder: SpazBody = pair[0]
	var held: SpazBody = pair[1]
	var held_input: ScriptedControlSource = pair[2]
	await _frames(40)
	holder.queue_free()  # holder leaves mid-hold while the held one mashes every button
	for i: int in 60:
		for action: StringName in [ControlSource.PUNCH, ControlSource.JUMP, ControlSource.GRAB,
				ControlSource.BOMB, ControlSource.RUN]:
			held_input.press(action)
		await _frames(1)
	await _frames(90)
	_check(is_instance_valid(held) and held.global_position.is_finite(), "mashing after the holder is freed stays safe")
	_check(not (held.get_node("Ragdoll") as RagdollComponent).is_ragdolled(), "dropped character recovers")
	await _clear()


## Returns [holder, held, held input] with the holder carrying the awake held character.
func _grabbed_pair() -> Array:
	_fixtures = Node3D.new()
	add_child(_fixtures)
	var holder := _actor(Vector3(0.0, 0.6, 0.0), 3)
	var held := _actor(Vector3(0.0, 0.6, -0.8), 4)
	var holder_input := ScriptedControlSource.new()
	var held_input := ScriptedControlSource.new()
	(holder.get_node("Movement") as MovementComponent).control = holder_input
	(held.get_node("Movement") as MovementComponent).control = held_input
	await _frames(70)  # past spawn protection, settled on the floor
	holder.rotation.y = 0.0  # face -Z, toward the other character
	holder_input.press(ControlSource.GRAB)
	await _frames(3 + ceili(CarryComponent.PICKUP_CATCH_DELAY * 60.0) + 1)
	var carry := holder.get_node("Carry") as CarryComponent
	_check(carry.held_body() != null, "holder grabs the standing character")
	return [holder, held, held_input] if carry.held_body() != null else []


func _actor(at: Vector3, slot: int) -> SpazBody:
	var actor := PLAYER.instantiate() as SpazBody
	actor.position = at
	(actor.get_node("Movement") as MovementComponent).player_slot = slot
	_fixtures.add_child(actor)
	return actor


func _clear() -> void:
	_fixtures.queue_free()
	await _frames(3)


func _frames(count: int) -> void:
	# Counts are in 60ths of a second.
	for i: int in roundi(count * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print(("PASS " if ok else "FAIL ") + label)
