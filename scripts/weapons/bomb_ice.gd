class_name BombIce
extends BombBase
## Ice bomb: half-strength blast (original M 1000 vs 2000), radius 2.4, then freezes everyone it hit.
## Shields and spawn protection refuse the freeze; the blast reaches the shield first, so an ice blast
## that breaks a shield can still freeze (StatusComponent decides).


func _apply_blast(target: Node3D, origin: Vector3, data: WeaponResource) -> void:
	super._apply_blast(target, origin, data)
	if data.status_effect != &"freeze" or not is_instance_valid(target) or not target.is_inside_tree():
		return
	if origin.distance_to(target.global_position) >= data.explosion_radius:
		return
	var actor: Node = actor_of(target)
	var status: StatusComponent = actor.get_node_or_null("Status") as StatusComponent if is_instance_valid(actor) else null
	if is_instance_valid(status) and status.is_inside_tree():
		status.freeze()


## The character that owns a blast target (its root or one of its ragdoll parts).
static func actor_of(target: Node) -> Node:
	if target is CharacterBody3D:
		return target
	var rig: RagdollComponent = target.get_parent() as RagdollComponent if is_instance_valid(target) else null
	return rig.get_parent() if is_instance_valid(rig) else null
