class_name BombSticky
extends BombBase
## Sticky bomb: sticks to the first surface or body it touches and rides along with it.
## The fuse keeps running. The original holder is ignored for 0.25 s after release.

const SELF_STICK_DELAY: float = 0.25

var _stuck_to: Node3D
var _offset: Transform3D
var _holder: Node3D
var _since_release: float = 0.0
var _excepted: PhysicsBody3D
var _stuck_static: bool = false


func _ready() -> void:
	super._ready()
	body_entered.connect(_on_sticky_contact)


func is_stuck() -> bool:
	return is_instance_valid(_stuck_to) or _stuck_static


func stuck_target() -> Node3D:
	return _stuck_to if is_instance_valid(_stuck_to) else null


func _physics_process(delta: float) -> void:
	if has_meta(&"bombgame_carry_owner"):
		var owner_ref: WeakRef = get_meta(&"bombgame_carry_owner") as WeakRef
		var carrier: Node = owner_ref.get_ref() as Node if is_instance_valid(owner_ref) else null
		_holder = carrier.get_parent() as Node3D if is_instance_valid(carrier) else null
		_since_release = 0.0
		if is_instance_valid(_stuck_to) or _stuck_static:
			_unstick(false)
	elif is_finite(delta) and delta > 0.0:
		_since_release = minf(_since_release + delta, 60.0)
		# Dropped after being pulled off a surface: the carrier restored the stuck (frozen) state.
		if freeze and not is_stuck() and _since_release <= delta + 0.0001:
			freeze = false
	if is_instance_valid(_stuck_to):
		if not _stuck_to.is_inside_tree() or not _stuck_to.global_transform.is_finite():
			_unstick(true)
		else:
			global_transform = _stuck_to.global_transform * _offset
	elif _stuck_to != null:
		_unstick(true)
	super._physics_process(delta)


func _on_sticky_contact(body: Node) -> void:
	if _exploded or has_meta(&"bombgame_carry_owner") or is_instance_valid(_stuck_to) or _stuck_static:
		return
	if not is_instance_valid(body) or not body.is_inside_tree() or not (body is Node3D):
		return
	if (body == _holder or (_holder != null and SpazBody.of(body) == _holder)) and _since_release < SELF_STICK_DELAY:
		return
	if body is StaticBody3D and not body is AnimatableBody3D:
		_stuck_static = true
		_stick_in_place()
		return
	var target: Node3D = body
	_stuck_to = target
	_offset = target.global_transform.affine_inverse() * global_transform
	if body is PhysicsBody3D:
		_excepted = body
		add_collision_exception_with(_excepted)
	target.tree_exiting.connect(_on_target_exiting, CONNECT_ONE_SHOT)
	_stick_in_place()


func _stick_in_place() -> void:
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	set_deferred(&"freeze", true)


func _on_target_exiting() -> void:
	_unstick(true)


func _unstick(release_body: bool) -> void:
	if is_instance_valid(_stuck_to) and _stuck_to.tree_exiting.is_connected(_on_target_exiting):
		_stuck_to.tree_exiting.disconnect(_on_target_exiting)
	if is_instance_valid(_excepted):
		remove_collision_exception_with(_excepted)
	_excepted = null
	_stuck_to = null
	_stuck_static = false
	if release_body and is_inside_tree() and not has_meta(&"bombgame_carry_owner"):
		set_deferred(&"freeze", false)
