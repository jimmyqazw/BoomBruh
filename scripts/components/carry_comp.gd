class_name CarryComponent
extends Node3D
## The position of this node is the character's overhead carry point. Held bodies stay dynamic: a
## spring joint on the torso pulls them there, so they swing and weigh on the carrier.

signal held_changed(body: RigidBody3D)

enum Action { GRAB, BOMB, THROW }

const DEFAULT_BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const CHARACTER_LAYER: int = 1 << 2
const GRAB_MASK: int = CHARACTER_LAYER | (1 << 3) | (1 << 4)
const MAX_SPEED: float = WeaponResource.MAX_IMPULSE
const MAX_YAW_SPEED: float = 24.0
const MAX_INHERIT_RATIO: float = 4.0
const HOLDER_META: StringName = &"bombgame_carry_owner"
## Any RigidBody3D in this group can be picked up and thrown like a bomb (flags, props).
const GRABBABLE_GROUP: StringName = &"grabbable"
## Grab queries see grabbable props on the bomb layer.
const GRABBABLE_LAYER: int = 1 << 4
## Grip point on held bombs and props (prop_node.cc:785-795); characters are held by the torso centre.
const PROP_HANDLE: Vector3 = Vector3(0.0, -0.17, 0.0)
## A held body dragged this far from the grip (a wall in between) is lost.
const MAX_STRETCH: float = 2.5
## Stretched this far, a wall between the body and the grip also breaks the hold.
const SNAG_STRETCH: float = 0.5
## A standing character that is grabbed goes limp for at least this long after release.
const GRABBED_AWAKE_KNOCKOUT_SECONDS: float = 0.5
## Original pickup timing (spaz_node.cc, 8 ms steps): the catch sphere exists for one step, 9 steps
## after the press (kPickupHitboxDelay), and a new grab waits until 44 steps after the last one
## (kPickupCooldown + kPickupHitboxDelay). The arms reach out meanwhile (SpazBody.start_pickup).
const PICKUP_CATCH_DELAY: float = 9.0 * 0.008
const PICKUP_COOLDOWN: float = 44.0 * 0.008
## A held character's torso sits above the holder's torso (original: hold point 1.08 up and 0.05
## back, the character gripped 0.15 below its torso centre and 0.05 behind it: 1.23 up, 0.1 back).
## Lowered to 0.95 at the developer's request (2026-12-21): at 1.23 the held character floated well
## clear of the head; at 0.95 it settles about 0.76 up, pressed onto the holder's head.
const CHARACTER_HOLD_HEIGHT: float = 0.95
const CHARACTER_HOLD_BACK: float = 0.1

@export var bomb_scene: PackedScene = DEFAULT_BOMB
@export var spin_inherit_ratio: float = 1.0

@onready var _actor: SpazBody = get_parent() as SpazBody
@onready var _movement: MovementComponent = get_node_or_null("../Movement") as MovementComponent
@onready var _health: HealthComponent = get_node_or_null("../Health") as HealthComponent
@onready var _ragdoll: RagdollComponent = get_node_or_null("../Ragdoll") as RagdollComponent
@onready var _status: StatusComponent = get_node_or_null("../Status") as StatusComponent

var _drop_pending: bool = false
var _catch_in: float = -1.0
## Body height at the press: reaching arms lift the torso a little, and the catch sphere (tuned with
## PO's grab radius) should not rise with it.
var _catch_height: float = INF
var _pickup_cooldown_left: float = 0.0
var _held: RigidBody3D
var _held_ragdoll: RagdollComponent
var _owned_bombs: Array[BombBase] = []
var _could_sleep: bool
var _last_yaw: float
var _yaw_speed: float
var _held_seconds: float = 0.0
var _back_lob: bool = false
var _query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
## Escape from a holder: presses counted against the current holder.
var _struggle_holder: WeakRef
var _struggle_presses: int = 0
var _wall_ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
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
	_wall_ray.collision_mask = 1
	_query.exclude = _actor.rids()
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
	elif not _usable(_held) and grab:
		if _pickup_cooldown_left > 0.0 or _catch_in >= 0.0:
			return true
		# Original: the hands reach out first and the catch happens a moment later.
		_pickup_cooldown_left = PICKUP_COOLDOWN
		_catch_in = PICKUP_CATCH_DELAY
		_catch_height = _actor.global_position.y
		_actor.start_pickup()
		return true
	elif not _usable(_held) and bomb:
		_commit.call_deferred(Action.BOMB)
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
	_pickup_cooldown_left = maxf(0.0, _pickup_cooldown_left - delta)
	if _catch_in >= 0.0:
		_catch_in -= delta
		if _catch_in < 0.0:
			_catch_in = -1.0
			if not _usable(_held):
				_commit.call_deferred(Action.GRAB)

	var drop: bool = _drop_pending
	_drop_pending = false
	if not _can_act() or drop:
		_release(false)
		return
	if is_instance_valid(_held) and (not _usable(_held) or not _held_is_available() or not _in_reach(_held)):
		_release(false)


func _commit(action: Action) -> void:
	# Leave the input dispatch before changing a physics body or publishing the hold.
	if not _usable(self) or not _can_act() or _drop_pending or not global_position.is_finite():
		return
	if _usable(_held):
		_release(_held_is_available() and _in_reach(_held))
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
	var base: Vector3 = _actor.global_position
	base.y = minf(base.y, _catch_height)
	_catch_height = INF
	var center: Vector3 = base + forward * 0.30 + Vector3.UP * 0.11
	_query.transform = Transform3D(Basis.IDENTITY, center)
	var nearest: RigidBody3D
	var best_distance: float = INF
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(_query, 64):
		var target: RigidBody3D = hit.get("collider") as RigidBody3D
		if not _usable(target):
			continue
		var distance: float = center.distance_squared_to(target.global_position)
		var character: SpazBody = SpazBody.of(target)
		if character != null:
			target = character.torso()
			distance = center.distance_squared_to(target.global_position)
		elif not (target is BombBase or target.is_in_group(GRABBABLE_GROUP)):
			continue
		if distance < best_distance and _available(target) and _grip_clear(target):
			best_distance = distance
			nearest = target
	if not _usable(nearest):
		return
	var victim: SpazBody = SpazBody.of(nearest)
	if victim != null:
		# The original lets players grab anyone who is not invincible. Standing targets go limp.
		var rig: RagdollComponent = victim.get_node_or_null("Ragdoll") as RagdollComponent
		if _usable(rig) and not rig.is_ragdolled():
			rig.knock_down(GRABBED_AWAKE_KNOCKOUT_SECONDS)
	_attach(nearest)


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
	space_query.exclude = _actor.rids()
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
	var character: SpazBody = SpazBody.of(body)
	var rag: RagdollComponent = character.get_node_or_null("Ragdoll") as RagdollComponent if character != null else null
	if character != null and (not _usable(rag) or not rag.set_carried(true)):
		return
	_held = body
	_held_ragdoll = rag
	_could_sleep = body.can_sleep
	_ignore(body, true)
	body.freeze = false
	body.can_sleep = false
	body.sleeping = false
	var held_ok: bool
	if character != null:
		held_ok = _actor.hold(body, CHARACTER_HOLD_HEIGHT, Vector3.ZERO, Vector3(0.0, 0.0, CHARACTER_HOLD_BACK))
	else:
		held_ok = _actor.hold(body, position.y, PROP_HANDLE)
	if not held_ok:
		_held = null
		_held_ragdoll = null
		return
	body.set_meta(HOLDER_META, weakref(self))
	_held_seconds = 0.0
	_back_lob = false
	body.tree_exiting.connect(_on_held_exiting, CONNECT_ONE_SHOT)
	held_changed.emit(body)


## Held bodies pass through their carrier. `on` false restores the contact.
func _ignore(body: RigidBody3D, on: bool) -> void:
	_set_ignored(weakref(body), weakref(_actor), on)


static func _set_ignored(body_ref: WeakRef, actor_ref: WeakRef, on: bool) -> void:
	var body: RigidBody3D = body_ref.get_ref() as RigidBody3D
	var actor: SpazBody = actor_ref.get_ref() as SpazBody
	if not is_instance_valid(body) or not is_instance_valid(actor):
		return
	var character: SpazBody = SpazBody.of(body)
	var pieces: Array[RigidBody3D] = [body]
	if character != null:
		pieces = character.parts
	for piece: RigidBody3D in pieces:
		if not is_instance_valid(piece):
			continue
		if on:
			actor.ignore(piece)
		else:
			actor.unignore(piece)


## Seconds a thrown body keeps ignoring its thrower, so it can clear the capsule.
const THROW_CLEAR_SECONDS: float = 0.25
## The original throw is a 50 ms push on the held body (spaz_node.cc:3432), so a held character, whose
## torso drags its limbs, leaves slower than a bomb. Measured with that push in this project's physics:
## 78% of the bomb's speed with a direction held, 67% without.
const CHARACTER_THROW_RATIO := Vector2(0.67, 0.78)
## The push adds to what the held body is already doing (sway on the grip, the carrier's swing), so
## no two throws are the same. Capped so a glitchy grip cannot fling things.
const THROW_SWAY_LIMIT: float = 3.0
## Without a direction the original pushes along the thrower's torso, 45 degrees up from its front
## (spaz_node.cc:3447), so leaning back while holding lobs higher and running throws flatter.
const IDLE_THROW_TILT_LIMIT: float = 25.0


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
		_actor.release_held()
		if keep_exception and not leaving_tree and is_inside_tree() and body.is_inside_tree():
			var clear: Callable = _set_ignored.bind(weakref(body), weakref(_actor), false)
			get_tree().create_timer(THROW_CLEAR_SECONDS, false, true).timeout.connect(clear)
		else:
			_ignore(body, false)
	body.can_sleep = _could_sleep
	return body if _usable(body) and not leaving_tree else null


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
		else:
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
	var tilt: float = _torso_tilt() * (1.0 - clampf(stick / 0.1, 0.0, 1.0))
	var sway: Vector3 = _sway(body)
	var lob: bool = _back_lob
	_back_lob = false
	if lob:
		aim = -_forward()
		speed = _limit(feel.back_throw_speed, MAX_SPEED)
		degrees = _angle(feel.back_throw_elevation)
		inherited = Vector3.ZERO
		tilt = 0.0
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
	inherited = _bound(inherited + sway)
	var bomb: BombBase = body as BombBase
	if _usable(bomb):
		degrees = _angle(degrees + tilt)
		if (speed <= 0.0 or not bomb.launch(aim, speed, inherited, degrees)) and not bomb.freeze:
			bomb.linear_velocity = velocity
		return
	var character: SpazBody = SpazBody.of(body)
	# Characters fly flatter and slower; grabbable props keep the bomb arc.
	if not lob and character != null:
		degrees = _angle(feel.character_throw_elevation)
		speed *= lerpf(CHARACTER_THROW_RATIO.x, CHARACTER_THROW_RATIO.y, stick)
	degrees = _angle(degrees + tilt)
	var pitch: float = deg_to_rad(clampf(degrees, 0.0, 89.0))
	body.freeze = false
	body.sleeping = false
	var launch: Vector3 = _bound((aim * cos(pitch) + Vector3.UP * sin(pitch)) * speed + inherited)
	if character != null:
		# The original pushes only the held part (its torso, spaz_node.cc:3480), and the limbs and head
		# trail behind it, so a thrown character tumbles instead of flying stiffly. Same momentum as a
		# whole-body launch.
		character.push_part(SpazBody.Part.TORSO, launch - character.velocity)
	else:
		body.linear_velocity = launch


func _held_is_available() -> bool:
	if _usable(_held_ragdoll):
		var health: HealthComponent = _held_ragdoll.get_node_or_null("../Health") as HealthComponent
		return _usable(health) and not health.is_dead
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
	var character: SpazBody = SpazBody.of(body)
	if character == null or character == _actor or character.carried:
		return false
	var health: HealthComponent = character.get_node_or_null("Health") as HealthComponent
	return _usable(health) and not health.is_dead and not health.is_invincible()


## No wall between the body and the grip point.
func _grip_clear(body: RigidBody3D) -> bool:
	if not body.global_position.is_finite():
		return false
	_wall_ray.from = body.global_position + Vector3.UP * 0.05
	_wall_ray.to = global_position
	if _wall_ray.from.distance_squared_to(_wall_ray.to) < 0.0001:
		return true
	return get_world_3d().direct_space_state.intersect_ray(_wall_ray).is_empty()


func _in_reach(body: RigidBody3D) -> bool:
	if not body.global_position.is_finite():
		return false
	var stretch: float = body.global_position.distance_to(global_position)
	return stretch < MAX_STRETCH and (stretch < SNAG_STRETCH or _grip_clear(body))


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


## Degrees the thrower's torso diagonal (45 degrees up from its front) sits above 45: positive when
## leaning back. 0 without a torso.
func _torso_tilt() -> float:
	var torso: RigidBody3D = _actor.torso() if _usable(_actor) else null
	if not _usable(torso):
		return 0.0
	var along: Vector3 = (torso.global_basis.y - torso.global_basis.z).normalized()
	if not along.is_finite():
		return 0.0
	var tilt: float = rad_to_deg(asin(clampf(along.y, -1.0, 1.0))) - 45.0
	return clampf(tilt, -IDLE_THROW_TILT_LIMIT, IDLE_THROW_TILT_LIMIT)


## The held body's own motion relative to the thrower's torso.
func _sway(body: RigidBody3D) -> Vector3:
	var torso: RigidBody3D = _actor.torso() if _usable(_actor) else null
	if not _usable(torso) or not _usable(body):
		return Vector3.ZERO
	var sway: Vector3 = body.linear_velocity - torso.linear_velocity
	return sway.limit_length(THROW_SWAY_LIMIT) if sway.is_finite() else Vector3.ZERO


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
