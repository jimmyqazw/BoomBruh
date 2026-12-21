extends Node3D
## As in the original (2026-12-21): a grabbed character only loses its balance once (spaz_node.cc:1671) and
## keeps its hands. It can punch its holder (the damage makes the holder drop it), grab the holder back,
## or pull out a bomb. There is no escape by mashing (PO 2026-12-18 rule removed) and no knockout on
## the grab. Also: grab radius and the blast radius as recorded.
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
	_check(FEEL.is_valid(), "feel config valid")
	await _awake_and_no_escape()
	await _punch_holder()
	await _grab_back()
	await _bomb_in_hand()
	await _spam_and_holder_freed()
	print("HELD_ESCAPE %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _awake_and_no_escape() -> void:
	var pair: Array = await _grabbed_pair()
	if pair.is_empty():
		return
	var holder: SpazBody = pair[0]
	var held: SpazBody = pair[1]
	var held_input: ScriptedControlSource = pair[2]
	var holder_carry := holder.get_node("Carry") as CarryComponent
	var rig := held.get_node("Ragdoll") as RagdollComponent
	_check(not held.is_knocked_out() and not rig.is_out(), "a grabbed character is not knocked out and keeps its hands")
	await _frames(30)
	_check(held.balance == 0.0 and not held.footing, "held in the air, a grabbed character has no footing and no balance")
	for i: int in 12:
		held_input.press(ControlSource.JUMP)
		held_input.press(ControlSource.RUN)
		await _frames(3)
	_check(holder_carry.held_body() != null, "mashing jump and run does not free (no such rule in the original)")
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
	held_input.press(ControlSource.PUNCH)
	await _frames(40)
	EventBus.entity_damaged.disconnect(on_damage)
	_check(_hits_on_holder == 1 and holder_health.current_health < hp_before, "the held character's punch hits the holder")
	_check(holder_carry.held_body() == null, "the hit holder drops what it holds")
	await _frames(150)
	_check(not (held.get_node("Ragdoll") as RagdollComponent).is_ragdolled(), "the freed character stands up")
	_check(holder.global_position.is_finite() and held.global_position.is_finite(), "positions stay finite")
	await _clear()


func _grab_back() -> void:
	var pair: Array = await _grabbed_pair()
	if pair.is_empty():
		return
	var holder: SpazBody = pair[0]
	var held: SpazBody = pair[1]
	var held_input: ScriptedControlSource = pair[2]
	held_input.press(ControlSource.GRAB)
	await _frames(3 + ceili(CarryComponent.PICKUP_CATCH_DELAY * 60.0) + 1)
	var holder_carry := holder.get_node("Carry") as CarryComponent
	var held_carry := held.get_node("Carry") as CarryComponent
	# The original grabs the head or the torso, whichever is nearer (spazfactory.py:168).
	_check(held_carry.held_body() in [holder.torso(), holder.head()], "the held character grabs its holder back")
	_check(holder_carry.held_body() in [held.torso(), held.head()], "both keep holding each other")
	await _frames(120)
	_check(holder.global_position.is_finite() and held.global_position.is_finite()
		and holder.torso().linear_velocity.length() < 20.0 and held.torso().linear_velocity.length() < 20.0,
		"holding each other stays stable")
	await _clear()


func _bomb_in_hand() -> void:
	var pair: Array = await _grabbed_pair()
	if pair.is_empty():
		return
	var held: SpazBody = pair[1]
	var held_input: ScriptedControlSource = pair[2]
	held_input.press(ControlSource.BOMB)
	await _frames(10)
	var held_carry := held.get_node("Carry") as CarryComponent
	_check(held_carry.held_body() is BombBase, "the held character pulls out a bomb")
	await _clear()


func _spam_and_holder_freed() -> void:
	var pair: Array = await _grabbed_pair()
	if pair.is_empty():
		return
	var holder: SpazBody = pair[0]
	var held: SpazBody = pair[1]
	var held_input: ScriptedControlSource = pair[2]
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
