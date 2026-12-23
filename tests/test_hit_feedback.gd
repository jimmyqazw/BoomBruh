extends Node3D
## HitFeedback (scripts/systems/hit_feedback.gd): the original's sweat, punch flash, damage count and life bar.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_hit_feedback.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")

var _checks: int = 0
var _failures: int = 0
var _feedback: HitFeedback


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
	_feedback = HitFeedback.new()
	add_child(_feedback)
	var attacker: SpazBody = _spawn(5, Vector3(0, 0, 1))
	var victim: SpazBody = _spawn(6, Vector3.ZERO)
	await _frames(20)
	var health: HealthComponent = victim.get_node("Health")
	health.grant_spawn_protection(0.0)
	_check(_feedback.bar_count() == 0 and _feedback.burst_count() == 0, "nothing shown before a hit")

	# A light punch (5%): sweat and flash, no damage count; the life bar appears.
	EventBus.publish_entity_hit(victim, health.max_health() * 0.05, 0.0, attacker, &"punch")
	await _frames(1)
	_check(_named("Sweat") == 1 and _named("PunchFlash") == 1, "a punch throws sweat and flashes at the fist")
	_check(_named("DamageCount") == 0, "a light punch shows no damage count")
	_check(_named("LifeBar") == 1, "the life bar appears on a health change")
	var drops: GPUParticles3D = _first("Sweat") as GPUParticles3D
	_check(drops != null and drops.amount == 1 + int(50.0 * 0.04), "sweat count follows the original (1 + damage * 0.04)")
	await _seconds(HitFeedback.FLASH_SECONDS + 0.05)
	_check(_named("PunchFlash") == 0, "the punch flash lasts about 60 ms")

	# A hard punch (40%): the count shows -40%.
	EventBus.publish_entity_hit(victim, health.max_health() * 0.4, 0.0, attacker, &"punch")
	await _frames(1)
	var count: Label3D = _first("DamageCount") as Label3D
	_check(count != null and count.text == "-40%", "a hard punch shows the damage count (%s)" % (count.text if count else "none"))
	var sweat_cap: int = 0
	for child: Node in _feedback.get_children():
		if child is GPUParticles3D:
			sweat_cap = maxi(sweat_cap, (child as GPUParticles3D).amount)
	_check(sweat_cap <= HitFeedback.SWEAT_MAX, "sweat stays within the original's 30")
	await _seconds(HitFeedback.DAMAGE_COUNT_SECONDS + 0.1)
	_check(_named("DamageCount") == 0, "the damage count is gone after 1 s")

	# The lethal punch's count is as red as any other (PO 2026-12-23).
	var fallen: SpazBody = _spawn(7, Vector3(3, 0, 0))
	await _frames(20)
	var fallen_health: HealthComponent = fallen.get_node("Health")
	fallen_health.grant_spawn_protection(0.0)
	EventBus.publish_entity_hit(fallen, fallen_health.max_health() * 2.0, 0.0, attacker, &"punch")
	await _frames(1)
	count = _first("DamageCount") as Label3D
	_check(fallen_health.is_dead and count != null and count.modulate.r > 0.9 and count.modulate.g < 0.4,
		"a lethal punch's count is red too")
	fallen.queue_free()
	await _seconds(HitFeedback.DAMAGE_COUNT_SECONDS + 0.1)

	# A blast: no punch effects, the bar shows again, and it fades 2 s after the last change.
	var bursts_before: int = _named("Sweat")
	EventBus.publish_entity_hit(victim, health.max_health() * 0.05, 0.0, null, &"bomb")
	await _frames(1)
	_check(_named("Sweat") == bursts_before and _named("PunchFlash") == 0, "non-punch damage throws no sweat or flash")
	_check(_named("LifeBar") == 1, "the life bar shows for any damage")
	await _seconds(HitFeedback.BAR_SECONDS + 0.2)
	_check(_named("LifeBar") == 0, "the life bar hides 2 s after the last change")

	_feedback.enabled = false
	EventBus.publish_entity_hit(victim, health.max_health() * 0.05, 0.0, attacker, &"punch")
	await _frames(1)
	_check(_named("Sweat") == 0 and _named("LifeBar") == 0, "disabled: nothing shown")
	victim.queue_free()
	await _frames(3)
	_check(_named("LifeBar") == 0, "a freed character leaves no bar")
	print("HIT_FEEDBACK %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _spawn(slot: int, at: Vector3) -> SpazBody:
	var actor: SpazBody = PLAYER.instantiate()
	(actor.get_node("Movement") as MovementComponent).player_slot = slot
	(actor.get_node("Movement") as MovementComponent).control = ScriptedControlSource.new()
	actor.position = at
	add_child(actor)
	return actor


func _named(prefix: String) -> int:
	var n: int = 0
	for child: Node in _feedback.get_children():
		if String(child.name).begins_with(prefix) and not child.is_queued_for_deletion():
			n += 1
	return n


func _first(prefix: String) -> Node:
	for child: Node in _feedback.get_children():
		if String(child.name).begins_with(prefix) and not child.is_queued_for_deletion():
			return child
	return null


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().process_frame


func _seconds(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
	await _frames(1)


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("PASS: %s" % label)
	else:
		_failures += 1
		print("FAIL: %s" % label)
