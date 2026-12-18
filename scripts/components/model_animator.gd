class_name ModelAnimator
extends Node
## Procedural animation for the 9-bone character models (Torso, Torso_Spine, Torso_Chest, Head,
## Head_Top, Hand_L/R as one arm bone turning at the shoulder, Foot_L/R). Ported from the floppy
## prototype (tools/prototype/floppy, README "目前的動作設計"): walk and run are two gaits blended by
## speed, the punch is body driven with alternating arms, and head and arms hang on springs so the
## body reads soft. It only poses bones: movement, hits and timing stay with the components, and
## the state is read from them (body velocity and floor, PunchComponent, CarryComponent).
## Child of the model; `body` is the CharacterBody3D, `skeleton` the model's Skeleton3D.

const FEEL: FeelConfig = preload("res://config/feel_config.tres")
## Body centre height above the feet (half the 1.18 m standing height).
const FEET_Y_OFFSET: float = 0.59
const L: int = 0
const R: int = 1

@export var body: CharacterBody3D
@export var skeleton: Skeleton3D
## Spring stiffness (1/s²) of the head and the arms; lower is floppier.
@export_range(10.0, 2000.0) var head_stiffness: float = 140.0
@export_range(10.0, 2000.0) var arm_stiffness: float = 90.0
## Damping ratio of those springs (1 = no bounce).
@export_range(0.05, 1.5) var damping_ratio: float = 0.38
## How far braking and turning throw the head and arms (s²/m).
@export_range(0.0, 0.2) var inertia: float = 0.035
## Punch size: body turn, lunge and lean (1 = the prototype's punch; PO asked for more power).
@export_range(0.5, 2.0) var punch_power: float = 1.4
## On a landed punch the attacker's arm holds the extended pose this long (s).
@export_range(0.0, 0.2) var punch_hold_seconds: float = 0.07
## How hard a hit throws the victim's body back (rad/s per 60 damage).
@export_range(0.0, 20.0) var flinch_strength: float = 9.0

var _bones: Dictionary[StringName, int] = {}
var _ok: bool = false
var _punch: PunchComponent
var _ragdoll: RagdollComponent
## Ragdoll parts by name, and where they sit (ragdoll-local) at the moment it starts.
var _parts: Dictionary[StringName, RigidBody3D] = {}
var _part_rest: Dictionary[StringName, Vector3] = {}
## The model's place under the body when standing.
var _model_rest: Transform3D = Transform3D.IDENTITY
var _was_ragdoll: bool = false
var _carry: CarryComponent
var _phase: float = 0.0
var _g_twist: float = 0.0
var _g_roll: float = 0.0
var _g_bob: float = 0.0
var _g_arm: float = 0.0
var _g_sway: float = 0.0
var _gw: float = 0.0
var _gr: float = 0.0
var _move_dir: Vector3 = Vector3.FORWARD
var _punch_age: float = -1.0
var _punch_side: float = 1.0
var _was_punching: bool = false
var _carry_env: float = 0.0
var _throw_age: float = -1.0
var _held: bool = false
var _air_env: float = 0.0
var _was_air: bool = false
var _land_dip: float = 0.0
var _land_vel: float = 0.0
var _prev_vel: Vector3 = Vector3.ZERO
var _lean: float = 0.0
## Spring state: head tilt (x pitch, z roll) and each arm's direction in chest space.
var _head: Vector2 = Vector2.ZERO
var _head_v: Vector2 = Vector2.ZERO
var _arm_dir: Array[Vector3] = [Vector3.DOWN, Vector3.DOWN]
var _arm_v: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _arm_rest: Array[Vector3] = [Vector3.DOWN, Vector3.DOWN]
## Landed-punch hold, and the hit flinch spring (x pitch back, y roll).
var _hold: float = 0.0
var _flinch: Vector2 = Vector2.ZERO
var _flinch_v: Vector2 = Vector2.ZERO


func _ready() -> void:
	if not is_instance_valid(body) or not is_instance_valid(skeleton):
		push_warning("ModelAnimator: body or skeleton missing, no animation")
		return
	for bone: StringName in [&"Torso", &"Torso_Spine", &"Torso_Chest", &"Head", &"Hand_L", &"Hand_R", &"Foot_L", &"Foot_R"]:
		var index: int = skeleton.find_bone(bone)
		if index < 0:
			push_warning("ModelAnimator: bone %s missing, no animation" % bone)
			return
		_bones[bone] = index
	_punch = body.get_node_or_null("Punch") as PunchComponent
	_carry = body.get_node_or_null("Carry") as CarryComponent
	_ragdoll = body.get_node_or_null("Ragdoll") as RagdollComponent
	if is_instance_valid(_ragdoll):
		var rest: Variant = _ragdoll.get("_rest_positions")
		var index: int = 0
		for child: Node in _ragdoll.get_children():
			if child is RigidBody3D:
				_parts[StringName(child.name)] = child as RigidBody3D
				if rest is Array and index < (rest as Array).size():
					_part_rest[StringName(child.name)] = (rest as Array)[index]
				index += 1
	var model := get_parent() as Node3D
	if model != null:
		_model_rest = model.transform
	for side: int in [L, R]:
		# The arm bone points along its own +Y: that is the arm's rest direction in model space.
		var rest: Basis = skeleton.get_bone_global_rest(_hand(side)).basis
		_arm_rest[side] = rest.y.normalized() if rest.y.length() > 0.001 else Vector3.DOWN
		_arm_dir[side] = _arm_rest[side]
	_ok = true
	if not EventBus.entity_damaged.is_connected(_on_damaged):
		EventBus.entity_damaged.connect(_on_damaged)


func _exit_tree() -> void:
	if EventBus.entity_damaged.is_connected(_on_damaged):
		EventBus.entity_damaged.disconnect(_on_damaged)


## A landed punch: the attacker's arm holds out a moment and the head follows through; the victim's
## body and head are thrown away from the attacker, harder for bigger hits.
func _on_damaged(entity: Node3D, damage: float, _stun: float, source: Node3D, weapon_id: StringName) -> void:
	if not _ok or not is_instance_valid(body) or not is_finite(damage):
		return
	if source == body and weapon_id == PunchComponent.PUNCH_WEAPON_ID and _punch_age >= 0.0:
		_hold = punch_hold_seconds
		_head_v.x -= 4.0
	if entity == body:
		var away := Vector3.BACK
		if is_instance_valid(source) and source.is_inside_tree():
			var d: Vector3 = body.global_basis.orthonormalized().inverse() * (body.global_position - source.global_position)
			d.y = 0.0
			if d.length() > 0.01:
				away = d.normalized()
		var strength: float = clampf(damage / 60.0, 0.25, 1.5) * flinch_strength
		_flinch_v += Vector2(away.z, -away.x) * strength
		_head_v += Vector2(away.z, -away.x) * strength * 1.5


func _process(delta: float) -> void:
	if not _ok or not is_instance_valid(body) or not is_instance_valid(skeleton) or not body.is_inside_tree():
		return
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0:
		return
	if _ragdoll_active():
		_follow_ragdoll()
		return
	if _was_ragdoll:
		_leave_ragdoll()
	_step(dt)


func _ragdoll_active() -> bool:
	return is_instance_valid(_ragdoll) and _ragdoll.get_physics_body() != null and _parts.has(&"Torso")


## Knocked down: the whole model rides the ragdoll's torso, and head, arms and feet take the
## turns of their ragdoll parts, so the character itself is seen flying and tumbling.
func _follow_ragdoll() -> void:
	var model := get_parent() as Node3D
	var pelvis: RigidBody3D = _parts[&"Torso"]
	if model == null or not is_instance_valid(pelvis) or not pelvis.global_transform.is_finite():
		return
	if not _was_ragdoll:
		_was_ragdoll = true
		model.top_level = true
		_punch_age = -1.0
		_hold = 0.0
	var pelvis_rest: Vector3 = _part_rest.get(&"Torso", Vector3.ZERO)
	# Ragdoll-local rest space -> model space: the model stands on its feet, 0.59 m below the body centre.
	model.global_transform = pelvis.global_transform * Transform3D(Basis.IDENTITY, -pelvis_rest + Vector3(0.0, -FEET_Y_OFFSET, 0.0))
	var inv: Quaternion = pelvis.global_basis.orthonormalized().get_rotation_quaternion().inverse()
	_pose(&"Torso", Vector3.ZERO, Quaternion.IDENTITY)
	_pose(&"Torso_Spine", Vector3.ZERO, Quaternion.IDENTITY)
	_pose(&"Torso_Chest", Vector3.ZERO, Quaternion.IDENTITY)
	_pose(&"Head", Vector3.ZERO, _relative(inv, &"Head"))
	_apply(_hand(L), Vector3.ZERO, _relative(inv, &"LeftArm"))
	_apply(_hand(R), Vector3.ZERO, _relative(inv, &"RightArm"))
	for side: int in [L, R]:
		var leg: StringName = &"LeftLeg" if side == L else &"RightLeg"
		var bone: int = _bones[&"Foot_L" if side == L else &"Foot_R"]
		var foot: Vector3 = skeleton.get_bone_global_rest(bone).origin
		# The leg turns about its hip joint (ragdoll_comp: 0.18 of the height below the centre).
		var hip := Vector3(foot.x, FEET_Y_OFFSET - 0.18 * 1.18, foot.z)
		var moved: Vector3 = hip + _relative(inv, leg) * (foot - hip)
		_apply(bone, moved - foot, Quaternion.IDENTITY)


func _relative(pelvis_inverse: Quaternion, part_name: StringName) -> Quaternion:
	var part: RigidBody3D = _parts.get(part_name)
	if not is_instance_valid(part):
		return Quaternion.IDENTITY
	return (pelvis_inverse * part.global_basis.orthonormalized().get_rotation_quaternion()).normalized()


func _leave_ragdoll() -> void:
	_was_ragdoll = false
	var model := get_parent() as Node3D
	if model != null:
		model.top_level = false
		model.transform = _model_rest
	_head = Vector2.ZERO
	_head_v = Vector2.ZERO
	for side: int in [L, R]:
		_arm_dir[side] = _arm_rest[side]
		_arm_v[side] = Vector3.ZERO


func _step(dt: float) -> void:
	var to_local: Basis = body.global_basis.orthonormalized().inverse()
	var vel: Vector3 = to_local * body.velocity
	if not vel.is_finite():
		vel = Vector3.ZERO
	var flat := Vector3(vel.x, 0.0, vel.z)
	var speed: float = minf(flat.length(), 30.0)
	var grounded: bool = body.is_on_floor()
	var walk: float = maxf(0.1, FEEL.walk_speed)
	var run: float = maxf(walk + 0.1, FEEL.run_speed)
	var sm: float = minf(1.0, dt * 35.0)
	var ground: float = 1.0 if grounded else 0.0
	var gr: float = ground * _ease((speed - walk) / (run - walk))
	var gw: float = ground * minf(1.0, speed / walk) * (1.0 - gr)
	_gw += (gw - _gw) * sm
	_gr += (gr - _gr) * sm
	if speed > 0.3:
		_move_dir = flat / speed
	# One step is half a cycle; the stride grows with speed so the planted foot does not slide.
	var stride: float = clampf(0.25 + speed * 0.09, 0.25, 0.9)
	_phase = fmod(_phase + PI * speed * dt / stride, TAU)
	_g_twist += (-cos(_phase) * (0.07 * _gw + 0.3 * _gr) - _g_twist) * sm
	_g_roll += (-sin(_phase) * (0.1 * _gw + 0.05 * _gr) - _g_roll) * sm
	_g_bob += (absf(sin(_phase)) * (0.014 * _gw + 0.05 * _gr) - _g_bob) * sm
	_g_arm += (cos(_phase) * (0.32 * _gw + 0.95 * _gr) - _g_arm) * sm
	_g_sway += (sin(_phase) * 0.025 * _gw - _g_sway) * sm

	# Body acceleration (local): braking and turning throw the soft parts.
	var accel: Vector3 = (vel - _prev_vel) / dt
	_prev_vel = vel
	accel = accel.limit_length(60.0)

	_update_punch(dt)
	var shape: Dictionary = _punch_shape(_punch_age)
	var env: float = float(shape.env)
	var twist: float = _punch_side * float(shape.tw) + _g_twist * (1.0 - env)
	var roll: float = _g_roll * (1.0 - env)

	# Air and landing.
	_air_env += ((0.0 if grounded else 1.0) - _air_env) * minf(1.0, dt * 12.0)
	if grounded and _was_air:
		_land_vel -= 0.9
	_was_air = not grounded
	_land_vel += (-120.0 * _land_dip - 12.0 * _land_vel) * dt
	_land_dip = clampf(_land_dip + _land_vel * dt, -0.12, 0.05)

	# Carrying: both arms up; letting go throws them forward.
	var holding: bool = is_instance_valid(_carry) and is_instance_valid(_carry.held_body())
	if _held and not holding:
		_throw_age = 0.0
	_held = holding
	_carry_env += ((1.0 if holding else 0.0) - _carry_env) * minf(1.0, dt * 14.0)
	if _throw_age >= 0.0:
		_throw_age += dt
		if _throw_age > 0.25:
			_throw_age = -1.0

	# Torso: bob, side sway and the punch's forward reach; the feet undo it to stay on the ground.
	var reach: float = float(shape.reach)
	var offset := Vector3(_g_sway, _g_bob + _land_dip, -reach * 0.5)
	_pose(&"Torso", offset, Quaternion(Vector3.BACK, roll * 0.5))
	# Spine: leans into the run and the punch (never back while moving), rolls onto the planted foot.
	var lean_target: float = atan(0.03 * _gw + 0.24 * _gr + float(shape.lean)) + clampf(-accel.z * 0.006, -0.25, 0.25)
	if speed > 0.5:
		lean_target = maxf(lean_target, 0.0)
	_lean += (clampf(lean_target, -0.4, 0.87) - _lean) * minf(1.0, dt * 14.0)
	# Hit flinch: a spring that throws the upper body away from the hit and swings back.
	_flinch_v += (-220.0 * _flinch - 2.0 * 0.32 * sqrt(220.0) * _flinch_v) * dt
	_flinch_v = _flinch_v.limit_length(30.0)
	_flinch = (_flinch + _flinch_v * dt).limit_length(0.7)
	var spine := Quaternion(Vector3.UP, twist * 0.5) * Quaternion(Vector3.RIGHT, -_lean + _flinch.x) \
		* Quaternion(Vector3.BACK, roll * 0.5 + _flinch.y)
	_pose(&"Torso_Spine", Vector3.ZERO, spine)
	_pose(&"Torso_Chest", Vector3.ZERO, Quaternion(Vector3.UP, twist * 0.5))

	# Head: a spring that lags the body; it turns against the twist to keep looking ahead.
	var head_force := Vector2(-accel.z, accel.x) * inertia * head_stiffness
	var head_c: float = 2.0 * damping_ratio * sqrt(head_stiffness)
	_head_v += (-head_stiffness * _head - head_c * _head_v + head_force) * dt
	_head_v = _head_v.limit_length(40.0)
	_head = (_head + _head_v * dt).limit_length(0.6)
	var head := Quaternion(Vector3.UP, -twist * 0.8) * Quaternion(Vector3.RIGHT, _head.x + _lean * 0.3) * Quaternion(Vector3.BACK, _head.y)
	_pose(&"Head", Vector3.ZERO, head)

	for side: int in [L, R]:
		_step_arm(side, dt, shape, accel)
	for side: int in [L, R]:
		_step_foot(side, stride, offset, speed)


func _step_arm(side: int, dt: float, shape: Dictionary, accel: Vector3) -> void:
	var sign_x: float = -1.0 if side == L else 1.0
	var rest: Vector3 = _arm_rest[side]
	# Walking and running: swing from the shoulder, opposite the feet.
	var swing: float = _g_arm if side == L else -_g_arm
	var target: Vector3 = Quaternion(Vector3.RIGHT, swing) * rest
	# In the air the arms spread up and out.
	target = target.slerp((Quaternion(Vector3.BACK, sign_x * 0.8) * rest).normalized(), _air_env * 0.8)
	# Carrying: both arms over the head.
	target = target.slerp(Vector3(sign_x * 0.25, 1.0, -0.2).normalized(), _carry_env)
	if _throw_age >= 0.0:
		var t: float = _ease(_throw_age / 0.25)
		target = Vector3(sign_x * 0.25, 1.0, -0.2).normalized().slerp(Vector3(sign_x * 0.1, -0.1, -1.0).normalized(), t)
	var stiffness: float = arm_stiffness * (1.0 + _gw + _gr * 3.0)
	var env: float = float(shape.env)
	var mine: bool = _punch_age >= 0.0 and (sign_x < 0.0) == (_punch_side < 0.0)
	if _punch_age >= 0.0:
		var aim: Vector3
		if mine:
			# Chambered by the chest, then thrown straight ahead.
			var cock := Vector3(sign_x * 0.15, -0.4, -0.55).normalized()
			var jab := Vector3(sign_x * 0.1, -0.06, -1.0).normalized()
			aim = cock.slerp(jab, _ease((float(shape.r) + 1.0) * 0.5))
			stiffness = maxf(stiffness, 2500.0)
		else:
			aim = Vector3(sign_x * 0.2, -0.7, -0.4).normalized()  # the other arm guards
			stiffness *= 1.5
		target = target.normalized().slerp(aim, env)
	target = target.normalized()
	# Spring on the arm direction, thrown by the body's acceleration.
	var c: float = 2.0 * damping_ratio * sqrt(stiffness)
	var force: Vector3 = Vector3(-accel.x, 0.0, -accel.z) * inertia * stiffness * 0.5
	_arm_v[side] += (stiffness * (target - _arm_dir[side]) - c * _arm_v[side] + force) * dt
	_arm_v[side] = _arm_v[side].limit_length(60.0)
	var dir: Vector3 = _arm_dir[side] + _arm_v[side] * dt
	if mine:
		dir = dir.lerp(target, env)  # the body carries the punching arm: no lag, no whip
		_arm_v[side] *= 1.0 - env
	_arm_dir[side] = dir.normalized() if dir.length() > 0.001 else target
	var turn := Quaternion(rest, _arm_dir[side]) if rest.cross(_arm_dir[side]).length() > 0.0001 else Quaternion.IDENTITY
	_apply(_hand(side), Vector3.ZERO, turn)


## Feet swing forward along the travel direction for half a cycle and stay planted (moving back
## under the body) for the other half; the right foot is half a cycle behind the left.
func _step_foot(side: int, stride: float, torso_offset: Vector3, speed: float) -> void:
	var bone: int = _bones[&"Foot_L" if side == L else &"Foot_R"]
	var ph: float = _phase + (0.0 if side == L else PI)
	var amount: float = clampf(_gw + _gr, 0.0, 1.0)
	var along: float = stride * 0.5 * -cos(ph) * amount
	var lift: float = maxf(0.0, sin(ph)) * (0.04 + _gr * 0.07) * amount
	var dir: Vector3 = _move_dir if speed > 0.3 else Vector3.FORWARD
	var step: Vector3 = dir * along + Vector3(0.0, lift, 0.0)
	# Dangling in the air: tucked up a little.
	step += Vector3(0.0, 0.05 * _air_env, -0.04 * _air_env)
	_apply(bone, step - torso_offset, Quaternion.IDENTITY)


func _update_punch(dt: float) -> void:
	var punching: bool = is_instance_valid(_punch) and _punch.is_punching()
	if punching and not _was_punching:
		_punch_age = 0.0
		_punch_side = -_punch_side
	_was_punching = punching
	if _hold > 0.0:
		_hold -= dt
		return
	if _punch_age >= 0.0:
		_punch_age += dt
		if _punch_age > maxf(0.05, FEEL.punch_duration_seconds):
			_punch_age = -1.0


## Punch over time (prototype punchShape): tw body turn, r arm reach (-1 back, +1 thrown),
## env how much the punch overrides the gait, lean and reach in metres.
func _punch_shape(t: float) -> Dictionary:
	if t < 0.0:
		return {"tw": 0.0, "r": 0.0, "env": 0.0, "lean": 0.0, "reach": 0.0}
	var wind: float = maxf(0.01, FEEL.punch_windup_seconds)
	var strike_end: float = wind + maxf(0.01, FEEL.punch_hit_seconds)
	var total: float = maxf(strike_end + 0.01, FEEL.punch_duration_seconds)
	var a: float = punch_power
	if t < wind:
		var e: float = _ease(t / wind)
		return {"tw": -a * e, "r": -e, "env": e, "lean": -0.08 * a * e, "reach": -0.05 * a * e}
	if t < strike_end:
		# The strike snaps out (fast start, cubic ease-out) instead of easing in.
		var x: float = clampf((t - wind) / (strike_end - wind), 0.0, 1.0)
		var e: float = 1.0 - pow(1.0 - x, 3.0)
		return {"tw": -a + 1.9 * a * e, "r": -1.0 + 2.0 * e, "env": 1.0, "lean": -0.08 * a + 0.38 * a * e,
			"reach": -0.05 * a + 0.27 * a * e}
	# Holds the extended pose longer before easing back.
	var e: float = _ease(((t - strike_end) / (total - strike_end) - 0.25) / 0.75)
	var h: float = minf(1.0, e * 1.3)
	return {"tw": 0.9 * a * (1.0 - e), "r": 1.0 - e * 0.4, "env": 1.0 - e, "lean": 0.3 * a * (1.0 - e), "reach": 0.22 * a * (1.0 - h * h)}


func _pose(bone_name: StringName, offset: Vector3, rotation: Quaternion) -> void:
	_apply(_bones[bone_name], offset, rotation)


## Moves a bone by `offset` and turns it by `rotation` about its own joint, both given in model
## space (front -Z, up +Y), whatever the bone's rest orientation is.
func _apply(bone: int, offset: Vector3, rotation: Quaternion) -> void:
	var rest: Transform3D = skeleton.get_bone_rest(bone)
	var parent: int = skeleton.get_bone_parent(bone)
	var frame: Quaternion = Quaternion.IDENTITY
	if parent >= 0:
		frame = skeleton.get_bone_global_rest(parent).basis.get_rotation_quaternion()
	var to_parent: Quaternion = frame.inverse()
	skeleton.set_bone_pose_position(bone, rest.origin + to_parent * offset)
	var turn: Quaternion = (to_parent * rotation * frame).normalized()
	skeleton.set_bone_pose_rotation(bone, (turn * rest.basis.get_rotation_quaternion()).normalized())


func _hand(side: int) -> int:
	return _bones[&"Hand_L" if side == L else &"Hand_R"]


static func _ease(x: float) -> float:
	var v: float = clampf(x, 0.0, 1.0)
	return v * v * (3.0 - 2.0 * v)
