class_name GameFlag
extends RigidBody3D
## A carryable flag for CTF, Keep Away and flag-based modes. Players grab and throw it like a bomb
## (CarryComponent grabbable group). Team 0 is neutral. Modes reset a flag by freeing it and
## spawning a new one at its home, as the original does.
## The pole swings and leans as in the original (flag_node.cc:432-520): a free body, 1.5 m tall and
## round at the foot, whose top is pulled back above its foot by a spring with little damping. So it
## sways when bumped, hit, thrown or carried around, and always rights itself.

const HEIGHT: float = 1.5
## Middle of the pole and its foot, from this node (the model's foot is 0.5 below it).
const MIDDLE: Vector3 = Vector3(0.0, 0.25, 0.0)
## Newtons per metre the top is away from its place above the foot, and the most it pulls.
const UPRIGHT_FORCE: float = 40.0
const UPRIGHT_FORCE_MAX: float = 40.0
const UPRIGHT_SLACK: float = 0.05
## N·m per rad/s and kg.
const SPIN_DAMPING: float = 1.0
const MAX_SPIN: float = 25.0
## Turning speed (rad/s) per m/s of push and metre off the middle, and the most one hit gives.
const KNOCK_SPIN: float = 1.6
const KNOCK_SPIN_MAX: float = 9.0
## Where it is held: 0.05 above the foot (original 0.15, flag_node.cc GetRigidBodyPickupLocations;
## lower at the PO's request), and that point
## from the carrier's torso (original: 1.08 - 0.4 up, 0.3 - 0.05 ahead; ours a little further ahead,
## clear of the plush snouts and beaks). The hands hold the base plate from its sides and underneath.
const HANDLE: Vector3 = Vector3(0.0, -0.45, 0.0)
const HOLD_AT: Vector3 = Vector3(0.0, 0.68, -0.33)
const GRIP: Vector3 = Vector3(0.0, -0.53, 0.0)
const GRIP_WIDTH: float = 0.14

@export var team: int = 0
@export var color: Color = Color(0.95, 0.95, 0.95)
## Where the flag stands when it is "at home". Set by the mode before adding it to the tree.
var home: Vector3 = Vector3.ZERO
## Seconds the flag has been away from home without a holder.
var idle_seconds: float = 0.0


func _enter_tree() -> void:
	dress()


## The model of its team: a reddish or bluish `color`, or the ivory one for a neutral flag.
func dress() -> void:
	var skin: ModelSkin = get_node_or_null(^"Model") as ModelSkin
	if skin != null:
		var lean: float = color.r - color.b
		var look: String = "flag_" + ("white" if not absf(lean) >= 0.2 else ("red" if lean > 0.0 else "blue"))
		skin.path = "res://assets/models/items/%s/%s.glb" % [look, look]


func _ready() -> void:
	CarryComponent.register_grabbable(self)


func _physics_process(_delta: float) -> void:
	if freeze or sleeping or not global_transform.is_finite():
		return
	var up: Vector3 = global_basis.y.normalized()
	var lean: Vector3 = (Vector3.UP - up) * HEIGHT
	var spin: Vector3 = angular_velocity
	if not spin.is_finite():
		angular_velocity = Vector3.ZERO
		return
	if spin.length_squared() > MAX_SPIN * MAX_SPIN:
		spin = spin.limit_length(MAX_SPIN)
		angular_velocity = spin
	var torque: Vector3 = -spin * mass * SPIN_DAMPING
	if maxf(absf(lean.x), maxf(absf(lean.y), absf(lean.z))) > UPRIGHT_SLACK:
		# The original pushes the top and pulls the foot equally: a pure turn.
		torque += (up * HEIGHT).cross((lean * UPRIGHT_FORCE).limit_length(UPRIGHT_FORCE_MAX))
	apply_torque(torque)


## A blast or punch from `from` that changed the speed by `push` also tips the pole, by how far from
## its middle it struck.
func knock(from: Vector3, push: Vector3) -> void:
	if freeze or not from.is_finite() or not push.is_finite() or not global_transform.is_finite():
		return
	var up: Vector3 = global_basis.y.normalized()
	var middle: Vector3 = global_transform * MIDDLE
	var arm: Vector3 = up * clampf((from - middle).dot(up), -HEIGHT * 0.5, HEIGHT * 0.5)
	sleeping = false
	angular_velocity += (arm.cross(push) * KNOCK_SPIN).limit_length(KNOCK_SPIN_MAX)


## The character carrying the flag, or null.
func holder() -> SpazBody:
	if not has_meta(CarryComponent.HOLDER_META):
		return null
	var ref: WeakRef = get_meta(CarryComponent.HOLDER_META) as WeakRef
	var carry: Node = ref.get_ref() as Node if ref != null else null
	if not is_instance_valid(carry) or carry.is_queued_for_deletion():
		return null
	var held: RigidBody3D = (carry as CarryComponent).held_body() if carry is CarryComponent else null
	return carry.get_parent() as SpazBody if held == self else null


func at_home(radius: float = 0.75) -> bool:
	if holder() != null or not global_position.is_finite():
		return false
	var offset: Vector3 = global_position - home
	return Vector2(offset.x, offset.z).length() <= radius and absf(offset.y) < 1.5


func live() -> bool:
	return is_instance_valid(self) and is_inside_tree() and not is_queued_for_deletion()
