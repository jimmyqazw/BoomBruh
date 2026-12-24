extends Node
## Global gameplay notifications. Publish through the typed methods below.
## Subscribers should validate node arguments before use, especially after await.

signal goal_entered(defending_team: int, ball: Node3D)
signal explosion_occurred(world_position: Vector3, radius: float)
signal entity_hit(entity: Node3D, damage: float, stun_amount: float)
signal entity_fell_out(entity: Node3D)
signal powerup_picked_up(entity: Node3D, powerup_id: StringName)
signal round_ended(winning_ids: Array[int])
## Same hit as entity_hit, with who caused it (null for the world) and the weapon id
## (`punch`, a WeaponResource.weapon_id, `curse` …). Emitted right after entity_hit.
signal entity_damaged(entity: Node3D, damage: float, stun_amount: float, source: Node3D, weapon_id: StringName)
signal character_spawned(character: Node3D, seat: int)
## `killer` is the last character that damaged it, or null.
signal character_died(character: Node3D, killer: Node3D)
signal punch_thrown(attacker: Node3D)
## `holder` picked the character up, or let it go or threw it: a fall soon after is their doing.
signal character_handled(character: Node3D, holder: Node3D)
signal character_jumped(character: Node3D)
## Vertical speed at touchdown in m/s, always >= 0.
signal character_landed(character: Node3D, impact_speed: float)
signal body_thrown(thrower: Node3D, body: Node3D, velocity: Vector3)
signal entity_frozen(entity: Node3D, seconds: float)
signal entity_shattered(entity: Node3D)
## `id` is a seat or team id of the active mode.
signal score_changed(id: int, score: int)
signal round_started(round_number: int)
signal time_remaining_changed(seconds: float)

const MAX_REPORTED_SPEED: float = 1000.0

## Valid only while entity_hit is being emitted: the cause of that hit, for subscribers that
## predate entity_damaged (HealthComponent uses it to credit kills).
var hit_source: Node3D
var hit_weapon_id: StringName = &""
## Instance id of the character that caused the hit being published (entity_hit and entity_damaged), known even when that
## body is gone, like a dead bomber's; 0 for the world.
var hit_source_id: int = 0
## Valid only while explosion_occurred is being emitted: `freeze` for an ice bomb, empty for a plain blast.
var explosion_effect: StringName = &""


## `effect` is what the blast does besides hurting (WeaponResource.status_effect), like `freeze`.
func publish_explosion(world_position: Vector3, radius: float, effect: StringName = &"") -> bool:
	if not world_position.is_finite() or not is_finite(radius) or radius <= 0.0:
		return false
	var outer_effect: StringName = explosion_effect
	explosion_effect = effect
	explosion_occurred.emit(world_position, radius)
	explosion_effect = outer_effect
	return true


func publish_entity_hit(entity: Node3D, damage: float, stun_amount: float,
		source: Node3D = null, weapon_id: StringName = &"", source_id: int = 0) -> bool:
	if not _can_publish_entity(entity):
		return false
	if not is_finite(damage) or not is_finite(stun_amount) or damage < 0.0 or stun_amount < 0.0:
		return false
	var cause: Node3D = source if _can_publish_entity(source) else null
	var outer_source: Node3D = hit_source
	var outer_weapon: StringName = hit_weapon_id
	var outer_id: int = hit_source_id
	hit_source = cause
	hit_weapon_id = weapon_id
	hit_source_id = cause.get_instance_id() if cause != null else source_id
	entity_hit.emit(entity, damage, stun_amount)
	hit_source = outer_source if is_instance_valid(outer_source) else null
	hit_weapon_id = outer_weapon
	if _can_publish_entity(entity):
		entity_damaged.emit(entity, damage, stun_amount, cause, weapon_id)
	hit_source_id = outer_id
	return true


func publish_character_spawned(character: Node3D, seat: int) -> bool:
	if not _can_publish_entity(character) or seat < 0:
		return false
	character_spawned.emit(character, seat)
	return true


func publish_character_died(character: Node3D, killer: Node3D = null) -> bool:
	if not is_instance_valid(character):
		return false
	character_died.emit(character, killer if _can_publish_entity(killer) and killer != character else null)
	return true


func publish_punch(attacker: Node3D) -> bool:
	return _emit_entity(punch_thrown, attacker)


func publish_jump(character: Node3D) -> bool:
	return _emit_entity(character_jumped, character)


func publish_landing(character: Node3D, impact_speed: float) -> bool:
	if not _can_publish_entity(character) or not is_finite(impact_speed):
		return false
	character_landed.emit(character, clampf(absf(impact_speed), 0.0, MAX_REPORTED_SPEED))
	return true


func publish_throw(thrower: Node3D, body: Node3D, velocity: Vector3) -> bool:
	if not _can_publish_entity(thrower) or not _can_publish_entity(body) or not velocity.is_finite():
		return false
	body_thrown.emit(thrower, body, velocity.limit_length(MAX_REPORTED_SPEED))
	return true


func publish_frozen(entity: Node3D, seconds: float) -> bool:
	if not _can_publish_entity(entity) or not is_finite(seconds) or seconds <= 0.0:
		return false
	entity_frozen.emit(entity, seconds)
	return true


func publish_shattered(entity: Node3D) -> bool:
	if not is_instance_valid(entity):
		return false
	entity_shattered.emit(entity)
	return true


func publish_goal_entry(defending_team: int, ball: Node3D) -> bool:
	if defending_team not in [1, 2] or not _can_publish_entity(ball):
		return false
	goal_entered.emit(defending_team, ball)
	return true


func publish_score(id: int, score: int) -> bool:
	if id < 0:
		return false
	score_changed.emit(id, score)
	return true


func publish_round_start(round_number: int) -> bool:
	if round_number < 1:
		return false
	round_started.emit(round_number)
	return true


func publish_time_remaining(seconds: float) -> bool:
	if not is_finite(seconds):
		return false
	time_remaining_changed.emit(maxf(0.0, seconds))
	return true


func publish_entity_fell_out(entity: Node3D) -> bool:
	if not _can_publish_entity(entity):
		return false
	entity_fell_out.emit(entity)
	return true


func publish_powerup_pickup(entity: Node3D, powerup_id: StringName) -> bool:
	if not _can_publish_entity(entity) or powerup_id.is_empty():
		return false
	powerup_picked_up.emit(entity, powerup_id)
	return true


## IDs identify the winning players or teams for the active mode. Empty means a draw.
func publish_round_end(winning_ids: Array[int]) -> bool:
	for winner_id: int in winning_ids:
		if winner_id < 0:
			return false
	var snapshot: Array[int] = winning_ids.duplicate()
	snapshot.make_read_only()
	round_ended.emit(snapshot)
	return true


func _emit_entity(event: Signal, entity: Node3D) -> bool:
	if not _can_publish_entity(entity):
		return false
	event.emit(entity)
	return true


func _can_publish_entity(entity: Node3D) -> bool:
	return is_instance_valid(entity) and entity.is_inside_tree() and not entity.is_queued_for_deletion()
