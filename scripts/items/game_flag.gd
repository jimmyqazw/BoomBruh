class_name GameFlag
extends RigidBody3D
## A carryable flag for CTF, Keep Away and flag-based modes. Players grab and throw it like a bomb
## (CarryComponent grabbable group). Team 0 is neutral. Modes reset a flag by freeing it and
## spawning a new one at its home, as the original does.

@export var team: int = 0
@export var color: Color = Color(0.95, 0.95, 0.95)
## Where the flag stands when it is "at home". Set by the mode before adding it to the tree.
var home: Vector3 = Vector3.ZERO
## Seconds the flag has been away from home without a holder.
var idle_seconds: float = 0.0


func _ready() -> void:
	CarryComponent.register_grabbable(self)
	var cloth: MeshInstance3D = get_node_or_null("Cloth") as MeshInstance3D
	if cloth != null:
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.albedo_color = color
		cloth.material_override = material


## The character carrying the flag, or null.
func holder() -> CharacterBody3D:
	if not has_meta(CarryComponent.HOLDER_META):
		return null
	var ref: WeakRef = get_meta(CarryComponent.HOLDER_META) as WeakRef
	var carry: Node = ref.get_ref() as Node if ref != null else null
	if not is_instance_valid(carry) or carry.is_queued_for_deletion():
		return null
	var held: RigidBody3D = (carry as CarryComponent).held_body() if carry is CarryComponent else null
	return carry.get_parent() as CharacterBody3D if held == self else null


func at_home(radius: float = 0.75) -> bool:
	if holder() != null or not global_position.is_finite():
		return false
	var offset: Vector3 = global_position - home
	return Vector2(offset.x, offset.z).length() <= radius and absf(offset.y) < 1.5


func live() -> bool:
	return is_instance_valid(self) and is_inside_tree() and not is_queued_for_deletion()
