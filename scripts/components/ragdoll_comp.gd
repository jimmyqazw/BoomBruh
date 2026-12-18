class_name RagdollComponent
extends Node3D
## Switches the standing controller to an articulated Jolt rig and drives it upright.

signal recovered

const WORLD_MASK: int = 1
const RAGDOLL_LAYER: int = 1 << 3
const CHARACTER_LAYER: int = 1 << 2
const MAX_SPEED: float = WeaponResource.MAX_IMPULSE
const MAX_ANGULAR_SPEED: float = 24.0
const MAX_STEP_SECONDS: float = 0.05
## Fixed get-up time after the knockdown ends; it is counted inside the knockdown time.
const RISE_SECONDS: float = 0.15
## Air drag on the rig (the original ragdoll loses speed in flight).
const PART_LINEAR_DAMP: float = 1.0
const FLOOR_CLEARANCE: float = 0.025

@onready var _actor: CharacterBody3D = get_parent() as CharacterBody3D
@onready var _movement: MovementComponent = get_node_or_null("../Movement") as MovementComponent
@onready var _collision: CollisionShape3D = get_node_or_null("../Collision") as CollisionShape3D
@onready var _standing_visuals: Node3D = get_node_or_null("../Visuals") as Node3D

var _parts: Array[RigidBody3D] = []
var _rest_positions: Array[Vector3] = []
var _joints: Array[PinJoint3D] = []
var _pelvis: RigidBody3D
var _capsule: CapsuleShape3D
var _proxy: SphereShape3D
var _material: StandardMaterial3D
var _standing_mask: int
var _recovery_seconds: float
var _remaining: float
var _rise: float
var _yaw: float
var _down: bool = false
var _active: bool = false
var _dead: bool = false
var _carried: bool = false
var _movement_physics: bool
var _movement_input: bool


func _ready() -> void:
	hide()
	set_physics_process(false)


func configure(config: CharacterConfig) -> void:
	if not _parts.is_empty() or not _usable(_actor) or not _usable(_collision) \
			or not _usable(_standing_visuals) or not is_instance_valid(config) or not config.is_valid():
		return
	_capsule = _collision.shape as CapsuleShape3D
	if not is_instance_valid(_capsule):
		return
	_standing_mask = _actor.collision_mask
	_recovery_seconds = config.ragdoll_recovery_seconds
	_proxy = SphereShape3D.new()
	_proxy.radius = _capsule.radius * 0.4
	_build_rig(clampf(config.mass, 0.1, 50.0))


func is_ragdolled() -> bool:
	return _down


func is_recovering() -> bool:
	return _down and not _dead and _rise > 0.0


## Returns the dynamic body while down for interactions such as grabbing.
func get_physics_body() -> RigidBody3D:
	return _pelvis if _active and _usable(_pelvis) else null


## The carrier controls the torso while the other joints remain simulated.
func set_carried(carried: bool) -> bool:
	if carried and (_dead or not _active or not _usable(_pelvis)):
		return false
	_carried = carried
	_rise = 0.0
	return true


func is_carried() -> bool:
	return _carried and _down


## Down and still out cold (a held character cannot struggle yet).
func is_knocked_out() -> bool:
	return _down and (_dead or _remaining > 0.0)


## seconds < 0 uses the configured recovery time. Repeated calls keep the longer time.
func knock_down(seconds: float = -1.0) -> void:
	var duration: float = seconds if is_finite(seconds) and seconds >= 0.0 else _recovery_seconds
	duration = minf(duration, 60.0)
	if _down:
		if not _dead:
			_remaining = maxf(_remaining, duration - RISE_SECONDS)
		return
	if not _usable(_actor) or not _usable(_pelvis):
		return
	_down = true
	_remaining = maxf(0.0, duration - RISE_SECONDS)
	if _usable(_movement):
		_movement_physics = _movement.is_physics_processing()
		_movement_input = _movement.is_processing_input()
		_movement.set_physics_process(false)
		_movement.set_process_input(false)
	set_physics_process(true)


## Switch to the rig in this step (for grabbing a character that was standing).
func activate_now() -> bool:
	if not _down or not _usable(_pelvis):
		return false
	if not _active:
		_activate()
	return _active


## Frozen characters break apart: joints release and the parts scatter (ice shatter).
func shatter(speed: float = 6.0) -> void:
	prevent_recovery()
	if not activate_now():
		return
	for joint: PinJoint3D in _joints:
		if _usable(joint):
			joint.node_a = NodePath()
			joint.node_b = NodePath()
	var center: Vector3 = _pelvis.global_position
	var strength: float = clampf(speed, 0.0, MAX_SPEED) if is_finite(speed) else 0.0
	for part: RigidBody3D in _parts:
		if not _usable(part):
			continue
		var outward: Vector3 = part.global_position - center
		outward.y = maxf(outward.y, 0.0) + 0.6
		part.sleeping = false
		part.linear_velocity = _bound(part.linear_velocity + outward.normalized() * strength, MAX_SPEED)


## Gives the whole rig one velocity, e.g. when a carried character is thrown.
func set_rig_velocity(velocity: Vector3) -> void:
	var bounded: Vector3 = _bound(velocity, MAX_SPEED)
	for part: RigidBody3D in _parts:
		if _usable(part) and not part.freeze:
			part.sleeping = false
			part.linear_velocity = bounded


func interrupt_recovery(stun_fraction: float) -> void:
	if not _down or _dead or not is_finite(stun_fraction) or stun_fraction <= 0.0:
		return
	var extension: float = _recovery_seconds * maxf(0.25 if _rise > 0.0 else 0.0, minf(1.0, stun_fraction))
	_remaining = maxf(_remaining, extension)
	_rise = 0.0


func prevent_recovery() -> void:
	_dead = true
	_rise = 0.0
	knock_down()


func _physics_process(delta: float) -> void:
	if not _usable(_actor) or not _usable(_collision) or not _usable(_standing_visuals) or not _usable(_pelvis):
		set_physics_process(false)
		return
	if not is_finite(delta) or delta <= 0.0:
		return
	var step: float = minf(delta, MAX_STEP_SECONDS)
	if not _active:
		_activate()
	elif _actor.velocity != Vector3.ZERO:
		# The root still receives combat velocity through its small Layer 3 proxy.
		_pelvis.linear_velocity = _bound(_pelvis.linear_velocity + _bound(_actor.velocity, MAX_SPEED), MAX_SPEED)
		_pelvis.sleeping = false
		_actor.velocity = Vector3.ZERO

	if _pelvis.global_position.is_finite():
		_actor.global_position = _pelvis.global_position
	if _dead:
		_actor.collision_layer = 0
	for part: RigidBody3D in _parts:
		if _usable(part):
			var linear: Vector3 = _bound(part.linear_velocity, MAX_SPEED)
			var angular: Vector3 = _bound(part.angular_velocity, MAX_ANGULAR_SPEED)
			if part.linear_velocity != linear:
				part.linear_velocity = linear
			if part.angular_velocity != angular:
				part.angular_velocity = angular
	if _dead or not _pelvis.global_position.is_finite():
		return
	if _carried:
		# The knockout still runs out in the air, so a held character wakes up and can struggle.
		_remaining = maxf(0.0, _remaining - step)
		return

	var foot: Dictionary = _find_floor()
	_remaining = maxf(0.0, _remaining - step * (0.5 if foot.is_empty() else 1.0))
	if _remaining > 0.0 or foot.is_empty():
		_rise = 0.0
		return
	var surface: Vector3 = foot["position"]
	var up: Vector3 = foot["normal"]
	var slope: float = up.dot(Vector3.UP)
	if slope < maxf(0.01, cos(_actor.floor_max_angle)):
		_rise = 0.0
		return
	var clearance: float = _capsule.height * 0.5 + FLOOR_CLEARANCE + _capsule.radius * (1.0 / slope - 1.0)
	var center: Vector3 = surface + Vector3.UP * clearance
	if not _has_clearance(center):
		_rise = 0.0
		return

	_rise = minf(_rise + step, RISE_SECONDS)
	var strength: float = smoothstep(0.0, RISE_SECONDS, _rise)
	_drive_upright(center, strength)
	# The original stands up as soon as its knockout counter ends, so the get-up is time-boxed.
	if _rise >= RISE_SECONDS:
		_stand(center)


func _activate() -> void:
	_active = true
	_yaw = _actor.global_rotation.y
	top_level = true
	var heading: Basis = Basis(Vector3.UP, _yaw)
	var fall_pose: Basis = heading * Basis(Vector3.RIGHT, -0.20)
	global_transform = Transform3D(fall_pose, _actor.global_position)
	var inherited: Vector3 = _bound(_actor.velocity, MAX_SPEED)
	_actor.velocity = Vector3.ZERO
	_actor.collision_mask = 0
	_collision.shape = _proxy
	_standing_visuals.hide()

	for index: int in _parts.size():
		var part: RigidBody3D = _parts[index]
		if not _usable(part):
			continue
		part.position = _rest_positions[index]
		part.rotation = Vector3.ZERO
		part.collision_layer = RAGDOLL_LAYER
		part.freeze = false
		part.sleeping = false
		part.linear_velocity = inherited
		part.angular_velocity = Vector3.ZERO
	for index: int in _joints.size():
		var joint: PinJoint3D = _joints[index]
		var limb: RigidBody3D = _parts[index + 1]
		if _usable(joint) and _usable(limb):
			joint.node_a = joint.get_path_to(_pelvis)
			joint.node_b = joint.get_path_to(limb)
	# Break the resting balance even when the knockdown arrives without momentum.
	_pelvis.angular_velocity = heading.x * -3.0
	show()


func _stand(center: Vector3) -> void:
	var velocity: Vector3 = _bound(_pelvis.linear_velocity, MAX_SPEED)
	for joint: PinJoint3D in _joints:
		if _usable(joint):
			joint.node_a = NodePath()
			joint.node_b = NodePath()
	for part: RigidBody3D in _parts:
		if _usable(part):
			part.freeze = true
			part.collision_layer = 0
	hide()
	_actor.global_position = center
	_actor.global_rotation = Vector3(0.0, _yaw, 0.0)
	_actor.velocity = Vector3(velocity.x, maxf(0.0, velocity.y), velocity.z)
	_actor.collision_mask = _standing_mask
	_collision.shape = _capsule
	_standing_visuals.show()
	if _usable(_movement):
		_movement.set_physics_process(_movement_physics)
		_movement.set_process_input(_movement_input)
	_active = false
	_down = false
	_rise = 0.0
	set_physics_process(false)
	recovered.emit()


func _find_floor() -> Dictionary:
	var at: Vector3 = _pelvis.global_position
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		at + Vector3.UP * _capsule.radius, at - Vector3.UP * (_capsule.height * 0.42), WORLD_MASK
	)
	return get_world_3d().direct_space_state.intersect_ray(ray)


func _has_clearance(center: Vector3) -> bool:
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = _capsule
	query.transform = Transform3D(Basis.IDENTITY, center)
	# Characters are no wall here: two bodies knocked into one heap, or one standing beside the
	# other, would otherwise keep each other down. MovementComponent eases the overlap apart.
	query.collision_mask = (_standing_mask | WORLD_MASK) & ~CHARACTER_LAYER
	query.exclude = [_actor.get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _drive_upright(center: Vector3, strength: float) -> void:
	var target: Basis = Basis(Vector3.UP, _yaw)
	var climb: float = clampf((center.y - _pelvis.global_position.y) * 65.0 \
		- _pelvis.linear_velocity.y * 11.0 + _gravity_strength(), -60.0, 60.0)
	_pelvis.apply_central_force(Vector3.UP * climb * _pelvis.mass * strength)
	for part: RigidBody3D in _parts:
		if not _usable(part) or not part.global_basis.is_finite():
			continue
		var correction: Quaternion = (target * part.global_basis.orthonormalized().transposed()).get_rotation_quaternion()
		var vector: Vector3 = Vector3(correction.x, correction.y, correction.z)
		if correction.w < 0.0:
			vector = -vector
		var torque: Vector3 = _bound(vector * 22.0 - part.angular_velocity * 2.4, 24.0)
		part.apply_torque(torque * part.mass * strength)


func _build_rig(mass: float) -> void:
	_material = StandardMaterial3D.new()
	_material.albedo_color = Color(0.48, 0.61, 0.73)
	var height: float = _capsule.height
	var width: float = _capsule.radius
	_pelvis = _make_part(&"Torso", Vector3(0.0, height * 0.04, 0.0), width * 0.62, height * 0.49, mass * 0.42)
	_make_limb(&"Head", Vector3(0.0, height * 0.36, 0.0), height * 0.24, width * 0.55, height * 0.24, mass * 0.14)
	for side: int in [-1, 1]:
		var label: String = "Left" if side < 0 else "Right"
		_make_limb(StringName(label + "Arm"), Vector3(side * width * 0.85, height * 0.03, 0.0),
			height * 0.14, width * 0.27, height * 0.31, mass * 0.08)
		_make_limb(StringName(label + "Leg"), Vector3(side * width * 0.36, -height * 0.31, 0.0),
			-height * 0.18, width * 0.36, height * 0.35, mass * 0.14)


func _make_limb(part_name: StringName, at: Vector3, anchor_y: float, radius: float, height: float, mass: float) -> void:
	_make_part(part_name, at, radius, height, mass)
	var joint: PinJoint3D = PinJoint3D.new()
	joint.position = Vector3(at.x, anchor_y, at.z)
	add_child(joint)
	_joints.append(joint)


func _make_part(part_name: StringName, at: Vector3, radius: float, height: float, mass: float) -> RigidBody3D:
	var part: RigidBody3D = RigidBody3D.new()
	part.name = part_name
	part.position = at
	part.mass = mass
	part.collision_layer = 0
	part.collision_mask = WORLD_MASK
	part.freeze = true
	part.continuous_cd = true
	part.angular_damp = 3.0
	part.linear_damp = PART_LINEAR_DAMP
	var shape: CapsuleShape3D = CapsuleShape3D.new()
	shape.radius = radius
	shape.height = maxf(height, radius * 2.0)
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = shape
	part.add_child(collision)
	var mesh: CapsuleMesh = CapsuleMesh.new()
	mesh.radius = shape.radius
	mesh.height = shape.height
	mesh.radial_segments = 8
	mesh.rings = 3
	mesh.material = _material
	var visuals: MeshInstance3D = MeshInstance3D.new()
	visuals.mesh = mesh
	part.add_child(visuals)
	add_child(part)
	_parts.append(part)
	_rest_positions.append(at)
	return part


func _bound(value: Vector3, limit: float) -> Vector3:
	if not value.is_finite():
		return Vector3.ZERO
	var axes: Vector3 = Vector3.ONE * limit
	return value.clamp(-axes, axes).limit_length(limit)


func _usable(node: Node) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()


func _gravity_strength() -> float:
	var gravity: float = -_pelvis.get_gravity().y if _usable(_pelvis) else 9.8
	return clampf(gravity, 0.0, 60.0) if is_finite(gravity) else 9.8
