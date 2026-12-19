extends Node3D
## Test rig for T-502a: the teddy bear as eight Jolt bodies, one per bone, with limited joints and a
## simple muscle controller. The skin follows the bodies. It proves that the model, the weights and the
## collision proxies work in the game's physics; the in-game version belongs to RagdollComponent.

enum Mode { LIMP, STAND }

const MODEL: PackedScene = preload("res://assets/models/characters/teddy_bear.glb")
const COLLIDERS: String = "res://assets/models/characters/teddy_bear_colliders.json"
const WORLD_MASK: int = 1
const RAGDOLL_LAYER: int = 1 << 3
const ORDER: Array[StringName] = [&"Body", &"Head", &"UpperArm_L", &"LowerArm_L", &"UpperArm_R", &"LowerArm_R", &"Leg_L", &"Leg_R"]
const PARENT: Dictionary[StringName, StringName] = {
	&"Head": &"Body", &"UpperArm_L": &"Body", &"LowerArm_L": &"UpperArm_L",
	&"UpperArm_R": &"Body", &"LowerArm_R": &"UpperArm_R", &"Leg_L": &"Body", &"Leg_R": &"Body",
}
const MASS_SHARE: Dictionary[StringName, float] = {
	&"Body": 0.42, &"Head": 0.16, &"UpperArm_L": 0.045, &"LowerArm_L": 0.045,
	&"UpperArm_R": 0.045, &"LowerArm_R": 0.045, &"Leg_L": 0.12, &"Leg_R": 0.12,
}
## Muscle speed in rad/s: how fast a joint pulls back to its target.
const MUSCLE: Dictionary[StringName, float] = {
	&"Head": 16.0, &"UpperArm_L": 13.0, &"LowerArm_L": 13.0, &"UpperArm_R": 13.0, &"LowerArm_R": 13.0,
	&"Leg_L": 22.0, &"Leg_R": 22.0,
}
const MAX_SPEED: float = 120.0
const MAX_SPIN: float = 24.0
## A blast pushes light limbs far harder than the torso. Parts may outrun the whole bear by this much.
const MAX_RELATIVE_SPEED: float = 14.0
const RISE_SPEED: float = 14.0

var parts: Dictionary[StringName, RigidBody3D] = {}
var joints: Dictionary[StringName, Joint3D] = {}
var skeleton: Skeleton3D
var mode: Mode = Mode.LIMP
## Target rotation of each part relative to its parent's rest, in model axes (front -Z, up +Y).
var pose: Dictionary[StringName, Quaternion] = {}
var record_error: float = 0.0
var total_mass: float = 1.0

var _model: Node3D
var _rest: Dictionary[StringName, Transform3D] = {}
var _bone: Dictionary[StringName, int] = {}
var _anchor: Dictionary[StringName, Vector3] = {}
var _points: Dictionary[StringName, PackedVector3Array] = {}
var _radius: Dictionary[StringName, float] = {}
var _blend: float = 1.0
var _wall_mask: int = WORLD_MASK


func build(mass: float) -> bool:
	total_mass = clampf(mass, 0.1, 50.0) if is_finite(mass) else 1.0
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(COLLIDERS))
	if not (data is Dictionary) or not (data as Dictionary).has("colliders"):
		return false
	_model = MODEL.instantiate() as Node3D
	add_child(_model)
	var found: Array[Node] = _model.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return false
	skeleton = found[0] as Skeleton3D
	for id: StringName in ORDER:
		var bone: int = skeleton.find_bone(String(id))
		if bone < 0:
			return false
		_bone[id] = bone
		_rest[id] = _model.transform * _skeleton_offset() * skeleton.get_bone_global_rest(bone)
		_make_part(id, ((data as Dictionary)["colliders"] as Dictionary)[String(id)] as Dictionary)
	_connect_joints()
	stand_pose()
	return true


## Arms hang down as in the reference picture: the rest pose holds them 22 degrees further out.
func stand_pose() -> void:
	for id: StringName in ORDER:
		pose[id] = Quaternion.IDENTITY
	pose[&"UpperArm_L"] = Quaternion(Vector3.BACK, deg_to_rad(22.0))
	pose[&"UpperArm_R"] = Quaternion(Vector3.BACK, deg_to_rad(-22.0))


func set_mode(next: Mode) -> void:
	if next == Mode.STAND and mode != Mode.STAND:
		_blend = 0.0
	mode = next
	for part: RigidBody3D in parts.values():
		part.can_sleep = next == Mode.LIMP      # forces do not wake a sleeping body, so a standing bear must not sleep
		part.sleeping = false


func _physics_process(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or parts.is_empty():
		return
	_limit_speeds()
	if mode == Mode.STAND:
		_blend = minf(1.0, _blend + delta / 0.35)
		_drive_muscles(delta)
		_drive_balance(delta)


func _process(_delta: float) -> void:
	sync_skin()


func sync_skin() -> void:
	if not is_instance_valid(skeleton) or not skeleton.is_inside_tree():
		return
	var to_skeleton: Transform3D = skeleton.global_transform.affine_inverse()
	for id: StringName in ORDER:
		if is_instance_valid(parts.get(id)) and parts[id].global_transform.is_finite():
			skeleton.set_bone_global_pose(_bone[id], to_skeleton * parts[id].global_transform)


# ------------------------------------------------------------------ muscles
func _drive_muscles(delta: float) -> void:
	for id: StringName in PARENT:
		var part: RigidBody3D = parts[id]
		var root: RigidBody3D = parts[PARENT[id]]
		if not is_instance_valid(part) or not is_instance_valid(root):
			continue
		var parent_turn: Basis = root.global_basis.orthonormalized() * _rest[PARENT[id]].basis.inverse()
		var want: Basis = parent_turn * Basis(pose[id]) * _rest[id].basis
		var speed: float = minf(MUSCLE[id] * lerpf(0.25, 1.0, _blend), 0.4 / delta)
		var accel: Vector3 = _turn(part.global_basis, want) * speed * speed \
			- (part.angular_velocity - root.angular_velocity) * 2.0 * speed * 0.9
		var torque: Vector3 = _inertia(part, part.to_global(_anchor[id])) * accel.limit_length(900.0)
		if not String(id).begins_with("Leg"):
			torque += _weight_relief(id) * _blend
		if torque.is_finite():
			part.apply_torque(torque)
			root.apply_torque(-torque)


## Torque that carries the weight of a limb and whatever hangs on it, so the muscles only have to move it.
func _weight_relief(id: StringName) -> Vector3:
	var pivot: Vector3 = parts[id].global_position
	var torque: Vector3 = Vector3.ZERO
	for hanging: StringName in PARENT:
		if hanging == id or PARENT[hanging] == id:
			torque += (_mass_centre(parts[hanging]) - pivot).cross(Vector3.UP * _gravity() * parts[hanging].mass)
	return torque


static func _mass_centre(part: RigidBody3D) -> Vector3:
	var state: PhysicsDirectBodyState3D = PhysicsServer3D.body_get_direct_state(part.get_rid())
	return state.transform * state.center_of_mass_local if state != null else part.global_position


## The outside help every standing active ragdoll needs: keep the torso upright and, after a fall, lift it.
func _drive_balance(delta: float) -> void:
	var body: RigidBody3D = parts[&"Body"]
	var forward: Vector3 = -(body.global_basis * _rest[&"Body"].basis.inverse()).z
	forward.y = 0.0
	if forward.length_squared() < 0.01:
		forward = (body.global_basis * _rest[&"Body"].basis.inverse()).y
		forward.y = 0.0
	if forward.length_squared() < 0.0001:
		forward = Vector3.FORWARD
	var want: Basis = Basis.looking_at(forward.normalized(), Vector3.UP) * _rest[&"Body"].basis
	var speed: float = minf(RISE_SPEED * lerpf(0.3, 1.0, _blend), 0.4 / delta)
	var accel: Vector3 = _turn(body.global_basis, want) * speed * speed - body.angular_velocity * 2.0 * speed
	# Turn the bear as one piece about its centre of mass: no net push and no strain on the joints.
	accel = accel.limit_length(400.0)
	var centre: Vector3 = Vector3.ZERO
	for part: RigidBody3D in parts.values():
		centre += _mass_centre(part) * part.mass / total_mass
	for part: RigidBody3D in parts.values():
		var at: Vector3 = _mass_centre(part)
		part.apply_torque(_inertia(part, at) * accel)
		part.apply_central_force(accel.cross(at - centre) * part.mass)
	var floor_hit: Dictionary = _floor_below(body.global_position)
	if floor_hit.is_empty():
		return
	var height: float = body.global_position.y - (floor_hit["position"] as Vector3).y
	var missing: float = _rest[&"Body"].origin.y - height
	if missing > 0.01:
		var lift: float = clampf(missing * 90.0 - body.linear_velocity.y * 12.0 + _gravity(), 0.0, 60.0)
		body.apply_central_force(Vector3.UP * lift * total_mass * 0.9 * _blend)
	# Friction alone stops a sliding plush slowly; a little foot grip keeps it in place.
	body.apply_central_force(-Vector3(body.linear_velocity.x, 0.0, body.linear_velocity.z) * total_mass * 4.0 * _blend)


## Reads the live velocity from the physics server and writes only when a limit is broken. The node's own
## property is last step's value: writing it back would erase an impulse applied earlier in this frame.
func _limit_speeds() -> void:
	var momentum: Vector3 = Vector3.ZERO
	var live: Dictionary[StringName, Vector3] = {}
	for id: StringName in ORDER:
		if not is_instance_valid(parts.get(id)):
			return
		var state: PhysicsDirectBodyState3D = PhysicsServer3D.body_get_direct_state(parts[id].get_rid())
		if state == null:
			return
		live[id] = _bound(state.linear_velocity, MAX_SPEED)
		momentum += live[id] * parts[id].mass
		if not state.angular_velocity.is_finite() or state.angular_velocity.length_squared() > MAX_SPIN * MAX_SPIN:
			parts[id].angular_velocity = _bound(state.angular_velocity, MAX_SPIN)
		if live[id] != state.linear_velocity:
			parts[id].linear_velocity = live[id]
	var whole: Vector3 = momentum / total_mass
	for id: StringName in ORDER:
		var relative: Vector3 = live[id] - whole
		if relative.length_squared() > MAX_RELATIVE_SPEED * MAX_RELATIVE_SPEED:
			parts[id].linear_velocity = whole + relative.limit_length(MAX_RELATIVE_SPEED)


# ------------------------------------------------------------------ measurements
func set_velocity(velocity: Vector3) -> void:
	for part: RigidBody3D in parts.values():
		part.sleeping = false
		part.linear_velocity = _bound(velocity, MAX_SPEED)


func is_sane() -> bool:
	for part: RigidBody3D in parts.values():
		if not part.global_transform.is_finite() or not part.linear_velocity.is_finite() or not part.angular_velocity.is_finite():
			return false
	return true


## Largest distance in metres between the two halves of any joint.
func joint_gap() -> float:
	var worst: float = 0.0
	for id: StringName in PARENT:
		var root: RigidBody3D = parts[PARENT[id]]
		var joint_in_root: Vector3 = _rest[PARENT[id]].affine_inverse() * _rest[id].origin
		worst = maxf(worst, parts[id].global_position.distance_to(root.to_global(joint_in_root)))
	return worst


func lowest_point() -> float:
	var low: float = INF
	for id: StringName in ORDER:
		for point: Vector3 in _points[id]:
			low = minf(low, parts[id].to_global(point).y - _radius[id])
	return low


func lowest_part() -> StringName:
	var low: float = INF
	var found: StringName = &""
	for id: StringName in ORDER:
		for point: Vector3 in _points[id]:
			var y: float = parts[id].to_global(point).y - _radius[id]
			if y < low:
				low = y
				found = id
	return found


func tilt_degrees() -> float:
	var up: Vector3 = (parts[&"Body"].global_basis * _rest[&"Body"].basis.inverse()).y.normalized()
	return rad_to_deg(acos(clampf(up.dot(Vector3.UP), -1.0, 1.0)))


func head_height() -> float:
	return parts[&"Head"].global_position.y


func rest_head_height() -> float:
	return _rest[&"Head"].origin.y


## Angle between a part and its target, in degrees.
func pose_error(id: StringName) -> float:
	var root: RigidBody3D = parts[PARENT[id]]
	var want: Basis = root.global_basis.orthonormalized() * _rest[PARENT[id]].basis.inverse() * Basis(pose[id]) * _rest[id].basis
	return rad_to_deg(_turn(parts[id].global_basis, want).length())


## Angle of a joint away from the rest pose, in degrees.
func bend(id: StringName) -> float:
	var root: RigidBody3D = parts[PARENT[id]]
	return rad_to_deg(_turn(parts[id].global_basis, root.global_basis.orthonormalized() * _rest[PARENT[id]].basis.inverse() * _rest[id].basis).length())


func bone_point(id: StringName, along: float) -> Vector3:
	return parts[id].to_global(Vector3.UP * along)


## Distance between a bone of the skin and its body, in metres.
func skin_error() -> float:
	var worst: float = 0.0
	for id: StringName in ORDER:
		worst = maxf(worst, (skeleton.global_transform * skeleton.get_bone_global_pose(_bone[id])).origin.distance_to(parts[id].global_position))
	return worst


func speed() -> float:
	var fastest: float = 0.0
	for part: RigidBody3D in parts.values():
		fastest = maxf(fastest, part.linear_velocity.length())
	return fastest


# ------------------------------------------------------------------ construction
func _make_part(id: StringName, entry: Dictionary) -> void:
	var local: Dictionary = entry["bone_local"] as Dictionary
	var turn: Array = local["rotation_xyzw"] as Array
	var offset: Transform3D = Transform3D(Basis(Quaternion(float(turn[0]), float(turn[1]), float(turn[2]), float(turn[3])).normalized()), _vector(local["origin"]))
	# The file states every proxy twice, relative to its bone and in model space. Both must agree.
	var model_space: Transform3D = Transform3D(_vector(entry["basis_x"]), _vector(entry["basis_y"]), _vector(entry["basis_z"]), _vector(entry["origin"]))
	record_error = maxf(record_error, (_rest[id] * offset).origin.distance_to(model_space.origin))
	record_error = maxf(record_error, ((_rest[id] * offset).basis.y - model_space.basis.y).length())
	var shape: Shape3D
	var points: PackedVector3Array = PackedVector3Array()
	var radius: float = float(entry.get("radius", 0.0))
	match String(entry["shape"]):
		"sphere":
			var sphere: SphereShape3D = SphereShape3D.new()
			sphere.radius = radius
			shape = sphere
			points.append(offset.origin)
		"capsule":
			var capsule: CapsuleShape3D = CapsuleShape3D.new()
			capsule.radius = radius
			capsule.height = float(entry["height"])
			shape = capsule
			for side: float in [-1.0, 1.0]:
				points.append(offset * Vector3(0.0, side * (capsule.height * 0.5 - radius), 0.0))
		"box":
			var box: BoxShape3D = BoxShape3D.new()
			box.size = _vector(entry["size"])
			shape = box
			for x: float in [-0.5, 0.5]:
				for y: float in [-0.5, 0.5]:
					for z: float in [-0.5, 0.5]:
						points.append(offset * (box.size * Vector3(x, y, z)))
		_:
			var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
			var corners: PackedVector3Array = PackedVector3Array()
			for corner: Variant in entry["points"] as Array:
				corners.append(_vector(corner))
				points.append(offset * _vector(corner))
			hull.points = corners
			shape = hull
	_points[id] = points
	_radius[id] = radius
	var part: RigidBody3D = RigidBody3D.new()
	part.name = String(id)
	part.mass = total_mass * MASS_SHARE[id]
	part.collision_layer = RAGDOLL_LAYER
	part.collision_mask = _wall_mask
	part.continuous_cd = true
	part.linear_damp = 0.4
	part.angular_damp = 2.0
	var grip: PhysicsMaterial = PhysicsMaterial.new()
	grip.friction = 0.9
	part.physics_material_override = grip
	var collision: CollisionShape3D = CollisionShape3D.new()
	collision.shape = shape
	collision.transform = offset
	part.add_child(collision)
	add_child(part)
	part.transform = _rest[id]
	parts[id] = part


## A cone joint measures its limits from the pose it is created in, so each limb is moved to the middle of
## its range, joined, and put back.
func _connect_joints() -> void:
	for id: StringName in PARENT:
		_anchor[id] = Vector3.ZERO
	_cone(&"Head", Vector3.UP, Basis.IDENTITY, 38.0, 60.0)
	for side: int in [-1, 1]:                                # the bear's left is -X in the game
		var label: String = "L" if side < 0 else "R"
		var middle: Vector3 = Vector3(side * cos(deg_to_rad(35.0)), 0.0, -sin(deg_to_rad(35.0)))
		var arm: StringName = StringName("UpperArm_" + label)
		var along: Vector3 = _rest[arm].basis.y.normalized()
		_cone(arm, middle, Basis(Quaternion(along, middle)), 82.0, 50.0)
		_cone(StringName("Leg_" + label), Vector3.DOWN, Basis.IDENTITY, 42.0, 20.0)
		_elbow(StringName("LowerArm_" + label))


func _cone(id: StringName, axis: Vector3, turn: Basis, swing: float, twist: float) -> void:
	var joint: ConeTwistJoint3D = ConeTwistJoint3D.new()
	add_child(joint)
	var other: Vector3 = Vector3.FORWARD if absf(axis.dot(Vector3.FORWARD)) < 0.9 else Vector3.UP
	var z: Vector3 = axis.cross(other).normalized()
	joint.transform = Transform3D(Basis(axis, z.cross(axis), z), _rest[id].origin)
	joint.set_param(ConeTwistJoint3D.PARAM_SWING_SPAN, deg_to_rad(swing))
	joint.set_param(ConeTwistJoint3D.PARAM_TWIST_SPAN, deg_to_rad(twist))
	parts[id].transform = Transform3D(turn * _rest[id].basis, _rest[id].origin)
	joint.node_a = joint.get_path_to(parts[PARENT[id]])
	joint.node_b = joint.get_path_to(parts[id])
	parts[id].transform = _rest[id]
	joints[id] = joint


func _elbow(id: StringName) -> void:
	var joint: HingeJoint3D = HingeJoint3D.new()
	add_child(joint)
	# The bone's X is the hinge on both arms; a hinge joint turns about its own Z.
	var x: Vector3 = _rest[id].basis.x.normalized()
	var y: Vector3 = _rest[id].basis.y.normalized()
	joint.transform = Transform3D(Basis(y, x.cross(y), x), _rest[id].origin)
	joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
	joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, deg_to_rad(-130.0))
	joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(5.0))
	joint.node_a = joint.get_path_to(parts[PARENT[id]])
	joint.node_b = joint.get_path_to(parts[id])
	joints[id] = joint


func _skeleton_offset() -> Transform3D:
	return _model.global_transform.affine_inverse() * skeleton.global_transform


func _floor_below(at: Vector3) -> Dictionary:
	if not at.is_finite():
		return {}
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.1, at + Vector3.DOWN * 0.45, WORLD_MASK)
	return get_world_3d().direct_space_state.intersect_ray(ray)


func _inertia(part: RigidBody3D, pivot: Vector3) -> Basis:
	var state: PhysicsDirectBodyState3D = PhysicsServer3D.body_get_direct_state(part.get_rid())
	if state == null or absf(state.inverse_inertia_tensor.determinant()) < 1.0e-9:
		return Basis.IDENTITY * 0.001
	var own: Basis = state.inverse_inertia_tensor.inverse()
	var r: Vector3 = state.transform * state.center_of_mass_local - pivot
	var m: float = part.mass
	var r2: float = r.length_squared()
	return Basis(own.x + (Vector3(r2, 0, 0) - r * r.x) * m, own.y + (Vector3(0, r2, 0) - r * r.y) * m, own.z + (Vector3(0, 0, r2) - r * r.z) * m)


## Shortest rotation from one basis to another as a rotation vector.
static func _turn(from: Basis, to: Basis) -> Vector3:
	if not from.is_finite() or not to.is_finite():
		return Vector3.ZERO
	var q: Quaternion = (to.orthonormalized() * from.orthonormalized().inverse()).get_rotation_quaternion()
	if q.w < 0.0:
		q = -q
	var v: Vector3 = Vector3(q.x, q.y, q.z)
	var s: float = v.length()
	return v * 2.0 if s < 1.0e-5 else v / s * 2.0 * atan2(s, q.w)


func _gravity() -> float:
	return clampf(-parts[&"Body"].get_gravity().y, 0.0, 60.0)


static func _bound(value: Vector3, limit: float) -> Vector3:
	return value.limit_length(limit) if value.is_finite() else Vector3.ZERO


static func _vector(value: Variant) -> Vector3:
	var a: Array = value as Array
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a != null and a.size() == 3 else Vector3.ZERO
