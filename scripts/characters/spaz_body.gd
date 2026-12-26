class_name SpazBody
extends Node3D
## Active ragdoll: every body part is a rigid body, driven only by joint springs and motors that
## Jolt solves (BombSquad v1.8.7, limbs in the main simulation). The root node only follows the
## torso (position and heading). Moving it from outside moves the whole body at the next step.
## Source numbers live in SpazBodyConfig. The original faces +Z with its right hand at -X, so its
## local points and axes go through _v(), a half turn about Y.

enum Part {
	HEAD, TORSO, PELVIS, ROLLER,
	UPPER_ARM_L, LOWER_ARM_L, UPPER_ARM_R, LOWER_ARM_R,
	UPPER_LEG_L, LOWER_LEG_L, UPPER_LEG_R, LOWER_LEG_R, FOOT_L, FOOT_R,
}
enum { J_NECK, J_PELVIS, J_ROLLER, J_STAND, J_MOTOR, J_SHOULDER_L, J_ELBOW_L, J_SHOULDER_R, J_ELBOW_R,
	J_HIP_L, J_KNEE_L, J_HIP_R, J_KNEE_R, J_FOOT_L, J_FOOT_R, J_LEG_IK_L, J_LEG_IK_R, J_ARM_IK_L, J_ARM_IK_R }

## The head slammed into the ground, a wall or a flying body (original impact damage, spaz_node.cc
## SpazNode::Step). `intensity` is the summed head jolt above the threshold; spaz.py _hit_self turns
## it into 50 x intensity damage (of 1000) and a knockout of 50 x intensity x 0.07 ticks.
signal head_impact(intensity: float)

## A step's head velocity change (m/s) above this counts as an impact (`len > 3.0f`).
const IMPACT_JOLT: float = 3.0
## The head must have touched something within this long (`last_head_collide_time_ <= 30` ms).
const IMPACT_TOUCH_SECONDS: float = 0.03
## No impact right after being picked up, pushed by a hit or blast, or after the last impact
## (`>= 500`, `>= 300`, `> 500` ms).
const IMPACT_AFTER_PICKUP: float = 0.5
const IMPACT_AFTER_PUSH: float = 0.3
const IMPACT_REPEAT: float = 0.5
## Another body's parts hurt on contact only while it flies fast: speed^2 > 20 and over 60 steps off
## the ground (`can_damage = mag_squared > 20 && fly_time_ > 60`).
const IMPACT_FLY_SPEED_SQUARED: float = 20.0
const IMPACT_FLY_STEPS: float = 60.0

const DEFAULT_CONFIG: SpazBodyConfig = preload("res://config/spaz_body.tres")
const PART_NAMES: Array[StringName] = [&"Head", &"Torso", &"Pelvis", &"Roller", &"UpperArm_L", &"LowerArm_L",
	&"UpperArm_R", &"LowerArm_R", &"UpperLeg_L", &"LowerLeg_L", &"UpperLeg_R", &"LowerLeg_R", &"Foot_L", &"Foot_R"]
const CORE_COUNT: int = 4
const LAYER_CORE: int = 1 << 2
const LAYER_LIMB: int = 1 << 3
const MASK_CORE: int = 1 | 1 << 2 | 1 << 4
const MASK_LIMB: int = 1 | 1 << 2 | 1 << 4
const SOURCE_STEP: float = 0.008
## The bow springs back at about 1.8 rocks a second with a little bounce.
const NOD_STIFFNESS: float = 130.0
const NOD_DAMPING: float = 8.0
const NOD_MAX: float = 0.6
const MAX_SPEED: float = 60.0
const FULL_DENSITY: float = 5.0  ## rigid_body.cc:747
const PUNCH_SECONDS: float = 0.28
## Trunk turn rate (radians a second) from which the hand that leads the turn punches.
const TURN_PICKS_HAND: float = 0.3
## Original pickup reach (spaz_pose.cc): the hands reach forward while the pickup counter is above 20,
## i.e. for 24 steps after the press, and swipe inward after step 15 (counter below 30).
const PICKUP_REACH_SECONDS: float = 24.0 * 0.008
const PICKUP_SWIPE_SECONDS: float = 15.0 * 0.008
const PICKUP_GAIN: Vector2 = Vector2(6.0, 0.1)
## Torso centre above the soles when standing (R:79-88).
const STAND_HEIGHT: float = 0.5
const BROKEN_JOINTS: Dictionary[int, Array] = {
	J_NECK: [], J_PELVIS: [], J_SHOULDER_L: [J_ARM_IK_L], J_SHOULDER_R: [J_ARM_IK_R], J_HIP_L: [J_LEG_IK_L],
	J_HIP_R: [J_LEG_IK_R], J_ELBOW_L: [J_ARM_IK_L], J_ELBOW_R: [J_ARM_IK_R], J_KNEE_L: [J_LEG_IK_L], J_KNEE_R: [J_LEG_IK_R]}

## Joint -> the limb drawn from that joint to the next one.
const SPANS: Dictionary[int, int] = {
	J_SHOULDER_L: Part.UPPER_ARM_L, J_ELBOW_L: Part.UPPER_ARM_L, J_SHOULDER_R: Part.UPPER_ARM_R, J_ELBOW_R: Part.UPPER_ARM_R,
	J_HIP_L: Part.UPPER_LEG_L, J_KNEE_L: Part.UPPER_LEG_L, J_HIP_R: Part.UPPER_LEG_R, J_KNEE_R: Part.UPPER_LEG_R}

@export var config: SpazBodyConfig = DEFAULT_CONFIG
## For a far player's character on the server (T-736): gives the others that the player still saw elsewhere, and how far
## from here (SpazBody -> Vector3). Punches and grabs are judged there. Not set: everybody is where they are.
var hindsight: Callable
## Told of every punch that lands on a person and every grab of one or of what they hold (T-741): the kind, whom, and
## whether they were only in reach where the player saw them. Changes nothing.
var judged: Callable
@export var body_color: Color = Color(0.48, 0.61, 0.73):
	set(value):
		body_color = value
		if is_instance_valid(visual):
			visual.set_tint(value if model == null else Color.WHITE)
@export var graybox: bool = true
## A character .glb cut into rigid parts (docs/BLENDER_PIPELINE.md section 2). Empty keeps the graybox shapes.
@export var model: PackedScene:
	set(value):
		model = value
		if not parts.is_empty():
			_show_model()
## Colours and cloth of the model (ThemeManager). Empty: the model's own look. The graybox shapes have none.
var theme: ThemeConfig:
	set(value):
		theme = value
		_show_theme()

var move_input: Vector2 = Vector2.ZERO  ## x right, y toward the camera
var run_input: float = 0.0
var parts: Array[RigidBody3D] = []
var knockout_left: float = 0.0
var balance: float = 0.0  ## 0..255 like the original
## Forward bow of the stance (radians), sprung back to 0: the body rocks on the spot (see nod_kick).
var nod: float = 0.0
var _nod_speed: float = 0.0
var footing: bool = false
var run_gas: float = 0.0
## Fall speed of the last touchdown, for landing sounds. Read and cleared by MovementComponent.
var touchdown_speed: float = 0.0
var walk_spin: float = 7.68
var run_spin_add: float = 15.0
var jump_push: float = 0.3
var punch_extension: float = 0.7
var ice_friction: float = 0.11
var dead: bool = false
## Seconds since `dead` turned true; drives the charring and the shrink before removal (N:4740-4760).
var dead_age: float = 0.0
var frozen: bool = false
## Held in the air by another character.
var carried: bool = false
var visual: SpazVisual
## [part, Shape3D, Transform3D], turned into meshes only when shown.
var _graybox_pieces: Array[Array] = []
## Model (or config for the graybox) -> [joined mesh, texture]. Joining takes longer than a frame may.
static var _looks: Dictionary[Resource, Array] = {}
## Velocity of the torso. Setting it changes the speed of every part by the same amount.
var velocity: Vector3:
	get:
		return _states[Part.TORSO].linear_velocity if not _states.is_empty() else _start_velocity
	set(value):
		if not value.is_finite():
			return
		if _states.is_empty():
			_start_velocity = value
			return
		var change: Vector3 = value - _states[Part.TORSO].linear_velocity
		for part: int in _states.size():
			apply_part_velocity(part, change)

var _states: Array[PhysicsDirectBodyState3D] = []
## What the parts are and touch; only NetGhost has others.
var _core_layer: int = LAYER_CORE
var _core_mask: int = MASK_CORE
var _limb_layer: int = LAYER_LIMB
var _limb_mask: int = MASK_LIMB
var _joints: Array[RID] = []
var _ik_rest: Array[Basis] = []
var _stand: RID
## The world the joints live in. A body deleted after its world is gone (a match still queued for deletion when the
## game quits) must not touch them: the physics space went with the world, and freeing them then crashes.
var _world: WeakRef
var _direction: Vector2 = Vector2.ZERO
var _diff: Vector2 = Vector2.ZERO
var _diff_soft: Vector2 = Vector2.ZERO
var _accel: Vector3 = Vector3.ZERO
var _previous_velocity: Vector3 = Vector3.ZERO
## Head velocity before the current physics step, for judging what struck it.
var head_velocity: Vector3 = Vector3.ZERO
var _speed_smoothed: float = 0.0
var _facing: Vector3 = Vector3.FORWARD
var _roll: float = 0.0
var _jump_left: float = 0.0
var _punch_age: float = 10.0
## Seconds since the grab button was pressed (drives the reach).
var _pickup_age: float = 10.0
var _punch_right: bool = true
## The hand for a punch without a turn: -1 left, 1 right, 0 chance. The match server sets it for its players.
var punch_hand: int = 0
var _clock: float = 0.0
var _glowing: bool = false
## Original punch_momentum_angular_ and its rate (spaz_node.cc:2206): builds up while spinning fast.
var _spin_momentum: float = 0.0
## Trunk turn rate, smoothed as the original's a_vel_y_smoothed_ (N:2190): picks the punching hand.
var _turn_smoothed: float = 0.0
var _spin_momentum_rate: float = 0.0
var _jolt_head_velocity: Vector3 = Vector3.ZERO
var _impact_accum: float = 0.0
var _head_touched_at: float = -10.0
var _carried_at: float = -10.0
var _pushed_at: float = -10.0
var _impact_sent_at: float = -10.0
var _fly_steps: float = 0.0
## Steps the body was in the air before it last touched down.
var _flight_before_touch: float = 0.0
## Breathing starts anew at each stop: no jolt, and a crowd does not breathe in step.
var _breath: float = 0.0
var _ball_size: float = 1.0
var _roller_shape: SphereShape3D
var _last_stand_gain: Vector2 = Vector2(-1.0, -1.0)
var _last_brake: float = -1.0
var _last_motor: float = -1.0
var _leg_mode: float = -1.0
var _arm_gain: Vector2 = Vector2(-1.0, -1.0)
var _arm_gain_other: Vector2 = Vector2(-1.0, -1.0)
var _neck_out: bool = false
var _roller_gain: float = -1.0
var _start_velocity: Vector3 = Vector3.ZERO
var _synced: Transform3D
var _fall_speed: float = 0.0
var _on_ice: bool = false
var _grip: PhysicsMaterial
var _wall_push: Vector3 = Vector3.ZERO
var _spin_smoothed: float = 0.0
var _dizzy: float = 0.0
var _held: RigidBody3D
var _hold_joint: RID
var _hold_handle: Vector3 = Vector3.ZERO
var _neck_turn: Vector3 = Vector3.ZERO
var _look: Vector3 = Vector3.ZERO
var _look_left: float = 1.0
## Heading of the trunk. It follows `_facing` a moment later, so the head is seen to turn first.
var _body_facing: Vector3 = Vector3.FORWARD
var _turn_left: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


static func _v(x: float, y: float, z: float) -> Vector3:
	return Vector3(-x, y, -z)


func _ready() -> void:
	if not is_instance_valid(config) or not config.is_valid():
		config = DEFAULT_CONFIG
	_rng.seed = get_instance_id()
	walk_spin = config.walk_spin
	run_spin_add = config.run_spin_add
	jump_push = config.jump_push
	ice_friction = config.ice_friction
	_synced = global_transform
	_build_bodies()
	_build_joints()
	if _start_velocity != Vector3.ZERO:
		velocity = _start_velocity


func _enter_tree() -> void:
	_world = weakref(get_world_3d())


func _exit_tree() -> void:
	if is_queued_for_deletion():
		_free_server_objects()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_free_server_objects()


func _free_server_objects() -> void:
	if _world != null and _world.get_ref() == null:
		# Quitting: the world and its physics space are already freed; the server reclaims the rest at exit.
		_joints.clear()
		_stand = RID()
		_hold_joint = RID()
		_states.clear()
		return
	release_held()
	_states.clear()
	for joint: RID in _joints:
		if joint.is_valid():
			PhysicsServer3D.free_rid(joint)
	_joints.clear()
	if _stand.is_valid():
		PhysicsServer3D.free_rid(_stand)
		_stand = RID()


# --- Public actions ---------------------------------------------------------------------------

func torso() -> RigidBody3D:
	return parts[Part.TORSO] if not parts.is_empty() else null


## The character a collider belongs to (its root or any body part), or null.
static func of(node: Variant) -> SpazBody:
	if not is_instance_valid(node) or not (node is Node):
		return null
	if node is SpazBody:
		return node
	var parent: Node = (node as Node).get_parent()
	return parent as SpazBody if node is RigidBody3D else null


func rids() -> Array[RID]:
	var list: Array[RID] = []
	for part: RigidBody3D in parts:
		list.append(part.get_rid())
	return list


func is_on_floor() -> bool:
	return footing


func is_knocked_out() -> bool:
	return dead or knockout_left > 0.0


## No muscles: knocked out, dead or frozen.
func is_limp() -> bool:
	return dead or frozen or knockout_left > 0.0


func head() -> RigidBody3D:
	return parts[Part.HEAD] if not parts.is_empty() else null


## Lets `body` pass through every part of this character.
func ignore(body: PhysicsBody3D) -> void:
	for part: RigidBody3D in parts:
		part.add_collision_exception_with(body)


func unignore(body: PhysicsBody3D) -> void:
	for part: RigidBody3D in parts:
		if is_instance_valid(part):
			part.remove_collision_exception_with(body)


## Half the width between the hands under a held bomb or prop (prop_node.cc:785-795).
const PROP_GRIP_WIDTH: float = 0.15

## Holds `body` overhead with a spring (N:7940-7985). `handle` is the grip point on the held body.
## `offset` moves the hold point off the torso's vertical axis (torso space); `turn` is how the held
## body rests, seen from the torso.
func hold(body: RigidBody3D, height: float, handle: Vector3, offset: Vector3 = Vector3.ZERO,
		turn: Basis = Basis.IDENTITY) -> bool:
	if not is_instance_valid(body) or not body.is_inside_tree() or _states.is_empty():
		return false
	release_held()
	_held = body
	_hold_handle = handle
	if visual != null:
		# Bombs and props are held up on both hands at the grip point: the drawn arms reach all the way.
		var grip: float = _grip_width(body)
		visual.grip_body = body
		visual.grip_width = grip if grip > 0.0 else PROP_GRIP_WIDTH
		visual.grip_at = _grip_at(body) if grip > 0.0 else handle
	_hold_joint = _raw_joint(parts[Part.TORSO].get_rid(), Transform3D(turn, Vector3(0.0, height, 0.0) + handle + offset),
		body.get_rid(), Transform3D(Basis.IDENTITY, handle))
	_set_linear(_hold_joint, config.hold_linear)
	_set_angular(_hold_joint, config.hold_angular)
	run_gas = minf(run_gas, 1.0)
	return true


func release_held() -> void:
	_held = null
	if visual != null:
		visual.grip_body = null
	if _hold_joint.is_valid():
		PhysicsServer3D.free_rid(_hold_joint)
		_hold_joint = RID()


func is_holding() -> bool:
	return _hold_joint.is_valid() and is_instance_valid(_held)


## The middle between the gripping hands, in the held body's space.
func _grip_at(body: RigidBody3D) -> Vector3:
	return GameFlag.GRIP if body is GameFlag else Vector3.ZERO


## Half the width the hands grip a held character part or a flag's foot at, or 0 for anything else.
func _grip_width(body: RigidBody3D) -> float:
	if body is GameFlag:
		return GameFlag.GRIP_WIDTH
	var owner: SpazBody = SpazBody.of(body)
	if owner == null:
		return 0.0
	return owner.config.head_radius if body == owner.head() else owner.config.torso_radius


## Frozen limbs lock in their present pose and turn stiff (N:1373-1400, spaz_pose.cc ApplyRestPose).
func set_frozen(value: bool) -> void:
	if frozen == value or _joints.is_empty():
		return
	frozen = value
	for link: Array in _links():
		var joint: int = link[0]
		if joint == J_NECK or joint == J_ROLLER or not _joints[joint].is_valid():
			continue
		var turn: Basis = link[3]
		if frozen:
			turn = (_states[link[1] as int].transform.basis.inverse() * _states[link[2] as int].transform.basis).orthonormalized()
		_frame_joint(_joints[joint], parts[link[1] as int].get_rid(), Transform3D(turn, link[4] as Vector3),
			parts[link[2] as int].get_rid(), Transform3D(Basis.IDENTITY, link[5] as Vector3))
	_spring_limbs(Vector2(5.0, 0.2) if frozen else Vector2.ONE, Vector2(1000.0, 0.2) if frozen else Vector2.ONE)


## Breaks joints at random, as a shattered frozen body or a blown up cursed one does (N:6935-7025).
func break_apart() -> void:
	dead = true
	for joint: int in BROKEN_JOINTS:
		var chance: float = 0.95
		if joint in [J_SHOULDER_L, J_SHOULDER_R, J_HIP_L, J_HIP_R]:
			chance = 0.8
		elif joint in [J_ELBOW_L, J_ELBOW_R, J_KNEE_L, J_KNEE_R]:
			chance = 0.6
		if joint != J_NECK and _rng.randf() > chance:
			continue
		for index: int in [joint] + BROKEN_JOINTS[joint]:
			if _joints[index].is_valid():
				PhysicsServer3D.free_rid(_joints[index])
				_joints[index] = RID()
				if visual != null and SPANS.has(index):
					visual.spans.erase(SPANS[index])


func jump() -> bool:
	if not footing or is_limp() or _jump_left > 0.0:
		return false
	_jump_left = config.jump_seconds
	return true


func punch() -> bool:
	if is_limp() or _punch_age < PUNCH_SECONDS:
		return false
	_punch_age = 0.0
	# The hand that leads the turn swings; standing still, either one (N:1178-1184).
	var either: bool = randf() > 0.5 if punch_hand == 0 else punch_hand > 0
	_punch_right = either if absf(_turn_smoothed) < TURN_PICKS_HAND else _turn_smoothed > 0.0
	return true


func punches_right() -> bool:
	return _punch_right


## True while the swung hand can hit (original: from 80 ms to the end of the 35-step punch).
func is_punch_live() -> bool:
	return _punch_age > 0.08 and _punch_age < PUNCH_SECONDS


func others_then() -> Dictionary:
	return hindsight.call() if hindsight.is_valid() else {}


func fist_position() -> Vector3:
	var arm: int = Part.LOWER_ARM_R if _punch_right else Part.LOWER_ARM_L
	return _states[arm].transform * _v(0.0, 0.0, 0.07) if not _states.is_empty() else global_position


## The level way the character punches (original punch_dir).
func facing() -> Vector3:
	return _facing


## How fast the swinging fist moves (original punch_velocity: the hit is pushed the way the fist goes).
func fist_velocity() -> Vector3:
	if _states.is_empty():
		return Vector3.ZERO
	var state: PhysicsDirectBodyState3D = _states[Part.LOWER_ARM_R if _punch_right else Part.LOWER_ARM_L]
	return state.linear_velocity + state.angular_velocity.cross(fist_position() - state.transform.origin)


## The grab button was pressed: the arms reach out (the catch itself is CarryComponent's).
func start_pickup() -> void:
	if not is_limp() and not frozen:
		_pickup_age = 0.0


func knock_out(seconds: float) -> void:
	if is_finite(seconds):
		knockout_left = clampf(maxf(knockout_left, seconds), 0.0, 10.0)
		_punch_age = maxf(_punch_age, PUNCH_SECONDS)


func apply_part_velocity(part: int, change: Vector3) -> void:
	if part < 0 or part >= parts.size() or not change.is_finite():
		return
	var state: PhysicsDirectBodyState3D = _states[part]
	state.linear_velocity = _bounded(state.linear_velocity + change)
	_pushed_at = _clock


## Pushes one part with the momentum that would give the whole body `change`.
func push_part(part: int, change: Vector3) -> void:
	if part < 0 or part >= parts.size() or not change.is_finite():
		return
	var ratio: float = total_mass() / maxf(parts[part].mass, 0.001)
	var direct: Vector3 = (change * ratio).limit_length(config.max_speed)
	apply_part_velocity(part, direct)
	# What the speed cap cut off goes to the rest, so the push as a whole stays the same.
	var rest: Vector3 = (change * ratio - direct) / maxf(ratio - 1.0, 0.001)
	if rest.length_squared() > 0.0001:
		for other: int in parts.size():
			if other != part:
				apply_part_velocity(other, rest)


func total_mass() -> float:
	var sum: float = 0.0
	for part: RigidBody3D in parts:
		sum += part.mass
	return maxf(sum, 0.001)


## One blast, shared out over the parts: each gets the push for its own distance and is struck a bit
## off centre, so bodies tumble (rigid_body.cc:889-940). `kick` may reshape a part's push.
func apply_weapon_blast(weapon: WeaponResource, origin: Vector3, kick: Callable = Callable()) -> bool:
	if not is_instance_valid(weapon) or not origin.is_finite() or _states.is_empty():
		return false
	var hit: bool = false
	for index: int in parts.size():
		var state: PhysicsDirectBodyState3D = _states[index]
		var at: Vector3 = state.transform.origin
		var push: Vector3 = weapon.calculate_explosion_impulse(origin, at)
		if kick.is_valid():
			push = kick.call(push)
		if not push.is_finite() or push.is_zero_approx():
			continue
		hit = true
		apply_part_velocity(index, push)
		var arm: Vector3 = Vector3(_rng.randf() - 0.5, _rng.randf() - 0.5, _rng.randf() - 0.5) * 0.6
		var turn: Vector3 = state.angular_velocity + arm.cross(push) * state.inverse_inertia.x / maxf(state.inverse_mass, 0.001)
		state.angular_velocity = turn.limit_length(config.max_spin) if turn.is_finite() else Vector3.ZERO
	return hit


## Original area blast (rigid_body.cc:889): each part is pushed on its own, independent of mass.
func apply_blast(origin: Vector3, radius: float, speed: float) -> bool:
	if not origin.is_finite() or not is_finite(radius) or not is_finite(speed) or radius <= 0.001:
		return false
	var hit: bool = false
	for index: int in parts.size():
		var offset: Vector3 = _states[index].transform.origin - origin
		var distance: float = offset.length()
		if distance >= radius:
			continue
		hit = true
		var away: Vector3 = offset / distance if distance > 0.01 else Vector3.UP
		var push: Vector3 = away * speed * (1.0 - distance / radius)
		push = Vector3(push.x * 0.5, push.y * (2.0 if push.y > 0.0 else 1.0), push.z * 0.5)
		apply_part_velocity(index, push)
	return hit


## Moves the whole body as one piece and stops it.
func teleport(to: Transform3D) -> void:
	if not to.is_finite() or parts.is_empty():
		return
	var rest: Array[Transform3D] = _rest_pose()
	var base: Transform3D = Transform3D(to.basis.orthonormalized(), to.origin)
	for index: int in parts.size():
		parts[index].global_transform = base * rest[index]
		parts[index].linear_velocity = Vector3.ZERO
		parts[index].angular_velocity = Vector3.ZERO
	_previous_velocity = Vector3.ZERO
	_accel = Vector3.ZERO
	_jolt_head_velocity = Vector3.ZERO
	_impact_accum = 0.0
	_pushed_at = _clock
	_facing = -base.basis.z
	_body_facing = _facing
	global_transform = base
	_synced = base


## The root follows the torso. If someone moved or turned the root, the whole body follows instead.
func _follow() -> void:
	if not global_transform.is_finite():
		global_transform = _synced
	# Node transforms, not body states: those are still empty in the step a character is spawned.
	var torso_at: Transform3D = parts[Part.TORSO].global_transform
	if not global_transform.is_equal_approx(_synced):
		var here: Transform3D = global_transform.orthonormalized()
		var move: Transform3D = here * _synced.affine_inverse()
		for index: int in parts.size():
			var pose: Transform3D = move * parts[index].global_transform
			parts[index].global_transform = pose
			_states[index].transform = pose
		if is_holding():
			_held.global_transform = move * _held.global_transform
		_facing = (move.basis * _facing).normalized()
		_body_facing = (move.basis * _body_facing).normalized()
		_previous_velocity = move.basis * _previous_velocity
		_direction = Vector2.ZERO
		torso_at = move * torso_at
	if not torso_at.origin.is_finite():
		return
	var ahead: Vector3 = -torso_at.basis.z
	ahead.y = 0.0
	var turn: Basis = global_basis.orthonormalized()
	if ahead.length_squared() > 0.04:
		turn = Basis.looking_at(ahead.normalized(), Vector3.UP)
	global_transform = Transform3D(turn, torso_at.origin)
	_synced = global_transform


# --- Simulation -------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or _joints.is_empty():
		return
	_follow()
	_cap_speeds()
	head_velocity = _states[Part.HEAD].linear_velocity
	var step: float = minf(delta, 0.05)
	var steps: float = step / SOURCE_STEP
	_clock += step
	dead_age = dead_age + step if dead else 0.0
	if visual != null:
		visual.set_dead_look(dead_age if dead else -1.0, frozen)
	_breath = 0.0 if move_input != Vector2.ZERO or is_limp() else fposmod(_breath + config.breath_rate * step, TAU)
	_jump_left = maxf(0.0, _jump_left - step)
	_punch_age += step
	_pickup_age += step
	var torso_state: PhysicsDirectBodyState3D = _states[Part.TORSO]
	var roller_state: PhysicsDirectBodyState3D = _states[Part.ROLLER]
	var torso_at: Transform3D = torso_state.transform
	var velocity: Vector3 = torso_state.linear_velocity
	var spin: float = torso_state.angular_velocity.y
	if is_finite(spin):
		_turn_smoothed = 0.7 * _turn_smoothed + 0.3 * spin
	var was_footing: bool = footing
	# The original does not know it is held: a held body has footing when its ball touches something.
	footing = _has_footing()
	if footing and not was_footing:
		touchdown_speed = _fall_speed
	_fall_speed = 0.0 if footing else maxf(_fall_speed, -velocity.y)
	if footing and _fly_steps > 0.0:
		_flight_before_touch = _fly_steps
	_fly_steps = 0.0 if footing else _fly_steps + steps
	_update_impact()
	_update_hurt_glow()
	_update_spin_momentum()
	_update_dizzy(spin, steps)
	var out: bool = is_limp()
	if knockout_left > 0.0:
		# knockout ticks every 5 steps on the ground, every 10 in the air (N:2790).
		knockout_left = maxf(0.0, knockout_left - step * (1.0 if footing else 0.5))
	_update_balance(out, steps)
	var wanted: Vector2 = move_input.limit_length(1.0) if move_input.is_finite() else Vector2.ZERO
	if out:
		wanted = Vector2.ZERO
	var moving: bool = wanted != Vector2.ZERO
	_update_direction(wanted, velocity.length(), steps)
	_update_roller(roller_state.linear_velocity, out, moving, steps)
	var stand_at: Transform3D = _update_stand(torso_at, roller_state, spin, moving, steps)
	_update_legs(stand_at, roller_state.angular_velocity.length(), out, steps)
	_update_arms(torso_at, out, moving)
	_level_feet(out, step)
	_update_head(torso_at, wanted, out, step)
	if visual != null:
		visual.swell = 0.0 if moving or out else sin(_breath) * config.breath_swell


## Original impact damage: while the head touches something hard, every step its velocity jumps
## by more than 3 m/s adds the excess; when the jolt ends the sum goes out as one impact.
## Original hurt blink (spaz_node.cc:4796): a hurt, living character flashes red for 5 steps out of
## every 100 - 90 * hurt, hurt being the share of health lost, so it blinks faster the closer it is to death.
const HURT_BLINK_STEPS: int = 5
const HURT_GLOW := Color(0.33, 0.0, 0.0)
const HURT_GLOW_FROZEN := Color(0.33, 0.1, 0.4)


## Original angular punch momentum (spaz_node.cc:2196-2217), stepped once per physics step: the
## torso's spin speed (capped at 25 rad/s) feeds a rate that feeds the momentum; under 5 rad/s it
## drains fast. Steady at 25 rad/s it settles near SPIN_MOMENTUM_MAX.
const SPIN_MOMENTUM_MAX: float = 3.17


func _update_spin_momentum() -> void:
	var torso_body: RigidBody3D = torso()
	var spin: float = absf(torso_body.angular_velocity.y) if torso_body != null else 0.0
	spin = minf(25.0, spin) if is_finite(spin) else 0.0
	_spin_momentum_rate = (_spin_momentum_rate + spin * 0.0004) * 0.965
	_spin_momentum = (_spin_momentum + _spin_momentum_rate) * 0.92
	if spin < 5.0:
		_spin_momentum *= 0.8 + 0.2 * (spin / 5.0)


## Original angular punch momentum right now (0 still, about 1.8 spinning hard, at most ~3.2).
func spin_momentum() -> float:
	return _spin_momentum


func _update_hurt_glow() -> void:
	if visual == null:
		return
	var health: HealthComponent = get_node_or_null(^"Health") as HealthComponent
	var hurt: float = 0.0
	if health != null and not health.is_dead and health.max_health() > 0.0:
		hurt = clampf(1.0 - health.current_health / health.max_health(), 0.0, 1.0)
	var on: bool = false
	if hurt > 0.0:
		var period: int = maxi(int(100.0 - 90.0 * hurt), HURT_BLINK_STEPS + 1)
		on = int(_clock / SOURCE_STEP) % period < HURT_BLINK_STEPS
	if on != _glowing:
		_glowing = on
		visual.set_glow((HURT_GLOW_FROZEN if frozen else HURT_GLOW) if on else Color.BLACK)


func _update_impact() -> void:
	var jolt: float = (head_velocity - _jolt_head_velocity).length()
	_jolt_head_velocity = head_velocity
	if carried:
		_carried_at = _clock
	if _head_hits_hard():
		_head_touched_at = _clock
	if dead or frozen:
		_impact_accum = 0.0
		return
	# Jolt stops a falling head within one step where the original's soft ODE contacts spread it over
	# several, so a knocked-out body merely crumpling over would read as a hard impact. Out cold, only
	# a body that flew (thrown, blown away, dropped) gets hurt by landing.
	var crumpling: bool = knockout_left > 0.0 and maxf(_fly_steps, _flight_before_touch) <= IMPACT_FLY_STEPS
	if jolt > IMPACT_JOLT and not crumpling and _clock - _carried_at >= IMPACT_AFTER_PICKUP \
			and _clock - _head_touched_at <= IMPACT_TOUCH_SECONDS and _clock - _pushed_at >= IMPACT_AFTER_PUSH \
			and _clock - _impact_sent_at > IMPACT_REPEAT:
		_impact_accum += jolt - IMPACT_JOLT
	elif _impact_accum > 0.0:
		var intensity: float = _impact_accum
		_impact_accum = 0.0
		_impact_sent_at = _clock
		head_impact.emit(intensity)


## The head touches the ground or a wall, or a part of another character that is flying fast.
func _head_hits_hard() -> bool:
	var state: PhysicsDirectBodyState3D = _states[Part.HEAD]
	for index: int in state.get_contact_count():
		var other: Object = state.get_contact_collider_object(index)
		if other is StaticBody3D:
			return true
		var owner_body: SpazBody = _spaz_of(other)
		if owner_body != null and owner_body != self and owner_body.can_cause_impact_damage():
			return true
	return false


func _spaz_of(other: Object) -> SpazBody:
	var node: Node = other as Node
	while node != null:
		if node is SpazBody:
			return node
		node = node.get_parent()
	return null


## Original: a body hurts what it hits only while flying fast (thrown or blown away).
func can_cause_impact_damage() -> bool:
	if _states.is_empty():
		return false
	var speed: Vector3 = _states[Part.TORSO].linear_velocity
	return speed.length_squared() > IMPACT_FLY_SPEED_SQUARED and _fly_steps > IMPACT_FLY_STEPS


## Spinning fast for 120 steps knocks a character out (N:2750-2766).
func _update_dizzy(spin: float, steps: float) -> void:
	_spin_smoothed = lerpf(spin, _spin_smoothed, pow(0.92, steps))
	_dizzy = _dizzy + steps if absf(_spin_smoothed) > 10.0 else maxf(0.0, _dizzy - 2.0 * steps)
	if _dizzy > 120.0:
		_dizzy = 0.0
		knock_out(1.6)


## Head, torso and limbs never move or spin too fast (N:2369-2416).
func _cap_speeds() -> void:
	var top: float = config.max_speed * config.max_speed
	if frozen and dead:
		top = 100.0
	var top_spin: float = config.max_spin * config.max_spin
	for index: int in Part.FOOT_L:
		if index == Part.PELVIS or index == Part.ROLLER:
			continue
		var state: PhysicsDirectBodyState3D = _states[index]
		var linear: float = state.linear_velocity.length_squared()
		if linear > top:
			state.linear_velocity *= top / linear
		var angular: float = state.angular_velocity.length_squared()
		if angular > top_spin:
			state.angular_velocity *= top_spin / angular


## The ball counts as feet. Once it is gone, the trunk lying on the ground does (spazfactory.py:141-155).
## Another character touching this one's head, torso, pelvis or ball with any of its parts, or null.
func _touched_by_character() -> SpazBody:
	for part: int in CORE_COUNT:
		var state: PhysicsDirectBodyState3D = _states[part]
		for index: int in state.get_contact_count():
			var other: SpazBody = SpazBody.of(state.get_contact_collider_object(index))
			if other != null and other != self and not other.dead and not other.carried and not carried:
				return other
	return null


## A character walking into this one leans its drive on it: balls pressing on each other only rub (a
## spinning ball climbs the other instead of pushing), and a runner's arms reach first, so the push is
## handed over directly, along the way the other walks while this one is ahead of it. Walking back
## against it cancels the push, so two characters walking into each other stay locked.
func _take_shove(other: SpazBody) -> void:
	var heading: Vector3 = Vector3(other._direction.x, 0.0, other._direction.y)
	var ahead: Vector3 = torso().global_position - other.torso().global_position
	ahead.y = 0.0
	if heading.length_squared() < 0.04 or ahead.length_squared() < 0.0001:
		return
	var drive: float = minf(1.0, heading.length()) * minf(1.0, other.balance / 100.0)
	heading = heading.normalized()
	var facing: float = heading.dot(ahead.normalized())
	var against: float = clampf(-Vector3(_direction.x, 0.0, _direction.y).dot(heading), 0.0, 1.0)
	if facing <= 0.3 or against >= 1.0:
		return
	# Pushed toward a speed rather than with a set force: a set force either stalls on the ball's hold or,
	# once the ball rolls, sends the body off as fast as the pusher walks.
	var goal: float = lerpf(config.shove_walk_speed, config.shove_run_speed, clampf(other.run_gas, 0.0, 1.0)) \
		* drive * facing * (1.0 - against)
	var along: float = _states[Part.TORSO].linear_velocity.dot(heading)
	var force: Vector3 = heading * clampf((goal - along) * config.shove_gain, 0.0, config.shove_force)
	if force == Vector3.ZERO:
		return
	PhysicsServer3D.body_apply_central_force(parts[Part.TORSO].get_rid(), force)
	PhysicsServer3D.body_apply_central_force(other.parts[Part.TORSO].get_rid(), -force * 0.5)


func _has_footing() -> bool:
	if _ball_size > 0.0:
		return _ball_contact()
	return _touches_ground(Part.TORSO) or _touches_ground(Part.PELVIS) or _touches_ground(Part.HEAD)


## Also notes ice below and walls beside the ball. Walls push it away (N:5848-5862).
func _ball_contact() -> bool:
	var state: PhysicsDirectBodyState3D = _states[Part.ROLLER]
	var grounded: bool = false
	var ice: bool = false
	_wall_push = Vector3.ZERO
	for index: int in state.get_contact_count():
		var other: StaticBody3D = state.get_contact_collider_object(index) as StaticBody3D
		if other == null:
			continue
		var normal: Vector3 = state.get_contact_local_normal(index)
		if absf(normal.y) < 0.6:
			_wall_push += Vector3(normal.x, 0.0, normal.z) * config.wall_kick
		else:
			grounded = true
			ice = ice or other.is_in_group(&"ice_surfaces")
	if grounded:
		_on_ice = ice
	var ice_grip: float = ice_friction * (1.0 if _direction != Vector2.ZERO else config.ice_stop_scale)
	var rough: float = ice_grip if _on_ice else (0.1 if _wall_push != Vector3.ZERO and not grounded else config.roller_friction)
	if not is_equal_approx(_grip.friction, rough):
		_grip.friction = rough
	if _wall_push != Vector3.ZERO:
		state.apply_central_force(_wall_push.limit_length(config.wall_kick))
	return grounded


func _touches_ground(part: int) -> bool:
	var state: PhysicsDirectBodyState3D = _states[part]
	for index: int in state.get_contact_count():
		if state.get_contact_collider_object(index) is StaticBody3D:
			return true
	return false


func _update_balance(out: bool, steps: float) -> void:
	if out:
		balance = 0.0
	elif footing:
		balance = minf(255.0, balance + (20.0 if balance < 235.0 else 1.0) * steps)
	elif balance > 100.0:
		balance -= 20.0 * steps
	else:
		balance = maxf(0.0, balance - (5.0 if balance > 10.0 else 1.0) * steps)


## Run gas and the filtered heading (N:2099-2220).
func _update_direction(wanted: Vector2, speed: float, steps: float) -> void:
	var previous: Vector2 = _direction
	var run: float = clampf(run_input, 0.0, 1.0) if is_finite(run_input) and not _on_ice else 0.0
	if is_holding():
		run_gas = maxf(0.0, run_gas - 0.05 * steps)
	if run > 0.0 and not is_holding() and wanted != Vector2.ZERO:
		var target: float = sqrt(run) * minf(1.0, wanted.length_squared() / 0.3)
		run_gas = lerpf(target, run_gas, pow(0.95 if target > run_gas else 0.5, steps))
	else:
		run_gas = maxf(0.0, run_gas - 0.02 * steps)
	if not footing:
		run_gas = maxf(0.0, run_gas - 0.05 * steps)
	if run > 0.05:
		var dot: float = wanted.dot(_direction)
		if dot < 0.0:
			wanted -= _direction * run_gas * dot
			# The original nudges exact zeros, which is what turns a straight reversal sideways (N:2122).
			wanted = Vector2(-0.001 if wanted.x == 0.0 else wanted.x, 0.001 if wanted.y == 0.0 else wanted.y)
		var length: float = wanted.length()
		var target_length: float = lerpf(length, 1.0, run_gas)
		if length > 0.0001:
			wanted *= target_length / length
		var smoothing: float = 0.975 * (0.9 + 0.1 * run_gas) * minf(1.0, speed * 0.5)
		_direction = wanted.lerp(_direction, pow(smoothing, steps))
		var mixed: float = _direction.length()
		if mixed > 0.0001:
			_direction *= target_length / mixed
	elif wanted == Vector2.ZERO:
		# Jolt's firm contacts stop a walk twice as fast as the original's soft ones, so ease out of it.
		_direction *= pow(config.walk_release, steps) * (1.0 - run_gas)
		if _direction.length_squared() < 0.0004:
			_direction = Vector2.ZERO
	else:
		# The same firm contacts would start a walk three times too fast.
		var pace: float = lerpf(wanted.length(), minf(_direction.length(), wanted.length()), pow(config.walk_start, steps))
		_direction = wanted.normalized() * pace
	var change: Vector2 = (_direction - previous) / steps
	_diff = change.lerp(_diff, pow(0.93, steps))
	_diff_soft = change.lerp(_diff_soft, pow(0.983, steps))


## Ball motor, brakes, suspension and size (N:3072-3290).
func _update_roller(velocity: Vector3, out: bool, moving: bool, steps: float) -> void:
	var walk_scale: float = 1.0
	var speed_scale: float = 1.0
	if footing:
		if velocity.y < 0.0:
			velocity.y *= 2.0
			walk_scale = 1.0 - velocity.y * config.downhill_boost
		else:
			speed_scale = maxf(0.0, 1.0 - velocity.y * config.uphill_slow)
			walk_scale = speed_scale
			velocity.y = 0.0
	var speed: float = velocity.length() * speed_scale
	_speed_smoothed = lerpf(speed, _speed_smoothed,
		pow(config.speed_smoothing_up if speed > _speed_smoothed else config.speed_smoothing_down, steps))
	var gear: float = minf(1.0, _speed_smoothed / maxf(0.01, config.gear_up_speed))
	var spin: float = walk_scale * walk_spin + gear * run_gas * run_spin_add
	if _on_ice:
		spin = config.ice_spin  # N:3146-3155
	var motor: RID = _joints[J_MOTOR]
	# Spin axis for travel d is up x d. Jolt reads motor speeds in the rolling ball's own axes, negated.
	var wheel: Vector3 = Vector3(_direction.y, 0.0, -_direction.x) * -spin * _states[Part.ROLLER].transform.basis.orthonormalized()
	for axis: int in 3:
		PhysicsServer3D.generic_6dof_joint_set_param(motor, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_MOTOR_TARGET_VELOCITY, wheel[axis])
	var strength: float = snappedf(minf(1.0, balance / 100.0), 0.05)
	# Standing still, the ball motor holds at zero speed with its full force, which a walker's equal force
	# cannot beat. Leaning on another character's body gives way, so characters push each other.
	var idle: bool = _direction.length() < 0.2
	var leaning: SpazBody = _touched_by_character()
	var give: float = config.pushed_hold_scale if idle and footing and leaning != null else 1.0
	if footing and leaning != null:
		_take_shove(leaning)
	strength = snappedf(strength * give, 0.05)
	var torque: float = strength * (config.ice_motor_force if _on_ice else config.motor_force)
	if torque != _last_motor:
		_last_motor = torque
		for axis: int in 3:
			PhysicsServer3D.generic_6dof_joint_set_param(motor, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_MOTOR_FORCE_LIMIT,
				torque)
	var brake: float = 0.0
	if frozen or dead:
		brake = 1.0
	elif footing and not out:
		var amount: float = minf(1.0, _direction.length() * 5.0)
		brake = (1.0 - amount * amount * amount) * (1.0 - run_gas) * config.brake_idle_scale * give
	brake = snappedf(brake, 0.02)
	var roller: RID = _joints[J_ROLLER]
	if brake != _last_brake:
		_last_brake = brake
		for axis: int in 3:
			PhysicsServer3D.generic_6dof_joint_set_param(roller, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_MOTOR_FORCE_LIMIT,
				config.brake_force * brake)
	var size: float = 0.0 if out else minf(1.0, _ball_size + 0.05 * steps)
	if size != _ball_size:
		_ball_size = size
		_roller_shape.radius = config.roller_radius * (0.1 + 0.9 * size)
		parts[Part.ROLLER].collision_layer = _core_layer if size > 0.0 else 0
		parts[Part.ROLLER].collision_mask = _core_mask if size > 0.0 else 0
	var jumping: bool = _jump_left > 0.0 and not out
	var gain: float = 0.0 if jumping else 1.0
	if gain != _roller_gain:
		_roller_gain = gain
		_set_linear(roller, config.roller_spring * (config.jump_spring_scale if jumping else Vector2.ONE))
	var offset: float = (1.0 - size) * 0.3 - (jump_push if jumping else 0.0)
	if not moving:
		offset -= sin(_breath) * config.breath_lift
	PhysicsServer3D.generic_6dof_joint_set_param(roller, 1, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_EQUILIBRIUM_POINT, offset)


## The invisible stand body the torso is pulled upright to (N:2874-3070).
## Starts a forward bow of the stance at `speed` rad/s; it springs back by itself. The feet stay put.
func nod_kick(speed: float) -> void:
	if is_finite(speed) and not dead and not is_limp():
		_nod_speed += speed


func _step_nod(dt: float) -> void:
	if not is_finite(dt) or dt <= 0.0 or dead or is_limp():
		nod = 0.0
		_nod_speed = 0.0
		return
	_nod_speed += (-nod * NOD_STIFFNESS - _nod_speed * NOD_DAMPING) * dt
	nod = clampf(nod + _nod_speed * dt, -NOD_MAX, NOD_MAX)


func _update_stand(torso_at: Transform3D, roller_state: PhysicsDirectBodyState3D, spin: float, moving: bool, steps: float) -> Transform3D:
	var ball_velocity: Vector3 = roller_state.linear_velocity
	_accel = ((ball_velocity - _previous_velocity) / steps).lerp(_accel, pow(0.9 if _on_ice else 0.7, steps))
	_previous_velocity = ball_velocity
	var magnitude: float = maxf(7.0, ball_velocity.length()) * 0.3
	var run_lean: float = 0.2 + 0.8 * run_gas
	var tilt: Vector2 = Vector2(clampf(_accel.x * magnitude, -0.9, 0.9), clampf(_accel.z * magnitude, -0.9, 0.9)) * run_lean
	var lean: float = config.lean_amount * (0.5 if is_holding() else 1.0)
	if _on_ice:
		magnitude = maxf(5.0, ball_velocity.length()) * 1.4  # N:2906-2918
		tilt = Vector2(clampf(_accel.x * magnitude, -1.0, 1.0), clampf(_accel.z * magnitude, -1.0, 1.0))
	else:
		var fast: float = minf(1.0, _speed_smoothed / 5.0)
		tilt += _diff * 10.0 * (1.0 - fast) + _diff_soft * 30.0 * fast
		lean *= 1.2
	tilt *= 0.0 if absf(spin) > 10.0 else lean
	if moving and _direction.length_squared() > 0.0001:
		_facing = Vector3(_direction.x, 0.0, _direction.y).normalized()
		_turn_left = 0.25
	elif _turn_left > 0.0 and not is_limp():
		_turn_left -= steps * SOURCE_STEP  # a short tap still brings the body all the way round
	else:
		var ahead: Vector3 = -torso_at.basis.z
		ahead.y = 0.0
		if ahead.distance_squared_to(_facing) > 0.0025 and ahead.length_squared() > 0.0001:
			_facing = ahead.normalized()
	var up: Vector3 = Vector3(tilt.x, 1.0, tilt.y).normalized()
	var behind: float = _body_facing.signed_angle_to(_facing, Vector3.UP)
	if is_finite(behind) and not is_limp() and config.body_turn_speed > 0.0:
		var most: float = config.body_turn_speed * steps * SOURCE_STEP
		_body_facing = _body_facing.rotated(Vector3.UP, clampf(behind, -most, most)).normalized()
	else:
		_body_facing = _facing
	var side: Vector3 = _body_facing.cross(up).normalized()
	var basis_now: Basis = Basis(side, up, side.cross(up))
	var height: float = roller_state.transform.origin.y + 0.2
	var stand_at: Transform3D = Transform3D(basis_now, Vector3(torso_at.origin.x, height, torso_at.origin.z))
	var sway: float = sin(_roll - PI) * lerpf(config.idle_sway, 0.09, run_gas)
	_step_nod(steps * SOURCE_STEP)
	var swayed: Basis = basis_now * Basis(Vector3.RIGHT, nod) * Basis(Vector3(0.0, 0.70710678, -0.70710678), sway)
	PhysicsServer3D.body_set_state(_stand, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(swayed, stand_at.origin))
	var missing: float = 1.0 - balance / 255.0
	var strength: float = (1.0 - missing * missing * missing * missing) * (config.stand_scale_holding if is_holding() else config.stand_scale)
	var drive: float = minf(1.0, _direction.length())
	var gain: Vector2 = Vector2(snappedf(strength * (0.6 + 0.4 * drive), 0.02), snappedf(strength * (0.3 + 0.7 * drive), 0.02))
	if gain != _last_stand_gain:
		_last_stand_gain = gain
		_set_angular(_joints[J_STAND], config.stand_angular * gain)
	return stand_at


## Feet chase a circle around the stand body while the ball rolls (P:336-505).
func _update_legs(stand_at: Transform3D, ball_spin: float, out: bool, steps: float) -> void:
	var flail: bool = not footing and balance <= 0.0 and not dead
	var mode: float = 0.0
	if flail:
		mode = -2.0
	elif not out and balance > 0.0:
		mode = snappedf(1.0 + run_gas, 0.1)
	if mode != _leg_mode:
		_leg_mode = mode
		for joint: int in [J_LEG_IK_L, J_LEG_IK_R]:
			if flail:
				_set_linear(_joints[joint], config.leg_ik_linear * Vector2(0.4, 0.2))
				_set_angular(_joints[joint], config.leg_ik_angular * 0.2)
			else:
				_set_linear(_joints[joint], config.leg_ik_linear * mode)
				_set_angular(_joints[joint], config.leg_ik_angular if mode > 0.0 else Vector2.ZERO)
	if mode == 0.0:
		return
	if flail:
		_roll = fposmod(_roll - 0.2 * steps, TAU)
		var swing: float = 0.22 * cos(_roll)
		_set_target(J_LEG_IK_L, _v(0.1, -0.3, swing))
		_set_target(J_LEG_IK_R, _v(-0.1, -0.3, -swing))
		return
	var stretch: float = minf(1.0, _direction.length() * 2.0)
	_roll = fposmod(_roll - lerpf(1.0, 0.8, run_gas) * 0.021 * maxf(ball_spin - 0.1, 0.0) * steps, TAU)
	var lift: float = stretch * 0.14 * sin(_roll)
	var base: float = -0.4 - (1.0 - stretch) * 0.2 + 0.055 * run_gas - (0.3 if _jump_left > 0.0 else 0.0)
	var stride: float = 0.22 * cos(_roll) * lerpf(1.0, 1.35, run_gas) * lerpf(config.idle_stride, 1.0, stretch)
	var to_pelvis: Transform3D = _states[Part.PELVIS].transform.affine_inverse() * stand_at
	_set_target(J_LEG_IK_L, to_pelvis * _v(config.step_separation, base + lift, stride))
	_set_target(J_LEG_IK_R, to_pelvis * _v(-config.step_separation, base - lift, -stride))


## Hands chase points in torso space (P:660-880).
func _update_arms(torso_at: Transform3D, out: bool, moving: bool) -> void:
	var left: Vector3 = _v(0.2, -0.1, 0.1)
	var right: Vector3 = _v(-0.2, -0.1, 0.1)
	var gain: Vector2 = Vector2.ZERO
	var other: Vector2 = Vector2.ZERO
	var holding: bool = is_holding()
	if holding:
		# Hands follow two points on the held body (P:620-655).
		gain = config.hold_hands
		var held_at: Transform3D = torso_at.affine_inverse() * _held.global_transform
		left = held_at * (_hold_handle + Vector3(-0.15, 0.0, 0.0))
		right = held_at * (_hold_handle + Vector3(0.15, 0.0, 0.0))
		var grip: float = _grip_width(_held)
		if grip > 0.0:
			# A held character part: the hands take its two sides as the holder sees them (a head turns
			# freely, so its own axes would send the hands anywhere), and reach harder. The original's
			# long drawn arms touch what they hold; the plush characters' short ones need the stretch.
			var centre: Vector3 = held_at * _grip_at(_held)
			left = centre + _v(grip, 0.0, 0.0)  # the left side is -x (see _v)
			right = centre + _v(-grip, 0.0, 0.0)
			gain = config.hold_hands * Vector2(config.hold_reach_scale, 1.0)
		other = gain
	elif _punch_age < 0.3 and not out:
		gain = Vector2(100.0, 1.0)
		other = Vector2(30.0, 0.1)
		var mirror: float = -1.0 if _punch_right else 1.0
		var fist: Vector3 = _v(0.4 * mirror, 0.0, -0.1)
		if _punch_age >= 0.08:
			var shoulder: Vector3 = torso_at * _v(0.15 * mirror, 0.14, 0.05)
			fist = torso_at.affine_inverse() * (shoulder + _facing * punch_extension + Vector3(0.0, 0.13, 0.0))
		var pulled: Vector3 = _v(-0.2 * mirror, 0.1, 0.0)
		left = pulled if _punch_right else fist
		right = fist if _punch_right else pulled
	elif not footing and balance <= 0.0 and not dead and not frozen:
		gain = Vector2(6.0, 0.01)
		other = gain
		var up: float = sin(_clock * -18.0) * 0.34
		var ahead: float = cos(_clock * -18.0) * 0.34
		left = _v(0.4, up + 0.6, ahead + 0.2)
		right = _v(-0.4, -up + 0.6, -ahead + 0.2)
	elif _pickup_age < PICKUP_REACH_SECONDS and not out and not frozen:
		# Original reach: both hands out in front, the left one higher, then a swipe inward.
		gain = PICKUP_GAIN
		other = gain
		left = _v(0.4, 0.5, 0.7)
		right = _v(-0.4, 0.2, 0.7)
		if _pickup_age >= PICKUP_SWIPE_SECONDS:
			left = _v(-0.1, 0.5, 0.7)
			right = _v(0.1, 0.2, 0.7)
	elif moving and not out:
		var blend: float = run_gas * run_gas
		var calm: float = 1.0 - run_gas
		gain = Vector2(snappedf(14.0 * blend + 0.5 * calm, 0.5), snappedf(0.08 * blend + 0.001 * calm, 0.005) + 0.001)
		other = gain
		var up: float = cos(_roll) * 0.2 * blend + sin(_roll) * 0.05 * calm
		var ahead: float = cos(_roll) * (0.3 * blend + config.arm_swing * calm)
		var low: float = -0.15 * blend - 0.1 * calm
		var front: float = 0.15 * blend + 0.1 * calm
		left = _v(0.2, low - up, front - ahead)
		right = _v(-0.2, low + up, front + ahead)
	var left_gain: Vector2 = other if _punch_right else gain
	var right_gain: Vector2 = gain if _punch_right else other
	if left_gain != _arm_gain:
		_arm_gain = left_gain
		_set_linear(_joints[J_ARM_IK_L], left_gain)
	if right_gain != _arm_gain_other:
		_arm_gain_other = right_gain
		_set_linear(_joints[J_ARM_IK_R], right_gain)
	if gain != Vector2.ZERO:
		_set_target(J_ARM_IK_L, left)
		_set_target(J_ARM_IK_R, right)
	if out != _neck_out:
		_neck_out = out
		_set_linear(_joints[J_NECK], config.neck_out_linear if out else config.neck_linear)
		_set_angular(_joints[J_NECK], config.neck_out_angular if out else config.neck_angular)


## The head turns to where the player steers before the body has come round, and looks around now and
## then while standing (P:882-930). Holding something, it tips back out of the arms' way.
func _update_head(torso_at: Transform3D, wanted: Vector2, out: bool, step: float) -> void:
	var turn: Vector3 = Vector3.ZERO
	if out:
		_look = Vector3.ZERO
		_look_left = config.look_pause.x
	elif wanted.length_squared() > 0.01:
		_look = Vector3.ZERO
		_look_left = config.look_pause.x
		var ahead: Vector3 = -torso_at.basis.z
		var heading: Vector2 = Vector2(ahead.x, ahead.z)
		if heading.length_squared() > 0.04:
			turn.y = clampf(-heading.angle_to(wanted), -config.turn_look, config.turn_look)
	elif is_holding() or _punch_age < PUNCH_SECONDS:
		# A glance turns the trunk a little, which would spoil the aim of a throw.
		_look = Vector3.ZERO
		_look_left = config.look_pause.x
	else:
		_look_left -= step
		if _look_left <= 0.0:
			_look_left = _rng.randf_range(config.look_pause.x, maxf(config.look_pause.x, config.look_pause.y))
			var back: bool = _look != Vector3.ZERO and _rng.randf() < 0.45
			_look = Vector3.ZERO if back else Vector3(_rng.randf_range(-0.12, 0.12),
				_rng.randf_range(0.4, 1.0) * config.look_yaw * (1.0 if _rng.randf() < 0.5 else -1.0), 0.0)
		turn = _look
	if is_holding():
		turn = Vector3(0.5, 0.0, 0.0)
	if not out and balance > 0.0 and absf(turn.y) > 0.05:
		# The neck alone drags the heavy head behind the body. Only its sideways spin is set, and only
		# while it looks aside: nodding is part of how a walk starts (measured, walk_t90).
		var state: PhysicsDirectBodyState3D = _states[Part.HEAD]
		var goal: Basis = torso_at.basis.orthonormalized() * Basis.from_euler(turn)
		var speed: float = config.head_speed if wanted.length_squared() > 0.01 else config.head_speed * 0.2
		var spin: Vector3 = state.angular_velocity
		spin.y = clampf(_spin_to(state.transform.basis, goal, minf(speed, 0.9 / maxf(step, 0.001))).y, -config.max_spin, config.max_spin)
		state.angular_velocity = spin
	if turn.distance_squared_to(_neck_turn) < 0.0004 or not _joints[J_NECK].is_valid():
		return
	_neck_turn = turn
	for axis: int in 3:
		# Jolt wants the negated angle; the joint runs from head to torso, so the signs cancel for x only.
		PhysicsServer3D.generic_6dof_joint_set_param(_joints[J_NECK], axis,
			PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_EQUILIBRIUM_POINT, turn[axis])


## The ankle springs are far too soft to keep the soles down, so the feet turn level on their own.
## Only their spin is set: each foot is a ball to the physics, so this moves nobody.
func _level_feet(out: bool, step: float) -> void:
	if out or frozen or balance <= 0.0:
		return
	var level: Basis = Basis.looking_at(_body_facing, Vector3.UP) if _body_facing.length_squared() > 0.01 and absf(_body_facing.y) < 0.9 else Basis.IDENTITY
	var stretch: float = minf(1.0, _direction.length() * 2.0)
	for left: bool in [true, false]:
		var phase: float = _roll if left else _roll + PI
		var toe: float = config.step_toe * stretch * (maxf(0.0, cos(phase)) - maxf(0.0, sin(phase)) * maxf(0.0, -cos(phase)) * 2.0)
		var state: PhysicsDirectBodyState3D = _states[Part.FOOT_L if left else Part.FOOT_R]
		# The foot's own axes: y to the toes, z up (tools/blender/ragdoll_parts.py).
		var goal: Basis = level * Basis(Vector3.RIGHT, toe - PI * 0.5)
		state.angular_velocity = _spin_to(state.transform.basis, goal, minf(config.foot_level_speed, 0.9 / maxf(step, 0.001)))


static func _spin_to(now: Basis, goal: Basis, rate: float) -> Vector3:
	var away: Quaternion = (goal * now.orthonormalized().inverse()).get_rotation_quaternion()
	if away.w < 0.0:
		away = -away
	var angle: float = away.get_angle()
	return away.get_axis() * angle * rate if is_finite(angle) and angle > 0.001 else Vector3.ZERO


# --- Joint helpers ----------------------------------------------------------------------------

## A zero spring must be switched off: Jolt treats zero stiffness as a rigid constraint.
func _set_linear(joint: RID, spring: Vector2) -> void:
	if not joint.is_valid():
		return
	var enabled: bool = spring.x > 0.0
	for axis: int in 3:
		if enabled:
			PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_STIFFNESS, spring.x)
			PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_DAMPING, spring.y)
		PhysicsServer3D.generic_6dof_joint_set_flag(joint, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_SPRING, enabled)


func _set_angular(joint: RID, spring: Vector2, side_extra: float = 0.0) -> void:
	if not joint.is_valid():
		return
	var enabled: bool = spring.x > 0.0
	for axis: int in 3:
		if enabled:
			var stiffness: float = spring.x + (side_extra if axis != 0 else 0.0)
			PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_STIFFNESS, stiffness)
			PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_DAMPING, spring.y)
		PhysicsServer3D.generic_6dof_joint_set_flag(joint, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_SPRING, enabled)


func _set_target(joint: int, point: Vector3) -> void:
	var target: Vector3 = _ik_rest[joint - J_LEG_IK_L] * point
	var rid: RID = _joints[joint]
	if not rid.is_valid() or not target.is_finite():
		return
	PhysicsServer3D.generic_6dof_joint_set_param(rid, 0, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_EQUILIBRIUM_POINT, target.x)
	PhysicsServer3D.generic_6dof_joint_set_param(rid, 1, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_EQUILIBRIUM_POINT, target.y)
	PhysicsServer3D.generic_6dof_joint_set_param(rid, 2, PhysicsServer3D.G6DOF_JOINT_LINEAR_SPRING_EQUILIBRIUM_POINT, target.z)


static func _bounded(velocity: Vector3) -> Vector3:
	return velocity.limit_length(MAX_SPEED) if velocity.is_finite() else Vector3.ZERO


# --- Construction -----------------------------------------------------------------------------

static func _turn(angle: float, axis: Vector3 = Vector3.RIGHT) -> Basis:
	return Basis(_v(axis.x, axis.y, axis.z).normalized(), angle)


## [joint, parent, child, rest turn of the child, anchor on parent, anchor on child] (N:879-1030, P:80-95).
static func _links() -> Array[Array]:
	var links: Array[Array] = [
		[J_PELVIS, Part.PELVIS, Part.TORSO, _turn(-0.4), _v(0.0, 0.09, 0.0), _v(0.0, -0.05, 0.05)],
		[J_NECK, Part.HEAD, Part.TORSO, Basis.IDENTITY, _v(0.0, -0.25, 0.0), _v(0.0, 0.2, 0.0)],
		[J_ROLLER, Part.TORSO, Part.ROLLER, Basis.IDENTITY, _v(0.0, -0.2, 0.0), Vector3.ZERO],
	]
	for left: bool in [true, false]:
		var side: float = 1.0 if left else -1.0
		var arm: int = Part.UPPER_ARM_L if left else Part.UPPER_ARM_R
		var leg: int = Part.UPPER_LEG_L if left else Part.UPPER_LEG_R
		var foot: int = Part.FOOT_L if left else Part.FOOT_R
		links.append([J_SHOULDER_L if left else J_SHOULDER_R, Part.TORSO, arm, _turn(2.0), _v(0.15 * side, 0.14, 0.0), _v(-0.02 * side, 0.0, -0.1)])
		links.append([J_ELBOW_L if left else J_ELBOW_R, arm, arm + 1, _turn(-1.7), _v(0.0, 0.0, 0.07), _v(0.0, 0.0, -0.08)])
		links.append([J_HIP_L if left else J_HIP_R, Part.PELVIS, leg, _turn(0.5, Vector3(1.0, -0.2 * side, -0.2 * side)), _v(0.1 * side, -0.01, 0.0), _v(0.0, 0.0, -0.05)])
		links.append([J_KNEE_L if left else J_KNEE_R, leg, leg + 1, _turn(PI * 0.5 if left else 1.0), _v(0.0, 0.0, 0.05), _v(0.0, 0.0, -0.05)])
		# The original pins each foot twice, 0.1 apart, to make a hinge. One joint midway is equal.
		links.append([J_FOOT_L if left else J_FOOT_R, leg + 1, foot, Basis.IDENTITY, _v(0.05 * side, 0.05, 0.05), _v(0.05 * side, -0.04, 0.0)])
	return links


## Part transforms relative to the torso, standing with every joint at rest.
static func _rest_pose() -> Array[Transform3D]:
	var pose: Array[Transform3D] = []
	pose.resize(PART_NAMES.size())
	pose[Part.TORSO] = Transform3D.IDENTITY  # R:79-88
	pose[Part.HEAD] = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.45, 0.0))
	pose[Part.ROLLER] = Transform3D(Basis.IDENTITY, Vector3(0.0, -0.2, 0.0))
	var pelvis_turn: Basis = _turn(0.4)
	pose[Part.PELVIS] = Transform3D(pelvis_turn, pose[Part.TORSO] * _v(0.0, -0.05, 0.05) - pelvis_turn * _v(0.0, 0.09, 0.0))
	for link: Array in _links():
		if link[2] as int >= CORE_COUNT:
			var joint_at: Transform3D = pose[link[1] as int] * Transform3D(link[3] as Basis, link[4] as Vector3)
			pose[link[2] as int] = joint_at * Transform3D(Basis.IDENTITY, -(link[5] as Vector3))
	return pose


func _build_bodies() -> void:
	var c: SpazBodyConfig = config
	var shin: float = c.lower_leg_span - 2.0 * c.ankle_radius
	_roller_shape = SphereShape3D.new()
	_roller_shape.radius = c.roller_radius
	var pelvis_box: BoxShape3D = BoxShape3D.new()
	pelvis_box.size = c.pelvis_size
	var upper_arm: Shape3D = _capsule(c.arm_radius, c.upper_arm_length)
	var lower_arm: Shape3D = _capsule(c.arm_radius, c.lower_arm_length)
	var thigh: Shape3D = _capsule(c.thigh_radius, c.thigh_length)
	var lower_leg: Shape3D = _capsule(c.ankle_radius, shin)
	var foot: Shape3D = _sphere(c.foot_radius)
	# The mass shape is separate from the collision shape (N:751, 1473-1506).
	var shapes: Array[Shape3D] = [_sphere(c.head_radius), _sphere(c.torso_radius), pelvis_box, _roller_shape,
		upper_arm, lower_arm, upper_arm, lower_arm, thigh, lower_leg, thigh, lower_leg, foot, foot]
	var arm_mass: Vector4 = _capsule_mass(c.arm_radius, 0.16, c.limb_density)
	var thigh_mass: Vector4 = _capsule_mass(0.05, 0.12, c.limb_density)
	var shin_mass: Vector4 = _capsule_mass(0.07, 0.12, c.limb_density)
	var foot_mass: Vector4 = _sphere_mass(c.foot_radius, c.foot_density)
	var masses: Array[Vector4] = [_sphere_mass(0.28, c.head_density), _sphere_mass(0.2, c.torso_density),
		_box_mass(Vector3(0.25, 0.16, 0.16), c.pelvis_density), _sphere_mass(0.3, c.roller_density),
		arm_mass, arm_mass, arm_mass, arm_mass, thigh_mass, shin_mass, thigh_mass, shin_mass, foot_mass, foot_mass]
	var slick: PhysicsMaterial = PhysicsMaterial.new()
	slick.friction = c.body_friction
	var limb: PhysicsMaterial = PhysicsMaterial.new()
	limb.friction = c.arm_friction
	_grip = PhysicsMaterial.new()
	_grip.friction = c.roller_friction
	_grip.rough = true  # The ball decides, whatever the floor's own friction is.
	var pieces: Array[Array] = []
	var base: Transform3D = Transform3D(global_basis.orthonormalized(), global_position)
	_facing = -base.basis.z
	_body_facing = _facing
	var pose: Array[Transform3D] = _rest_pose()
	for index: int in PART_NAMES.size():
		var body: RigidBody3D = RigidBody3D.new()
		body.name = PART_NAMES[index]
		body.top_level = true
		body.can_sleep = false
		body.collision_layer = _core_layer if index < CORE_COUNT else _limb_layer
		body.collision_mask = _core_mask if index < CORE_COUNT else _limb_mask
		body.mass = masses[index].w
		body.inertia = Vector3(masses[index].x, masses[index].y, masses[index].z)
		body.center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
		body.linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		body.angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
		body.linear_damp = 0.0
		body.angular_damp = 0.0
		var arm: bool = index >= Part.UPPER_ARM_L and index <= Part.LOWER_ARM_R
		body.physics_material_override = _grip if index == Part.ROLLER else (limb if arm else slick)
		var collision: CollisionShape3D = CollisionShape3D.new()
		collision.shape = shapes[index]
		if shapes[index] is CapsuleShape3D:
			collision.basis = Basis(Vector3.RIGHT, PI * 0.5)
		body.add_child(collision)
		if graybox and index != Part.ROLLER:
			pieces.append([index, shapes[index], collision.transform])
		add_child(body)
		body.global_transform = base * pose[index]
		parts.append(body)
		_states.append(PhysicsServer3D.body_get_direct_state(body.get_rid()))
	if not pieces.is_empty():
		visual = get_node_or_null(^"Visuals/BodyMesh") as SpazVisual
		if visual == null:
			visual = SpazVisual.new()
			visual.name = &"BodyMesh"
			add_child(visual)
		_graybox_pieces = pieces
		visual.spans = _limb_spans()
		visual.pelvis_sway = config.drawn_pelvis_sway
		_show_model()
	for index: int in CORE_COUNT:
		PhysicsServer3D.body_set_max_contacts_reported(parts[index].get_rid(), 4 if index == Part.ROLLER else 2)
	for index: int in parts.size():
		for other: int in mini(index, CORE_COUNT):
			parts[index].add_collision_exception_with(parts[other])
	_stand = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(_stand, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_space(_stand, get_world_3d().space)
	PhysicsServer3D.body_set_collision_layer(_stand, 0)
	PhysicsServer3D.body_set_collision_mask(_stand, 0)
	PhysicsServer3D.body_set_state(_stand, PhysicsServer3D.BODY_STATE_TRANSFORM, base * pose[Part.TORSO])


## Upper limb -> [inner part, anchor on it, outer part, anchor on it, own inner end, own outer end].
static func _limb_spans() -> Dictionary[int, Array]:
	var spans: Dictionary[int, Array] = {}
	for link: Array in _links():
		if not SPANS.has(link[0] as int):
			continue
		var limb: int = SPANS[link[0] as int]
		var span: Array = spans.get_or_add(limb, [0, Vector3.ZERO, 0, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
		if link[2] as int == limb:
			span[0] = link[1]
			span[1] = link[4]
			span[4] = link[5]
		else:
			span[2] = link[2]
			span[3] = link[5]
			span[5] = link[4]
	return spans


## Where a standing character's arms are drawn, seen from its torso, for pictures without bodies (ThemePicker).
## `torso` and `pelvis` are the model's trunk meshes, `belly` the pelvis seen from the torso.
static func standing_arms(torso: Mesh, pelvis: Mesh, belly: Transform3D) -> Dictionary[int, Transform3D]:
	if torso == null or pelvis == null or not belly.is_finite():
		return {}
	var trunk: PackedVector3Array = SpazVisual.measure_trunk([[Part.TORSO, torso, Transform3D.IDENTITY], [Part.PELVIS, pelvis, Transform3D.IDENTITY]], belly)
	return SpazVisual.arms_at(_rest_pose(), _limb_spans(), trunk)


## Lets go of the joined models kept for reuse. Call it after a change of ModelQuality, or the versions
## no longer shown stay in memory; those still in use are joined again when the next character needs them.
static func forget_looks() -> void:
	_looks.clear()


## Draws the model's parts on their bodies, or the graybox shapes without a model.
func _show_model() -> void:
	if visual == null:
		return
	var look: Resource = model if model != null else config
	if _looks.has(look):
		var ready: Array = _looks[look]
		visual.trunk = ready[2]
		visual.pelvis_rest = ready[3]
		visual.foot_out = ready[4]
		visual.setup(parts, parts[Part.TORSO], ready[0] as ArrayMesh, body_color if model == null else Color.WHITE, ready[1] as Texture2D)
		_show_theme()
		return
	var pieces: Array[Array] = []
	var albedo: Texture2D = null
	var foot_out: float = 0.0
	var belly: Transform3D = _rest_pose()[Part.PELVIS]
	var source: Node = model.instantiate() if model != null else null
	if source != null:
		# Where the model was cut, so that the waist closes exactly.
		var torso_node: Node3D = source.find_child("Torso", true, false) as Node3D
		var pelvis_node: Node3D = source.find_child("Pelvis", true, false) as Node3D
		if torso_node != null and pelvis_node != null:
			belly = torso_node.transform.affine_inverse() * pelvis_node.transform
		for node: Node in source.find_children("*", "MeshInstance3D", true, false):
			var index: int = PART_NAMES.find(StringName(node.name))
			var shape: Mesh = (node as MeshInstance3D).mesh
			if index < 0 or shape == null:
				continue
			pieces.append([index, shape, Transform3D.IDENTITY])
			if index == Part.FOOT_R:
				foot_out = shape.get_aabb().get_center().x
			var paint: BaseMaterial3D = shape.surface_get_material(0) as BaseMaterial3D
			if paint != null and albedo == null:
				albedo = paint.albedo_texture
		source.free()
	if pieces.is_empty():
		for piece: Array in _graybox_pieces:
			pieces.append([piece[0], _mesh_for(piece[1] as Shape3D), piece[2]])
	_looks[look] = [SpazVisual.join(pieces), albedo,
		SpazVisual.measure_trunk(pieces, belly) if albedo != null else PackedVector3Array(), belly, foot_out]
	_show_model()


func _show_theme() -> void:
	if is_instance_valid(visual):
		visual.set_theme(theme if model != null else null, model.resource_path if model != null else "")


func _build_joints() -> void:
	var c: SpazBodyConfig = config
	_joints.resize(J_ARM_IK_R + 1)
	var identity: Transform3D = Transform3D.IDENTITY
	for link: Array in _links():
		_joints[link[0] as int] = _joint(link[1] as int, Transform3D(link[3] as Basis, link[4] as Vector3),
			link[2] as int, Transform3D(Basis.IDENTITY, link[5] as Vector3))
	_set_linear(_joints[J_NECK], c.neck_linear)
	_set_angular(_joints[J_NECK], c.neck_angular)
	_set_linear(_joints[J_ROLLER], c.roller_spring)
	_set_motor(_joints[J_ROLLER], 0.0)
	_spring_limbs(Vector2.ONE, Vector2.ONE)
	var torso_rid: RID = parts[Part.TORSO].get_rid()
	_joints[J_STAND] = _raw_joint(torso_rid, identity, _stand, identity)
	_set_angular(_joints[J_STAND], c.stand_angular * c.stand_scale)
	var ball: RigidBody3D = parts[Part.ROLLER]
	_joints[J_MOTOR] = _raw_joint(ball.get_rid(), Transform3D.IDENTITY, RID(), Transform3D(ball.global_basis.orthonormalized(), ball.global_position))
	_set_motor(_joints[J_MOTOR], c.motor_force)
	var leg_rest: Basis = _turn(1.0)
	for left: bool in [true, false]:
		_joints[J_LEG_IK_L if left else J_LEG_IK_R] = _joint(Part.PELVIS, Transform3D(leg_rest, Vector3.ZERO),
			Part.LOWER_LEG_L if left else Part.LOWER_LEG_R, Transform3D(Basis.IDENTITY, _v(0.0, 0.0, 0.05)))
	for left: bool in [true, false]:
		_joints[J_ARM_IK_L if left else J_ARM_IK_R] = _joint(Part.TORSO, identity,
			Part.LOWER_ARM_L if left else Part.LOWER_ARM_R, Transform3D(Basis.IDENTITY, _v(0.0, 0.0, 0.07)))
	_ik_rest = [leg_rest.inverse(), leg_rest.inverse(), Basis.IDENTITY, Basis.IDENTITY]


## Pelvis and limb springs, times a scale on stiffness and damping.
func _spring_limbs(linear: Vector2, angular: Vector2) -> void:
	var c: SpazBodyConfig = config
	var table: Array[Array] = [
		[J_PELVIS, c.pelvis_linear, c.pelvis_angular],
		[J_SHOULDER_L, c.upper_arm_linear, c.upper_arm_angular], [J_SHOULDER_R, c.upper_arm_linear, c.upper_arm_angular],
		[J_ELBOW_L, c.lower_arm_linear, c.lower_arm_angular], [J_ELBOW_R, c.lower_arm_linear, c.lower_arm_angular],
		[J_HIP_L, c.upper_leg_linear, c.upper_leg_angular], [J_HIP_R, c.upper_leg_linear, c.upper_leg_angular],
		[J_KNEE_L, c.lower_leg_linear, c.lower_leg_angular], [J_KNEE_R, c.lower_leg_linear, c.lower_leg_angular],
		[J_FOOT_L, c.foot_linear * 2.0, c.foot_angular], [J_FOOT_R, c.foot_linear * 2.0, c.foot_angular]]
	for row: Array in table:
		var joint: RID = _joints[row[0] as int]
		var extra: float = 2.0 * c.foot_linear.x * 0.05 * 0.05 if (row[0] as int) in [J_FOOT_L, J_FOOT_R] else 0.0
		_set_linear(joint, (row[1] as Vector2) * linear)
		_set_angular(joint, (row[2] as Vector2) * angular, extra)


func _joint(a: int, frame_a: Transform3D, b: int, frame_b: Transform3D) -> RID:
	return _raw_joint(parts[a].get_rid(), frame_a, parts[b].get_rid(), frame_b)


func _raw_joint(a: RID, frame_a: Transform3D, b: RID, frame_b: Transform3D) -> RID:
	var joint: RID = PhysicsServer3D.joint_create()
	_frame_joint(joint, a, frame_a, b, frame_b)
	return joint


func _frame_joint(joint: RID, a: RID, frame_a: Transform3D, b: RID, frame_b: Transform3D) -> void:
	PhysicsServer3D.joint_make_generic_6dof(joint, a, frame_a, b, frame_b)
	for axis: int in 3:
		PhysicsServer3D.generic_6dof_joint_set_flag(joint, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_LIMIT, false)
		PhysicsServer3D.generic_6dof_joint_set_flag(joint, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, false)


func _set_motor(joint: RID, force: float) -> void:
	for axis: int in 3:
		PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_MOTOR_TARGET_VELOCITY, 0.0)
		PhysicsServer3D.generic_6dof_joint_set_param(joint, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_MOTOR_FORCE_LIMIT, force)
		PhysicsServer3D.generic_6dof_joint_set_flag(joint, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_MOTOR, true)


static func _sphere(radius: float) -> SphereShape3D:
	var shape: SphereShape3D = SphereShape3D.new()
	shape.radius = radius
	return shape


## `length` leaves out the round caps, as in the original.
static func _capsule(radius: float, length: float) -> CapsuleShape3D:
	var shape: CapsuleShape3D = CapsuleShape3D.new()
	shape.radius = radius
	shape.height = length + 2.0 * radius
	return shape


static func _mesh_for(shape: Shape3D) -> Mesh:
	if shape is SphereShape3D:
		var ball: SphereMesh = SphereMesh.new()
		ball.radius = (shape as SphereShape3D).radius
		ball.height = ball.radius * 2.0
		ball.radial_segments = 12
		ball.rings = 6
		return ball
	if shape is CapsuleShape3D:
		var rod: CapsuleMesh = CapsuleMesh.new()
		rod.radius = (shape as CapsuleShape3D).radius
		rod.height = (shape as CapsuleShape3D).height
		rod.radial_segments = 8
		rod.rings = 2
		return rod
	var box: BoxMesh = BoxMesh.new()
	box.size = (shape as BoxShape3D).size
	return box


## x, y, z principal inertia and w mass, matching ODE's dMassSet* formulas.
static func _sphere_mass(radius: float, density: float) -> Vector4:
	var mass: float = 4.0 / 3.0 * PI * pow(radius, 3.0) * density * FULL_DENSITY
	var inertia: float = 0.4 * mass * radius * radius
	return Vector4(inertia, inertia, inertia, mass)


static func _box_mass(size: Vector3, density: float) -> Vector4:
	var mass: float = size.x * size.y * size.z * density * FULL_DENSITY
	return Vector4(size.y * size.y + size.z * size.z, size.x * size.x + size.z * size.z, size.x * size.x + size.y * size.y, 12.0) * (mass / 12.0)


static func _capsule_mass(radius: float, length: float, density: float) -> Vector4:
	var rod: float = PI * radius * radius * length * density * FULL_DENSITY
	var caps: float = 4.0 / 3.0 * PI * pow(radius, 3.0) * density * FULL_DENSITY
	var across: float = rod * (0.25 * radius * radius + length * length / 12.0) \
		+ caps * (0.4 * radius * radius + 0.375 * radius * length + 0.25 * length * length)
	return Vector4(across, across, (rod * 0.5 + caps * 0.4) * radius * radius, rod + caps)
