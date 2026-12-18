class_name CarryComponent
extends Node3D
## The position of this node is the character's overhead carry point.

signal held_changed(body: RigidBody3D)

enum Action { GRAB, BOMB, THROW }

const DEFAULT_BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const CHARACTER_LAYER: int = 1 << 2
const GRAB_MASK: int = CHARACTER_LAYER | (1 << 3) | (1 << 4)
## A standing character that is grabbed goes limp for at least this long after release.
const GRABBED_AWAKE_KNOCKOUT_SECONDS: float = 0.5
const MAX_SPEED: float = WeaponResource.MAX_IMPULSE
const MAX_YAW_SPEED: float = 24.0
const MAX_INHERIT_RATIO: float = 4.0
const HOLDER_META: StringName = &"bombgame_carry_owner"
## Any RigidBody3D in this group can be picked up and thrown like a bomb (flags, props).
const GRABBABLE_GROUP: StringName = &"grabbable"
## Grab queries see grabbable props on the bomb layer.
const GRABBABLE_LAYER: int = 1 << 4

@export var bomb_scene: PackedScene = DEFAULT_BOMB
@export var spin_inherit_ratio: float = 1.0

@onready var _actor: CharacterBody3D = get_parent() as CharacterBody3D
@onready var _movement: MovementComponent = get_node_or_null("../Movement") as MovementComponent
@onready var _health: HealthComponent = get_node_or_null("../Health") as HealthComponent
@onready var _ragdoll: RagdollComponent = get_node_or_null("../Ragdoll") as RagdollComponent
@onready var _status: StatusComponent = get_node_or_null("../Status") as StatusComponent

var _drop_pending: bool = false
var _held: RigidBody3D
var _held_ragdoll: RagdollComponent
var _owned_bombs: Array[BombBase] = []
var _was_frozen: bool
var _freeze_mode: RigidBody3D.FreezeMode
var _ignore_actor: bool
var _ignore_held: bool
var _last_yaw: float
var _yaw_speed: float
var _held_seconds: float = 0.0
var _back_lob: bool = false
var _query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
## Escape from a holder: presses counted against the current holder.
var _struggle_holder: WeakRef
var _struggle_presses: int = 0
var _sweep: PhysicsTestMotionParameters3D = PhysicsTestMotionParameters3D.new()
var _control: ControlSource
var _fallback_control: ControlSource


func _ready() -> void:
	if not _usable(_actor):
		set_physics_process(false)
		set_process_input(false)
		return
	_last_yaw = _actor.global_rotation.y
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = _grab_radius()
	_query.shape = sphere
	_query.collision_mask = GRAB_MASK
	_query.exclude = [_actor.get_rid()]
	EventBus.entity_hit.connect(_on_entity_hit)
	EventBus.entity_fell_out.connect(_on_entity_fell_out)
	if _usable(_movement):
		_movement.control_changed.connect(_bind_control)
	_bind_control(_source())


func _exit_tree() -> void:
	_detach()


## Lets players grab and throw `body`. It joins the grab query's layer; returns false if unusable.
static func register_grabbable(body: RigidBody3D) -> bool:
	if not is_instance_valid(body) or body.is_queued_for_deletion():
		return false
	body.add_to_group(GRABBABLE_GROUP)
	body.collision_layer |= GRABBABLE_LAYER
	return true


static func unregister_grabbable(body: RigidBody3D) -> void:
	if is_instance_valid(body):
		body.remove_from_group(GRABBABLE_GROUP)


func held_body() -> RigidBody3D:
	return _held if _usable(_held) else null


func request_throw() -> bool:
	if not _can_act() or not _usable(_held) or _drop_pending:
		return false
	_commit.call_deferred(Action.THROW)
	return true


func _input(event: InputEvent) -> void:
	if event.is_echo():
		return
	if _holder() != null:
		var held_source: ControlSource = _source()
		for action: StringName in STRUGGLE_ACTIONS:
			if held_source.is_event_press(event, action):
				_struggle(action)
				break
		return
	if not _can_act():
		return
	var source: ControlSource = _source()
	if _handle_press(source.is_event_press(event, ControlSource.GRAB),
			source.is_event_press(event, ControlSource.BOMB), source.is_event_press(event, ControlSource.PUNCH)):
		get_viewport().set_input_as_handled()


## Pushed presses (AI, touch) take the same path as device events.
func _on_control_pressed(action: StringName) -> void:
	if _holder() != null:
		if STRUGGLE_ACTIONS.has(action):
			_struggle(action)
		return
	if _can_act():
		_handle_press(action == ControlSource.GRAB, action == ControlSource.BOMB, action == ControlSource.PUNCH)


const STRUGGLE_ACTIONS: Array[StringName] = [
	ControlSource.PUNCH, ControlSource.JUMP, ControlSource.RUN, ControlSource.GRAB, ControlSource.BOMB,
]


## The carry component holding this character, or null when nobody is.
func _holder() -> CarryComponent:
	if not _usable(_ragdoll) or not _ragdoll.is_carried():
		return null
	var body: RigidBody3D = _ragdoll.get_physics_body()
	if not _usable(body) or not body.has_meta(HOLDER_META):
		return null
	var ref: WeakRef = body.get_meta(HOLDER_META) as WeakRef
	var holder: CarryComponent = ref.get_ref() as CarryComponent if ref != null else null
	return holder if _usable(holder) and holder != self and holder.held_body() == body else null


## A held character that is awake fights back: a punch hits the holder and knocks it out (it drops
## what it holds when hit), other presses add up until it lets go.
func _struggle(action: StringName) -> void:
	var holder: CarryComponent = _holder()
	if holder == null or _ragdoll.is_knocked_out() or (_usable(_health) and _health.is_dead) \
			or (_usable(_status) and _status.is_frozen()):
		return
	if _struggle_holder == null or _struggle_holder.get_ref() != holder:
		_struggle_holder = weakref(holder)
		_struggle_presses = 0
	var feel: FeelConfig = _feel()
	if action == ControlSource.PUNCH:
		_struggle_presses = 0
		holder.knock_out_by(_actor, feel)
		return
	_struggle_presses += 1
	if _struggle_presses >= maxi(1, feel.held_escape_presses):
		_struggle_presses = 0
		holder.let_go()


## Struggle result: drop the held body at the next physics step, no throw.
func let_go() -> void:
	if _usable(_held):
		_drop_pending = true


## Punched by the character this component holds: take a standing punch and go down.
func knock_out_by(attacker: Node3D, feel: FeelConfig) -> void:
	if not _usable(_actor):
		return
	_drop_pending = true
	EventBus.publish_punch(attacker)
	EventBus.publish_entity_hit(_actor, clampf(feel.punch_damage, 0.0, PunchComponent.MAX_DAMAGE_OR_STUN),
		clampf(feel.punch_base_stun, 0.0, PunchComponent.MAX_DAMAGE_OR_STUN), attacker, PunchComponent.PUNCH_WEAPON_ID)
	var seconds: float = feel.held_punch_knockout_seconds
	if _usable(_ragdoll) and is_finite(seconds) and seconds > 0.0 and (not _usable(_health) or not _health.is_dead):
		_ragdoll.knock_down(minf(seconds, 10.0))


func _handle_press(grab: bool, bomb: bool, punch: bool) -> bool:
	if _usable(_held) and (grab or bomb or punch):
		# Original pro trick: keep the bomb button down and throw with another button.
		var lob: bool = not bomb and _source().is_held(ControlSource.BOMB)
		if request_throw():
			_back_lob = lob
			return true
	elif not _usable(_held) and (grab or bomb):
		_commit.call_deferred(Action.GRAB if grab else Action.BOMB)
		return true
	return false


func _source() -> ControlSource:
	if _usable(_movement):
		return _movement.control
	if _fallback_control == null:
		_fallback_control = ControlSource.for_seat(1)
	return _fallback_control


func _bind_control(source: ControlSource) -> void:
	if _control != null and _control.action_pressed.is_connected(_on_control_pressed):
		_control.action_pressed.disconnect(_on_control_pressed)
	_control = source
	if _control != null:
		_control.action_pressed.connect(_on_control_pressed)


func _physics_process(delta: float) -> void:
	if not _usable(_actor) or not is_finite(delta) or delta <= 0.0:
		return
	var yaw: float = _actor.global_rotation.y
	if not is_finite(yaw) or not global_position.is_finite():
		_release(false)
		return
	_yaw_speed = clampf(angle_difference(_last_yaw, yaw) / maxf(delta, 0.0001), -MAX_YAW_SPEED, MAX_YAW_SPEED)
	_last_yaw = yaw
	_held_seconds = minf(_held_seconds + minf(delta, 0.1), 60.0)

	var drop: bool = _drop_pending
	_drop_pending = false
	if not _can_act() or drop:
		_release(false)
		return
	if is_instance_valid(_held) and (not _usable(_held) or not _held_is_available() or not _move_to_grip(_held)):
		_release(false)


func _commit(action: Action) -> void:
	# Leave the input dispatch before changing a physics body or publishing the hold.
	if not _usable(self) or not _can_act() or _drop_pending or not global_position.is_finite():
		return
	if _usable(_held):
		_release(_held_is_available() and _move_to_grip(_held))
		return

	if is_instance_valid(_held):
		_release(false)
		if not _can_act():
			return
	match action:
		Action.GRAB:
			_grab_nearest()
		Action.BOMB:
			_spawn_bomb()


func _grab_nearest() -> void:
	(_query.shape as SphereShape3D).radius = _grab_radius()
	var forward: Vector3 = _forward()
	var center: Vector3 = _actor.global_position + forward * 0.30 + Vector3.UP * 0.05
	_query.transform = Transform3D(Basis.IDENTITY, center)
	var nearest: RigidBody3D
	var awake: RagdollComponent
	var best_distance: float = INF
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(_query, 32):
		var standing: CharacterBody3D = hit.get("collider") as CharacterBody3D
		if _usable(standing):
			var rig: RagdollComponent = _grabbable_awake(standing)
			var gap: float = center.distance_squared_to(standing.global_position)
			if _usable(rig) and gap < best_distance:
				best_distance = gap
				awake = rig
				nearest = null
			continue
		var collider: RigidBody3D = hit.get("collider") as RigidBody3D
		if not _usable(collider):
			continue
		var target_ragdoll: RagdollComponent = collider.get_parent() as RagdollComponent
		var target: RigidBody3D = collider
		if _usable(target_ragdoll):
			target = target_ragdoll.get_physics_body()
		elif not (collider is BombBase or collider.is_in_group(GRABBABLE_GROUP)):
			continue
		if not _usable(target) or not _available(target) or not _grip_clear(target):
			continue
		var distance: float = center.distance_squared_to(collider.global_position)
		if distance < best_distance:
			best_distance = distance
			nearest = target
			awake = null
	if _usable(awake):
		# The original lets players grab anyone who is not invincible. Standing targets go limp.
		awake.knock_down(GRABBED_AWAKE_KNOCKOUT_SECONDS)
		if awake.activate_now():
			nearest = awake.get_physics_body()
	if _usable(nearest):
		_attach(nearest)


func _grabbable_awake(standing: CharacterBody3D) -> RagdollComponent:
	if standing == _actor:
		return null
	var rig: RagdollComponent = standing.get_node_or_null("Ragdoll") as RagdollComponent
	var health: HealthComponent = standing.get_node_or_null("Health") as HealthComponent
	if not _usable(rig) or rig.is_ragdolled() or not _usable(health) or health.is_dead or health.is_invincible():
		return null
	return rig


func _spawn_bomb() -> void:
	var live: Array[BombBase] = []
	for owned: Variant in _owned_bombs:
		if is_instance_valid(owned) and _usable(owned as Node) and (owned as BombBase)._can_explode():
			live.append(owned as BombBase)
	_owned_bombs = live
	var capacity: int = _status.bomb_capacity() if _usable(_status) else 1
	if _owned_bombs.size() >= capacity:
		return
	var scene: PackedScene = _status.next_bomb_scene() if _usable(_status) else null
	if not is_instance_valid(scene):
		scene = bomb_scene
	if not is_instance_valid(scene):
		return
	var instance: Node = scene.instantiate()
	var bomb: BombBase = instance as BombBase
	if not is_instance_valid(bomb):
		if is_instance_valid(instance):
			instance.free()
		return
	var parent: Node = _actor.get_parent()
	var collision: CollisionShape3D = bomb.get_node_or_null("Collision") as CollisionShape3D
	if not _usable(parent) or not is_instance_valid(collision) or not is_instance_valid(collision.shape):
		bomb.free()
		return
	var space_query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	space_query.shape = collision.shape
	space_query.transform = Transform3D(Basis.IDENTITY, global_position)
	space_query.collision_mask = bomb.collision_mask
	space_query.exclude = [_actor.get_rid()]
	if not get_world_3d().direct_space_state.intersect_shape(space_query, 1).is_empty():
		bomb.free()
		return
	# Enter the tree at the grip so the fuse and physics start from the same position.
	bomb.top_level = true
	bomb.position = global_position
	bomb.source = _actor
	parent.add_child(bomb)
	if not _usable(bomb):
		return
	_owned_bombs.append(bomb)
	if _usable(_status):
		_status.consume_bomb(scene)
	_attach(bomb)


func _attach(body: RigidBody3D) -> void:
	if not _usable(body):
		return
	var rag: RagdollComponent = body.get_parent() as RagdollComponent
	if _usable(rag) and not rag.set_carried(true):
		return
	_held = body
	_held_ragdoll = rag
	_was_frozen = body.freeze
	_freeze_mode = body.freeze_mode
	_ignore_actor = not body.get_collision_exceptions().has(_actor)
	_ignore_held = not _actor.get_collision_exceptions().has(body)
	if _ignore_actor:
		body.add_collision_exception_with(_actor)
	if _ignore_held:
		_actor.add_collision_exception_with(body)
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	body.linear_velocity = Vector3.ZERO
	body.angular_velocity = Vector3.ZERO
	body.global_position = global_position
	body.set_meta(HOLDER_META, weakref(self))
	_held_seconds = 0.0
	_back_lob = false
	body.tree_exiting.connect(_on_held_exiting, CONNECT_ONE_SHOT)
	held_changed.emit(body)


## Seconds a thrown body keeps ignoring its thrower, so it can clear the capsule.
const THROW_CLEAR_SECONDS: float = 0.25


func _detach(leaving_tree: bool = false, keep_exception: bool = false) -> RigidBody3D:
	var body: RigidBody3D = _held
	_held = null
	if _usable(_held_ragdoll):
		_held_ragdoll.set_carried(false)
	_held_ragdoll = null
	if not is_instance_valid(body):
		return null
	if not leaving_tree and body.tree_exiting.is_connected(_on_held_exiting):
		body.tree_exiting.disconnect(_on_held_exiting)
	body.remove_meta(HOLDER_META)
	if is_instance_valid(_actor):
		if keep_exception and not leaving_tree and is_inside_tree() and body.is_inside_tree():
			var clear: Callable = _clear_exception.bind(weakref(body), weakref(_actor), _ignore_actor, _ignore_held)
			var timer: SceneTreeTimer = get_tree().create_timer(THROW_CLEAR_SECONDS, false, true)
			timer.timeout.connect(clear)
			# A bomb that explodes first must not leave a stale exception on the thrower.
			# A second throw inside THROW_CLEAR_SECONDS (re-grab and throw) reuses the pending clear.
			if not body.tree_exiting.is_connected(clear):
				body.tree_exiting.connect(clear, CONNECT_ONE_SHOT)
		else:
			_clear_exception(weakref(body), weakref(_actor), _ignore_actor, _ignore_held)
	body.freeze_mode = _freeze_mode
	body.freeze = _was_frozen
	return body if _usable(body) and not leaving_tree else null


static func _clear_exception(body_ref: WeakRef, actor_ref: WeakRef, from_body: bool, from_actor: bool) -> void:
	var body: PhysicsBody3D = body_ref.get_ref() as PhysicsBody3D
	var actor: PhysicsBody3D = actor_ref.get_ref() as PhysicsBody3D
	if not is_instance_valid(body) or not is_instance_valid(actor):
		return
	if from_body:
		body.remove_collision_exception_with(actor)
	if from_actor:
		actor.remove_collision_exception_with(body)


func _release(thrown: bool) -> void:
	if not is_instance_valid(_held):
		return
	var body: RigidBody3D = _detach(false, thrown)
	if _usable(body):
		var velocity: Vector3 = _bound(_actor.velocity) if _usable(_actor) else Vector3.ZERO
		var throw_speed: float = _feel().throw_speed
		if thrown and is_finite(throw_speed) and throw_speed > 0.0:
			_throw(body, velocity)
			if _usable(body) and _usable(_actor):
				EventBus.publish_throw(_actor, body, body.linear_velocity)
		elif not body.freeze:
			body.linear_velocity = velocity
			body.sleeping = false
	held_changed.emit(null)


func _throw(body: RigidBody3D, velocity: Vector3) -> void:
	var feel: FeelConfig = _feel()
	var move_ratio: float = _ratio(feel.throw_velocity_inherit_ratio)
	var arm: Vector3 = _bound(global_position - _actor.global_position)
	var yaw: float = _actor.global_rotation.y
	var spin: float = _yaw_speed
	if is_finite(yaw):
		var turn: float = angle_difference(_last_yaw, yaw)
		if not is_zero_approx(turn):
			spin = clampf(turn / maxf(get_physics_process_delta_time(), 0.0001), -MAX_YAW_SPEED, MAX_YAW_SPEED)
	var tangent: Vector3 = _bound((Vector3.UP * spin).cross(arm))
	var inherited: Vector3 = _bound(velocity * move_ratio + tangent * _ratio(spin_inherit_ratio))
	var aim: Vector3 = _aim()
	var stick: float = _aim_strength()
	var speed: float = lerpf(_limit(feel.idle_throw_speed, MAX_SPEED), _limit(feel.throw_speed, MAX_SPEED), stick)
	var degrees: float = lerpf(_angle(feel.idle_throw_elevation), _angle(feel.bomb_throw_elevation), stick)
	var lob: bool = _back_lob
	_back_lob = false
	if lob:
		aim = -_forward()
		speed = _limit(feel.back_throw_speed, MAX_SPEED)
		degrees = _angle(feel.back_throw_elevation)
		inherited = Vector3.ZERO
	# A throw right after the pick-up keeps only part of its horizontal speed (original: 40-100% in 0.5 s).
	var quick_seconds: float = _limit(feel.quick_throw_seconds, 5.0)
	if quick_seconds > 0.0:
		var held: float = _held_seconds
		var progress: float = clampf(held / quick_seconds, 0.0, 1.0)
		var keep: float = lerpf(_ratio(feel.quick_throw_min_ratio), 1.0, progress)
		var pitch_in: float = deg_to_rad(degrees)
		var horizontal: float = speed * cos(pitch_in) * minf(keep, 1.0)
		var vertical: float = speed * sin(pitch_in)
		if not lob:
			vertical += _limit(feel.quick_throw_lift_speed, MAX_SPEED) * (1.0 - progress)
		speed = sqrt(horizontal * horizontal + vertical * vertical)
		degrees = rad_to_deg(atan2(vertical, horizontal)) if speed > 0.0 else degrees
	var bomb: BombBase = body as BombBase
	if _usable(bomb):
		if (speed <= 0.0 or not bomb.launch(aim, speed, inherited, degrees)) and not bomb.freeze:
			bomb.linear_velocity = velocity
		return
	var rig: RagdollComponent = body.get_parent() as RagdollComponent
	# Characters fly flatter; grabbable props keep the bomb arc.
	if not lob and _usable(rig):
		degrees = _angle(feel.character_throw_elevation)
	var pitch: float = deg_to_rad(clampf(degrees, 0.0, 89.0))
	body.freeze = false
	body.sleeping = false
	body.linear_velocity = _bound((aim * cos(pitch) + Vector3.UP * sin(pitch)) * speed + inherited)
	if _usable(rig):
		rig.set_rig_velocity(body.linear_velocity)


func _held_is_available() -> bool:
	if _usable(_held_ragdoll):
		var actor: Node = _held_ragdoll.get_parent()
		var health: HealthComponent = actor.get_node_or_null("Health") as HealthComponent if _usable(actor) else null
		return _usable(health) and not health.is_dead and _held_ragdoll.get_physics_body() == _held
	var bomb: BombBase = _held as BombBase
	if _usable(bomb):
		return bomb.get_fuse_time_left() > 0.0
	return _usable(_held) and _held.is_in_group(GRABBABLE_GROUP)


func _available(body: RigidBody3D) -> bool:
	if body.has_meta(HOLDER_META):
		var owner_ref: WeakRef = body.get_meta(HOLDER_META) as WeakRef
		if is_instance_valid(owner_ref) and is_instance_valid(owner_ref.get_ref()):
			return false
	var bomb: BombBase = body as BombBase
	if _usable(bomb):
		return bomb.get_fuse_time_left() > 0.0
	if body.is_in_group(GRABBABLE_GROUP):
		return true
	var rag: RagdollComponent = body.get_parent() as RagdollComponent
	if not _usable(rag) or rag == _ragdoll or rag.is_recovering():
		return false
	var actor: Node = rag.get_parent()
	var health: HealthComponent = actor.get_node_or_null("Health") as HealthComponent if _usable(actor) else null
	return _usable(health) and not health.is_dead and not health.is_invincible()


func _grip_clear(body: RigidBody3D) -> bool:
	var motion: Vector3 = global_position - body.global_position
	if not motion.is_finite():
		return false
	if motion.length_squared() < 0.000001:
		return true
	_sweep.from = body.global_transform
	_sweep.motion = motion
	_sweep.exclude_bodies = [_actor.get_rid()]
	return not PhysicsServer3D.body_test_motion(body.get_rid(), _sweep)


func _move_to_grip(body: RigidBody3D) -> bool:
	if not _grip_clear(body):
		return false
	body.global_position = global_position
	return true


func _aim() -> Vector3:
	var steer: Vector2 = _source().move_vector()
	if steer.is_finite() and steer.length_squared() >= WeaponResource.MIN_DIRECTION_DISTANCE_SQUARED:
		return Vector3(steer.x, 0.0, steer.y).normalized()
	return _forward()


## 0 with no direction held, 1 with the stick fully pushed.
func _aim_strength() -> float:
	var steer: Vector2 = _source().move_vector()
	return clampf(steer.length(), 0.0, 1.0) if steer.is_finite() else 0.0


func _angle(degrees: float) -> float:
	return clampf(degrees, 0.0, 89.0) if is_finite(degrees) else 45.0


func _limit(value: float, limit: float) -> float:
	return clampf(value, 0.0, limit) if is_finite(value) else 0.0


func _forward() -> Vector3:
	var facing: Vector3 = -_actor.global_basis.z
	facing.y = 0.0
	return facing.normalized() if facing.is_finite() and facing.length_squared() > 0.0001 else Vector3.FORWARD


func _feel() -> FeelConfig:
	var feel: FeelConfig = _movement.feel_config if _usable(_movement) else null
	return feel if is_instance_valid(feel) else MovementComponent.DEFAULT_FEEL


func _grab_radius() -> float:
	var radius: float = _feel().grab_radius
	return clampf(radius, 0.05, 3.0) if is_finite(radius) else MovementComponent.DEFAULT_FEEL.grab_radius


func _can_act() -> bool:
	return _usable(_actor) and (not _usable(_health) or not _health.is_dead) \
		and (not _usable(_status) or not _status.is_frozen()) \
		and (not _usable(_ragdoll) or not _ragdoll.is_ragdolled())


func _on_entity_hit(entity: Node3D, damage: float, _stun: float) -> void:
	if is_instance_valid(entity) and entity == _actor and is_finite(damage) and damage > 0.0:
		_drop_pending = true


func _on_entity_fell_out(entity: Node3D) -> void:
	if is_instance_valid(entity) and entity == _actor:
		_drop_pending = true


func _on_held_exiting() -> void:
	_detach(true)
	held_changed.emit(null)


func _ratio(value: float) -> float:
	return clampf(value, 0.0, MAX_INHERIT_RATIO) if is_finite(value) else 0.0


func _bound(velocity: Vector3) -> Vector3:
	if not velocity.is_finite():
		return Vector3.ZERO
	var limit: Vector3 = Vector3.ONE * MAX_SPEED
	return velocity.clamp(-limit, limit).limit_length(MAX_SPEED)


func _usable(node: Variant) -> bool:
	# A stale Object reference must reach the validity check before a Node cast.
	if not is_instance_valid(node):
		return false
	var live: Node = node as Node
	return is_instance_valid(live) and live.is_inside_tree() and not live.is_queued_for_deletion()
