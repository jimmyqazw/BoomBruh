extends Node
## Global gameplay notifications. Publish through the typed methods below.
## Subscribers should validate node arguments before use, especially after await.

signal explosion_occurred(world_position: Vector3, radius: float)
signal entity_hit(entity: Node3D, damage: float, stun_amount: float)
signal entity_fell_out(entity: Node3D)
signal powerup_picked_up(entity: Node3D, powerup_id: StringName)
signal round_ended(winning_ids: Array[int])


func publish_explosion(world_position: Vector3, radius: float) -> bool:
	if not world_position.is_finite() or not is_finite(radius) or radius <= 0.0:
		return false
	explosion_occurred.emit(world_position, radius)
	return true


func publish_entity_hit(entity: Node3D, damage: float, stun_amount: float) -> bool:
	if not _can_publish_entity(entity):
		return false
	if not is_finite(damage) or not is_finite(stun_amount) or damage < 0.0 or stun_amount < 0.0:
		return false
	entity_hit.emit(entity, damage, stun_amount)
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


func _can_publish_entity(entity: Node3D) -> bool:
	return is_instance_valid(entity) and entity.is_inside_tree() and not entity.is_queued_for_deletion()
