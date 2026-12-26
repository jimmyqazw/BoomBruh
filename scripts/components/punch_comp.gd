class_name PunchComponent
extends Node
## One swing per press. SpazBody throws the arm; from the end of the wind-up the fist itself is the
## hit zone (N: 80 ms to the end of the punch), queried only during those steps. Each hit is weighed
## when it lands as well, by the body's speed and spin then, and pushed the way the fist is moving.

const DEFAULT_FEEL: FeelConfig = preload("res://config/feel_config.tres")
const WORLD_LAYER: int = 1
const BOMB_LAYER: int = 1 << 4
const TARGET_MASK: int = (1 << 2) | (1 << 3) | BOMB_LAYER
const MAX_CONTACTS: int = 128
const MAX_SPEED: float = WeaponResource.MAX_IMPULSE
const MAX_DAMAGE_OR_STUN: float = 1000.0
const MAX_STEP_SECONDS: float = 0.05
const CHEST_OFFSET: Vector3 = Vector3(0.0, 0.12, 0.0)
## The original hit sphere sits this far below the fist (DESIGN_ACTIVE §1.3).
const FIST_DROP: Vector3 = Vector3(0.0, -0.1, 0.0)
const PUNCH_WEAPON_ID: StringName = &"punch"
## Below this fist speed (m/s) a hit goes the way the punch was thrown.
const SWEEP_SPEED: float = 1.0
## How fast the fist goes the way the character punches, next to what the body's own motion adds (m/s).
const SWING_SPEED: float = 10.0
## How much a hit also pushes straight away from the attacker, next to the way of the punch.
const AWAY_SHARE: float = 0.5
## Speed (m/s) a bomb gains per point of punch damage. The original gives bombs and characters the
## same force for one 8 ms step (rigid_body.cc ApplyImpulse: 1.8 x magnitude); damage is 0.22 x 5 x
## that magnitude out of 1000, and a bomb weighs 0.565 kg: 10 / 1.1 x 1.8 x 0.008 / 0.565.
const BOMB_SPEED_PER_DAMAGE: float = 0.232
## Fastest a bomb flies or spins (prop_node.cc: max_speed 20 m/s, 20 rad/s).
const BOMB_MAX_SPEED: float = 20.0

@export var feel_config: FeelConfig

@onready var _actor: SpazBody = get_parent() as SpazBody
@onready var _movement: MovementComponent = get_node_or_null("../Movement") as MovementComponent
@onready var _health: HealthComponent = get_node_or_null("../Health") as HealthComponent
@onready var _ragdoll: RagdollComponent = get_node_or_null("../Ragdoll") as RagdollComponent
@onready var _status: StatusComponent = get_node_or_null("../Status") as StatusComponent
## Follows the fist for trails.
@onready var _fist: Node3D = get_node_or_null("../Visuals/PunchFist") as Node3D

var _shape: SphereShape3D = SphereShape3D.new()
var _query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
var _wall_ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
var _hit_entities: Dictionary[int, bool] = {}
var _swinging: bool = false
var _elapsed: float = 0.0
var _cooldown: float = 0.0
var _forward: Vector3
var _windup: float
var _hit_end: float
var _duration: float
var _damage: float
var _stun: float
var _impulse: float
## What the punch was thrown with: [damage, stun, push]. A hit never lands softer than this.
var _thrown: Vector3
## How far from here the one being hit was seen (SpazBody.hindsight).
var _back: Vector3 = Vector3.ZERO
var _control: ControlSource
var _fallback_control: ControlSource


func _ready() -> void:
	_query.shape = _shape
	_query.collision_mask = TARGET_MASK
	_wall_ray.collision_mask = WORLD_LAYER
	_wall_ray.hit_from_inside = true
	set_physics_process(false)
	if _usable(_actor):
		_query.exclude = _actor.rids()
	else:
		set_process_unhandled_input(false)
	if _usable(_movement):
		_movement.control_changed.connect(_bind_control)
	_bind_control(_source())


func _unhandled_input(event: InputEvent) -> void:
	if _source().is_event_press(event, ControlSource.PUNCH) and try_punch():
		get_viewport().set_input_as_handled()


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


## Pushed presses (AI, touch). A held object turns the punch into a throw, as with the keyboard.
func _on_control_pressed(action: StringName) -> void:
	if action != ControlSource.PUNCH:
		return
	var carry: CarryComponent = get_node_or_null("../Carry") as CarryComponent
	if _usable(carry) and carry.held_body() != null:
		return
	try_punch()


func is_punching() -> bool:
	return _swinging and _can_punch()


func try_punch() -> bool:
	if _swinging or _cooldown > 0.00001 or not _can_punch():
		return false
	var feel: FeelConfig = _tuning()
	var heading: Vector3 = -_actor.global_basis.z
	heading.y = 0.0
	if not heading.is_finite() or heading.length_squared() < WeaponResource.MIN_DIRECTION_DISTANCE_SQUARED:
		return false
	_forward = heading.normalized()
	_strength(feel)
	_thrown = Vector3(_damage, _stun, _impulse)
	_shape.radius = maxf(0.01, _limit(feel.punch_radius, 1.0))
	_windup = _limit(feel.punch_windup_seconds, 1.0)
	_hit_end = _windup + _limit(feel.punch_hit_seconds, 1.0)
	_duration = maxf(_hit_end, _limit(feel.punch_duration_seconds, 2.0))
	_cooldown = _limit(feel.punch_cooldown_seconds, 5.0)
	if _usable(_status):
		_cooldown = _limit(_status.punch_cooldown(_cooldown), 5.0)
	if not _actor.punch():
		return false
	_elapsed = 0.0
	_swinging = true
	_hit_entities.clear()
	set_physics_process(true)
	_update_fist()
	EventBus.publish_punch(_actor)
	return true


func _physics_process(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	var step: float = minf(delta, MAX_STEP_SECONDS)
	_cooldown = maxf(0.0, _cooldown - step)
	if _swinging:
		if _can_punch():
			var previous: float = _elapsed
			_elapsed += step
			if _elapsed >= _windup and previous <= _hit_end:
				_hit_window()
			if _can_punch() and _elapsed < _duration:
				_update_fist()
			else:
				_end_swing()
		else:
			_end_swing()
	if not _swinging and _cooldown <= 0.00001:
		set_physics_process(false)


## Damage, stun and push from how fast the body moves and spins right now. The original weighs each
## hit when the fist lands (spaz.py:1228-1258), so a punch thrown and then spun round lands hard; a
## hit here also keeps what the punch was thrown with, so a runner who stops mid-swing still hits hard.
func _strength(feel: FeelConfig) -> void:
	var planar: Vector3 = _actor.velocity
	planar.y = 0.0
	var full_speed: float = _limit(feel.punch_full_speed, MAX_SPEED)
	var linear: float = minf(_bounded_velocity(planar).length() / full_speed, 1.0) if full_speed > 0.0 else 0.0
	# Original punches grow steeply with speed: walking is ~13% of a full-speed punch, not 40%.
	var ratio: float = pow(linear, clampf(feel.punch_speed_exponent, 0.1, 8.0)) \
		if is_finite(feel.punch_speed_exponent) else linear
	# The original adds spin (spaz.py:1257, magnitude 110 x angular momentum next to 40 x the linear
	# one): a spinning punch hurts like a fast run. The linear momentum of a full-speed run settles at
	# 1.824 x its speed, so spin counts as this share of a full-speed punch (about 0.5 when spinning
	# hard). Capped at a full-speed punch.
	ratio = minf(1.0, ratio + spin_share(_actor.spin_momentum(), full_speed))
	var base_impulse: float = _limit(feel.punch_base_impulse, MAX_SPEED)
	var base_stun: float = _limit(feel.punch_base_stun, MAX_DAMAGE_OR_STUN)
	_impulse = lerpf(base_impulse, maxf(base_impulse, _limit(feel.punch_run_impulse, MAX_SPEED)), ratio)
	_stun = lerpf(base_stun, maxf(base_stun, _limit(feel.punch_run_stun, MAX_DAMAGE_OR_STUN)), ratio)
	var base_damage: float = _limit(feel.punch_damage, MAX_DAMAGE_OR_STUN)
	_damage = lerpf(base_damage, maxf(base_damage, _limit(feel.punch_run_damage, MAX_DAMAGE_OR_STUN)), ratio)
	if _usable(_status):
		var boost: float = _status.punch_multiplier()
		_damage = minf(_damage * boost, MAX_DAMAGE_OR_STUN)
		_impulse = minf(_impulse * boost, MAX_SPEED)


func _hit_window() -> void:
	var chest: Vector3 = _actor.global_position + CHEST_OFFSET
	var space: PhysicsDirectSpaceState3D = _actor.get_world_3d().direct_space_state
	var fist: Vector3 = _actor.fist_position() + FIST_DROP
	var past: Dictionary = _actor.others_then()
	_hit_at(fist, space, chest, func(who: SpazBody) -> bool: return who == null or not past.has(who))
	for victim: Variant in past:
		_back = past[victim]
		if is_instance_valid(victim) and ((victim as SpazBody).torso().global_position + _back).distance_squared_to(fist) < 9.0:
			# The fist moved the other way instead of the victim back: the same hit.
			_hit_at(fist - _back, space, chest, func(who: SpazBody) -> bool: return who == victim)
	_back = Vector3.ZERO


func _hit_at(fist: Vector3, space: PhysicsDirectSpaceState3D, chest: Vector3, counts: Callable) -> void:
	_query.transform = Transform3D(Basis.IDENTITY, fist)
	for contact: Dictionary in space.intersect_shape(_query, MAX_CONTACTS):
		if not _can_punch():
			break
		var candidate: Variant = contact.get("collider")
		if is_instance_valid(candidate) and candidate is CollisionObject3D and counts.call(SpazBody.of(candidate)):
			_hit_target(candidate, space, chest)


func _hit_target(collider: CollisionObject3D, space: PhysicsDirectSpaceState3D, chest: Vector3) -> void:
	if not _usable(collider):
		return
	var entity: Node3D = collider
	var victim: SpazBody = SpazBody.of(collider)
	if victim != null:
		entity = victim
	if not _usable(entity) or entity == _actor:
		return
	var entity_id: int = entity.get_instance_id()
	if _hit_entities.has(entity_id):
		return
	# A dead body takes punches until it is gone, as in the original (spaz.py HitMessage).
	_wall_ray.from = chest
	_wall_ray.to = collider.global_position + _back
	if not _wall_ray.to.is_finite():
		return
	if chest.distance_squared_to(_wall_ray.to) >= WeaponResource.MIN_DIRECTION_DISTANCE_SQUARED \
			and not space.intersect_ray(_wall_ray).is_empty():
		return
	_hit_entities[entity_id] = true
	if victim != null and not victim.dead and _actor.judged.is_valid():
		_actor.judged.call(&"punch", victim, _back != Vector3.ZERO and not _reaches(victim, space))
	_strength(_tuning())
	_damage = maxf(_damage, _thrown.x)
	_stun = maxf(_stun, _thrown.y)
	_impulse = maxf(_impulse, _thrown.z)
	if (collider.collision_layer & BOMB_LAYER) != 0 and entity is RigidBody3D:
		_bat_bomb(entity as RigidBody3D)
	else:
		_apply_push(entity)
	# Punches bat bombs away. Their fuse continues to own detonation, except bombs that react to
	# punches themselves (impact bombs and land mines, as in the original).
	if (collider.collision_layer & BOMB_LAYER) == 0:
		EventBus.publish_entity_hit(entity, _damage, _stun, _actor, PUNCH_WEAPON_ID)
	elif collider.has_method(&"on_punched"):
		collider.call(&"on_punched")


## Whether the fist touches `victim` where it is now.
func _reaches(victim: SpazBody, space: PhysicsDirectSpaceState3D) -> bool:
	_query.transform = Transform3D(Basis.IDENTITY, _actor.fist_position() + FIST_DROP)
	return space.intersect_shape(_query, MAX_CONTACTS).any(func(contact: Dictionary) -> bool: return SpazBody.of(contact.get("collider")) == victim)


func _apply_push(body: Node3D) -> void:
	var way: Vector3 = _hit_direction(body)
	var push: Vector3 = (way + Vector3.UP * 0.12).limit_length() * _impulse
	if body is SpazBody:
		# Head or torso, whichever the fist is nearer to (N:1793-1830).
		var victim: SpazBody = body
		var fist: Vector3 = _actor.fist_position() - _back
		var head: bool = victim.head().global_position.distance_squared_to(fist) \
			< victim.torso().global_position.distance_squared_to(fist)
		victim.push_part(SpazBody.Part.HEAD if head else SpazBody.Part.TORSO, push)
	elif body is RigidBody3D:
		var rigid: RigidBody3D = body
		if not rigid.freeze and is_finite(rigid.mass) and rigid.mass > 0.0 and _impulse > 0.0:
			rigid.sleeping = false
			rigid.linear_velocity = _bounded_velocity(_bounded_velocity(rigid.linear_velocity) + push)
			if rigid is GameFlag:
				(rigid as GameFlag).knock(_actor.fist_position(), push)


## The level way a hit sends `body` (PO 2026-12-23): where the attacker punches, plus how the body carries
## the fist (running, and spinning, which bats sideways as in the original), and a bit straight away
## from the attacker. The arm's own velocity is not used: it always swings inward, to a side that
## depends on the hand, and it bounces off what it hits.
func _hit_direction(body: Node3D) -> Vector3:
	var facing: Vector3 = _actor.facing()
	var torso: RigidBody3D = _actor.torso()
	var carry: Vector3 = torso.linear_velocity \
		+ torso.angular_velocity.cross(_actor.fist_position() - torso.global_position)
	var way: Vector3 = facing * SWING_SPEED + (carry if carry.is_finite() else Vector3.ZERO)
	way.y = 0.0
	way = way.normalized() if way.length() > SWEEP_SPEED else _forward
	var victim: SpazBody = body as SpazBody
	var away: Vector3 = (victim.torso() if victim != null else body).global_position + _back - torso.global_position
	away.y = 0.0
	if away.is_finite() and away.length() > 0.05:
		var mixed: Vector3 = way + away.normalized() * AWAY_SHARE
		if mixed.length() > 0.1:
			way = mixed.normalized()
	return way


## Bats a bomb away the way the fist moves. Bombs are light, so they fly much farther than a
## character hit by the same punch, and a hit above their middle sets them spinning.
func _bat_bomb(bomb: RigidBody3D) -> void:
	if bomb.freeze or _damage <= 0.0:
		return
	var sweep: Vector3 = _actor.fist_velocity()
	var way: Vector3 = _hit_direction(bomb)
	if sweep.is_finite() and Vector2(sweep.x, sweep.z).length() > SWEEP_SPEED:
		way.y = sweep.normalized().y
		way = (Vector3(way.x, 0.0, way.z) * sqrt(maxf(1.0 - way.y * way.y, 0.0))) + Vector3.UP * way.y
	# The original doubles the vertical part; a fist on its way down must not nail the bomb down.
	way.y = maxf(way.y, 0.12) * 2.0
	var push: Vector3 = way * _damage * BOMB_SPEED_PER_DAMAGE
	bomb.sleeping = false
	bomb.linear_velocity = (_bounded_velocity(bomb.linear_velocity) + push).limit_length(BOMB_MAX_SPEED)
	var arm: Vector3 = _actor.fist_position() - bomb.global_position
	if arm.is_finite():
		# A solid sphere of the bomb's radius (0.3 m): spin = arm x push / (0.4 r^2).
		var spin: Vector3 = bomb.angular_velocity + arm.limit_length(0.3).cross(push) / 0.036
		bomb.angular_velocity = spin.limit_length(BOMB_MAX_SPEED)


func _update_fist() -> void:
	if not _usable(_fist):
		return
	_fist.global_position = _actor.fist_position()


func _end_swing() -> void:
	_swinging = false
	_hit_entities.clear()


func _tuning() -> FeelConfig:
	if is_instance_valid(feel_config):
		return feel_config
	if _usable(_movement) and is_instance_valid(_movement.feel_config):
		return _movement.feel_config
	return DEFAULT_FEEL


func _can_punch() -> bool:
	return _usable(self) and _usable(_actor) and _actor.global_position.is_finite() \
		and (not _usable(_status) or not _status.is_frozen()) \
		and (not _usable(_health) or not _health.is_dead) \
		and (not _usable(_ragdoll) or not _ragdoll.is_out())


static func _usable(node: Node) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()


static func _limit(value: float, maximum: float) -> float:
	return clampf(value, 0.0, maximum) if is_finite(value) else 0.0


## Share of a full-speed punch that `spin_momentum` adds (original 110 x angular / 40 x linear at full speed).
static func spin_share(spin_momentum: float, full_speed: float) -> float:
	if not is_finite(spin_momentum) or spin_momentum <= 0.0 or not is_finite(full_speed) or full_speed <= 0.0:
		return 0.0
	return (110.0 * spin_momentum) / (40.0 * 1.824 * full_speed)


static func _bounded_velocity(velocity: Vector3) -> Vector3:
	if not velocity.is_finite():
		return Vector3.ZERO
	var limit: Vector3 = Vector3.ONE * MAX_SPEED
	return velocity.clamp(-limit, limit).limit_length(MAX_SPEED)
