class_name CarryComponent
extends Node3D
## The position of this node is the character's overhead carry point.

signal held_changed(body: RigidBody3D)

enum Action { GRAB, BOMB, THROW }

const DEFAULT_BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const GRAB_MASK: int = (1 << 3) | (1 << 4)
const MAX_SPEED: float = WeaponResource.MAX_IMPULSE
const MAX_YAW_SPEED: float = 24.0
const MAX_INHERIT_RATIO: float = 4.0
const HOLDER_META: StringName = &"bombgame_carry_owner"

@export var bomb_scene: PackedScene = DEFAULT_BOMB
@export var spin_inherit_ratio: float = 1.0

@onready var _actor: CharacterBody3D = get_parent() as CharacterBody3D
@onready var _movement: MovementComponent = get_node_or_null("../Movement") as MovementComponent
@onready var _health: HealthComponent = get_node_or_null("../Health") as HealthComponent
@onready var _ragdoll: RagdollComponent = get_node_or_null("../Ragdoll") as RagdollComponent

var _drop_pending: bool = false
var _held: RigidBody3D
var _held_ragdoll: RagdollComponent
var _owned_bomb: BombBase
var _was_frozen: bool
var _freeze_mode: RigidBody3D.FreezeMode
var _ignore_actor: bool
var _ignore_held: bool
var _last_yaw: float
var _yaw_speed: float
var _query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
var _sweep: PhysicsTestMotionParameters3D = PhysicsTestMotionParameters3D.new()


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


func _exit_tree() -> void:
	_detach()


func held_body() -> RigidBody3D:
	return _held if _usable(_held) else null


func request_throw() -> bool:
	if not _can_act() or not _usable(_held) or _drop_pending:
		return false
	_commit.call_deferred(Action.THROW)
	return true


func _input(event: InputEvent) -> void:
	if event.is_echo() or not _can_act():
		return
	var prefix: String = _input_prefix()
	var grab: bool = event.is_action_pressed(StringName(prefix + "grab"))
	var bomb: bool = event.is_action_pressed(StringName(prefix + "bomb"))
	var punch: bool = event.is_action_pressed(StringName(prefix + "punch"))
	if _usable(_held) and (grab or bomb or punch):
		if request_throw():
			get_viewport().set_input_as_handled()
	elif not _usable(_held) and (grab or bomb):
		_commit.call_deferred(Action.GRAB if grab else Action.BOMB)
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	if not _usable(_actor) or not is_finite(delta) or delta <= 0.0:
		return
	var yaw: float = _actor.global_rotation.y
	if not is_finite(yaw) or not global_position.is_finite():
		_release(false)
		return
	_yaw_speed = clampf(angle_difference(_last_yaw, yaw) / maxf(delta, 0.0001), -MAX_YAW_SPEED, MAX_YAW_SPEED)
	_last_yaw = yaw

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
	var best_distance: float = INF
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(_query, 32):
		var collider: RigidBody3D = hit.get("collider") as RigidBody3D
		if not _usable(collider):
			continue
		var target_ragdoll: RagdollComponent = collider.get_parent() as RagdollComponent
		var target: RigidBody3D = collider
		if _usable(target_ragdoll):
			target = target_ragdoll.get_physics_body()
		elif not collider is BombBase:
			continue
		if not _usable(target) or not _available(target) or not _grip_clear(target):
			continue
		var distance: float = center.distance_squared_to(collider.global_position)
		if distance < best_distance:
			best_distance = distance
			nearest = target
	if _usable(nearest):
		_attach(nearest)


func _spawn_bomb() -> void:
	if _usable(_owned_bomb) or not is_instance_valid(bomb_scene):
		return
	var instance: Node = bomb_scene.instantiate()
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
	parent.add_child(bomb)
	if not _usable(bomb):
		return
	_owned_bomb = bomb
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
	body.tree_exiting.connect(_on_held_exiting, CONNECT_ONE_SHOT)
	held_changed.emit(body)


func _detach(leaving_tree: bool = false) -> RigidBody3D:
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
		if _ignore_actor:
			body.remove_collision_exception_with(_actor)
		if _ignore_held:
			_actor.remove_collision_exception_with(body)
	body.freeze_mode = _freeze_mode
	body.freeze = _was_frozen
	return body if _usable(body) and not leaving_tree else null


func _release(thrown: bool) -> void:
	if not is_instance_valid(_held):
		return
	var body: RigidBody3D = _detach()
	if _usable(body):
		var velocity: Vector3 = _bound(_actor.velocity) if _usable(_actor) else Vector3.ZERO
		var throw_speed: float = _feel().throw_speed
		if thrown and is_finite(throw_speed) and throw_speed > 0.0:
			_throw(body, velocity)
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
	var speed: float = minf(feel.throw_speed, MAX_SPEED)
	var bomb: BombBase = body as BombBase
	if _usable(bomb):
		if not bomb.launch(aim, speed, inherited, feel.bomb_throw_elevation) and not bomb.freeze:
			bomb.linear_velocity = velocity
		return
	var degrees: float = feel.character_throw_elevation if is_finite(feel.character_throw_elevation) else 45.0
	var pitch: float = deg_to_rad(clampf(degrees, 0.0, 89.0))
	body.freeze = false
	body.sleeping = false
	body.linear_velocity = _bound((aim * cos(pitch) + Vector3.UP * sin(pitch)) * speed + inherited)


func _held_is_available() -> bool:
	if _usable(_held_ragdoll):
		var actor: Node = _held_ragdoll.get_parent()
		var health: HealthComponent = actor.get_node_or_null("Health") as HealthComponent if _usable(actor) else null
		return _usable(health) and not health.is_dead and _held_ragdoll.get_physics_body() == _held
	var bomb: BombBase = _held as BombBase
	return _usable(bomb) and bomb.get_fuse_time_left() > 0.0


func _available(body: RigidBody3D) -> bool:
	if body.has_meta(HOLDER_META):
		var owner_ref: WeakRef = body.get_meta(HOLDER_META) as WeakRef
		if is_instance_valid(owner_ref) and is_instance_valid(owner_ref.get_ref()):
			return false
	var bomb: BombBase = body as BombBase
	if _usable(bomb):
		return bomb.get_fuse_time_left() > 0.0
	var rag: RagdollComponent = body.get_parent() as RagdollComponent
	if not _usable(rag) or rag == _ragdoll or rag.is_recovering():
		return false
	var actor: Node = rag.get_parent()
	var health: HealthComponent = actor.get_node_or_null("Health") as HealthComponent if _usable(actor) else null
	return _usable(health) and not health.is_dead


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
	var prefix: String = _input_prefix()
	var steer: Vector2 = Input.get_vector(StringName(prefix + "move_left"), StringName(prefix + "move_right"),
		StringName(prefix + "move_up"), StringName(prefix + "move_down"))
	if steer.is_finite() and steer.length_squared() >= WeaponResource.MIN_DIRECTION_DISTANCE_SQUARED:
		return Vector3(steer.x, 0.0, steer.y).normalized()
	return _forward()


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


func _input_prefix() -> String:
	return "p%d_" % (_movement.player_slot if _usable(_movement) else 1)


func _can_act() -> bool:
	return _usable(_actor) and (not _usable(_health) or not _health.is_dead) \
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
