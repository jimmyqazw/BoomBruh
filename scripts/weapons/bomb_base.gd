class_name BombBase
extends RigidBody3D
## A reusable timed projectile. The carrying system supplies the release position and velocity.

const DEFAULT_WEAPON: WeaponResource = preload("res://config/weapon_resource.tres")
const MAX_SPEED: float = 120.0
const MIN_BLAST_RADIUS: float = 0.001
const MAX_BLAST_RADIUS: float = 32.0
const QUERY_BATCH: int = 128
## Original bombs hit by another blast go off 0.1–0.2 s later (Bomb.handlemessage HitMessage).
const CHAIN_DELAY_MIN: float = 0.1
const CHAIN_DELAY_MAX: float = 0.2
## Every original bomb pops into being: its model grows from nothing to 1.3x in 0.2 s and settles at
## full size at 0.26 s (Bomb.__init__ mesh_scale {0: 0, 0.2: 1.3, 0.26: 1}). The collision is full
## size from the start, as in the original.
const POP_PEAK_SECONDS: float = 0.2
const POP_END_SECONDS: float = 0.26
const POP_PEAK: float = 1.3

@export var weapon: WeaponResource = DEFAULT_WEAPON
@export_range(0.0, 89.0) var launch_elevation_degrees: float = 45.0
## Model-space height where the model's fuse leaves the cap; 0 for a bomb without a burning fuse.
@export var fuse_base: float = 0.0
## How much of the model below the fuse is polished metal (0..1; the basic bomb's iron shell).
@export_range(0.0, 1.0) var shell_metal: float = 0.0

@onready var _blast: Area3D = $Blast
@onready var _blast_sphere: SphereShape3D = $Blast/Collision.shape as SphereShape3D

## The character that planted this bomb, credited for its hits. Null for world bombs.
var source: Node3D:
	set(value):
		source = value
		_source_id = value.get_instance_id() if is_instance_valid(value) else 0
## Stays known when that character is gone before the bomb goes off.
var _source_id: int = 0

var _fuse_remaining: float = 0.0
var _explosion_requested: bool = false
var _exploded: bool = false
var _previous_velocity: Vector3 = Vector3.ZERO
var _pop_age: float = 0.0
## Visual children (model, fuse marker) and their own transforms at full size.
var _pop_rest: Dictionary[Node3D, Transform3D] = {}


func _ready() -> void:
	var skin: ModelSkin = get_node_or_null(^"Model") as ModelSkin
	if fuse_base > 0.0 and skin != null:
		add_child(BombFuse.new(self, skin, fuse_base, shell_metal))
	for child: Node in get_children():
		if child is Node3D and not (child is CollisionShape3D or child is CollisionObject3D):
			_pop_rest[child as Node3D] = (child as Node3D).transform
	_apply_pop(0.0)
	var seconds: float = _weapon_data().fuse_seconds
	_fuse_remaining = maxf(0.0, seconds) if is_finite(seconds) else DEFAULT_WEAPON.fuse_seconds
	# Head impacts (original Spaz._hit_self): fast bombs hurt the characters they land on.
	contact_monitor = true
	max_contacts_reported = maxi(max_contacts_reported, 2)
	body_entered.connect(_on_body_entered)
	EventBus.entity_hit.connect(_on_entity_hit)


## Blasts reach bombs through EventBus.entity_hit (punches never publish hits on bombs).
func _on_entity_hit(entity: Node3D, damage: float, _stun: float) -> void:
	if entity != self or not _can_explode() or not is_finite(damage) or damage <= 0.0:
		return
	chain_detonate()


## Shortens the fuse to the chain delay. Never lengthens a fuse that is already shorter.
func chain_detonate() -> bool:
	if not _can_explode():
		return false
	_fuse_remaining = minf(_fuse_remaining, randf_range(CHAIN_DELAY_MIN, CHAIN_DELAY_MAX))
	return true


func _on_body_entered(body: Node) -> void:
	var character: SpazBody = SpazBody.of(body)
	if _exploded or freeze or character == null or body != character.head():
		return  # Only the head counts; rolling into feet does not hurt.
	var health: HealthComponent = character.get_node_or_null("Health") as HealthComponent
	if not is_instance_valid(health):
		return
	var relative: Vector3 = _bounded_velocity(_previous_velocity) - _bounded_velocity(character.head_velocity)
	health.apply_impact(relative.length())


## The total fuse time this bomb started with.
func get_fuse_seconds() -> float:
	var seconds: float = _weapon_data().fuse_seconds
	return maxf(0.0, seconds) if is_finite(seconds) else DEFAULT_WEAPON.fuse_seconds


func get_fuse_time_left() -> float:
	return _fuse_remaining


## Launch from the current position and add any inherited velocity supplied by the caller.
## A negative elevation uses this bomb's launch_elevation_degrees.
func launch(aim: Vector3, speed: float = 10.0, inherited_velocity: Vector3 = Vector3.ZERO,
		elevation_degrees: float = -1.0) -> bool:
	if not _can_explode() or not aim.is_finite() or not inherited_velocity.is_finite():
		return false
	if not is_finite(speed) or speed <= 0.0:
		return false
	var heading: Vector3 = _bounded_velocity(Vector3(aim.x, 0.0, aim.z))
	if heading.length_squared() < WeaponResource.MIN_DIRECTION_DISTANCE_SQUARED:
		var forward: Vector3 = -global_basis.z
		heading = _bounded_velocity(Vector3(forward.x, 0.0, forward.z))
		if heading.length_squared() < WeaponResource.MIN_DIRECTION_DISTANCE_SQUARED:
			heading = Vector3.FORWARD
	var degrees: float = elevation_degrees if is_finite(elevation_degrees) and elevation_degrees >= 0.0 \
		else launch_elevation_degrees
	degrees = degrees if is_finite(degrees) else 45.0
	var elevation: float = deg_to_rad(clampf(degrees, 0.0, 89.0))
	var direction: Vector3 = heading.normalized() * cos(elevation) + Vector3.UP * sin(elevation)
	freeze = false
	sleeping = false
	linear_velocity = _bounded_velocity(direction * minf(speed, MAX_SPEED) + _bounded_velocity(inherited_velocity))
	return true


## Queue one blast for the physics step, including requests from contact callbacks.
func request_explosion() -> bool:
	if not _can_explode():
		return false
	_explosion_requested = true
	_fuse_remaining = 0.0
	return true


func _physics_process(delta: float) -> void:
	if _exploded or is_queued_for_deletion():
		return
	_previous_velocity = linear_velocity
	if _pop_age < POP_END_SECONDS and is_finite(delta) and delta > 0.0:
		_pop_age = minf(_pop_age + delta, POP_END_SECONDS)
		_apply_pop(pop_scale(_pop_age))
	if is_finite(delta) and delta > 0.0:
		_fuse_remaining = maxf(0.0, _fuse_remaining - delta)
	if _explosion_requested or _fuse_remaining <= 0.00001:
		_exploded = true
		_fuse_remaining = 0.0
		set_physics_process(false)
		_explode()
		queue_free()


## The drawn size `age` seconds after the bomb appeared (1 = full size).
static func pop_scale(age: float) -> float:
	if not is_finite(age) or age <= 0.0:
		return 0.0
	if age < POP_PEAK_SECONDS:
		return POP_PEAK * age / POP_PEAK_SECONDS
	if age < POP_END_SECONDS:
		return lerpf(POP_PEAK, 1.0, (age - POP_PEAK_SECONDS) / (POP_END_SECONDS - POP_PEAK_SECONDS))
	return 1.0


## Size of the drawn bomb now (1 = full size).
func drawn_scale() -> float:
	return pop_scale(_pop_age)


func _apply_pop(amount: float) -> void:
	var size: float = maxf(amount, 0.001)
	for node: Node3D in _pop_rest:
		if is_instance_valid(node):
			var rest: Transform3D = _pop_rest[node]
			node.transform = Transform3D(rest.basis.scaled(Vector3.ONE * size), rest.origin * size)


func _can_explode() -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and not _exploded and not _explosion_requested


func _weapon_data() -> WeaponResource:
	return weapon if is_instance_valid(weapon) else DEFAULT_WEAPON


func _explode() -> void:
	var configured: WeaponResource = _weapon_data()
	var origin: Vector3 = global_position
	var radius: float = configured.explosion_radius
	if not origin.is_finite() or not is_finite(radius) or radius < MIN_BLAST_RADIUS:
		return
	var data: WeaponResource = configured.duplicate() as WeaponResource
	data.explosion_radius = minf(radius, MAX_BLAST_RADIUS)

	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = _blast_sphere
	if not is_equal_approx(_blast_sphere.radius, data.explosion_radius):
		var sphere: SphereShape3D = SphereShape3D.new()
		sphere.radius = data.explosion_radius
		query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, origin)
	query.collision_mask = _blast.collision_mask
	query.collide_with_areas = true
	var excluded: Array[RID] = [get_rid()]
	query.exclude = excluded

	# Snapshot the overlap before notifying subscribers, which can remove targets.
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var overlaps: Array[Dictionary] = []
	while true:
		var batch: Array[Dictionary] = space.intersect_shape(query, QUERY_BATCH)
		overlaps.append_array(batch)
		if batch.size() < QUERY_BATCH:
			break
		for overlap: Dictionary in batch:
			var collider_rid: RID = overlap["rid"]
			if not excluded.has(collider_rid):
				excluded.append(collider_rid)
		query.exclude = excluded

	EventBus.publish_explosion(origin, data.explosion_radius, data.status_effect)
	var hits: Dictionary[int, bool] = {}
	for overlap: Dictionary in overlaps:
		var candidate: Variant = overlap.get("collider")
		if not is_instance_valid(candidate) or not (candidate is Node3D):
			continue
		var target: Node3D = SpazBody.of(candidate)
		if target == null:
			target = candidate
		if not target.is_inside_tree() or target.is_queued_for_deletion():
			continue
		if target is BombBase and not (target as BombBase)._can_explode():
			continue
		var target_id: int = target.get_instance_id()
		if not hits.has(target_id):
			hits[target_id] = true
			_apply_blast(target, origin, data)


func _apply_blast(target: Node3D, origin: Vector3, data: WeaponResource) -> void:
	var target_position: Vector3 = target.global_position
	if target is SpazBody:
		(target as SpazBody).apply_weapon_blast(data, origin, _character_kick)
	var distance: float = origin.distance_to(target_position)
	if not is_finite(distance) or distance >= data.explosion_radius:
		return
	var falloff: float = clampf(1.0 - distance / data.explosion_radius, 0.0, 1.0)
	var damage_falloff: float = data.damage_falloff(distance)
	if target is RigidBody3D:
		var push: Vector3 = data.calculate_explosion_impulse(origin, target_position)
		_apply_impulse(target as RigidBody3D, push)
		if target is GameFlag:
			(target as GameFlag).knock(origin, push)
	var damage: float = maxf(0.0, data.damage) if is_finite(data.damage) else 0.0
	var stun: float = maxf(0.0, data.stun_amount) if is_finite(data.stun_amount) else 0.0
	var cause: Node3D = source if is_instance_valid(source) and source != target else null
	EventBus.publish_entity_hit(target, damage * damage_falloff, stun * falloff, cause, data.weapon_id, _source_id)


## Loose bodies: the push is a speed, the same for light and heavy ones (rigid_body.cc:909).
func _apply_impulse(rigid: RigidBody3D, push: Vector3) -> void:
	# Write a bounded velocity so same-step blasts also share a speed ceiling.
	if not rigid.freeze and not push.is_zero_approx():
		rigid.sleeping = false
		rigid.linear_velocity = _bounded_velocity(_bounded_velocity(rigid.linear_velocity) + push)


## Speed change one body part takes from this blast. Bomb types override it (land mine cap).
func _character_kick(kick: Vector3) -> Vector3:
	return kick if kick.is_finite() else Vector3.ZERO


static func _bounded_velocity(velocity: Vector3) -> Vector3:
	if not velocity.is_finite():
		return Vector3.ZERO
	var limit: Vector3 = Vector3.ONE * MAX_SPEED
	return velocity.clamp(-limit, limit).limit_length(MAX_SPEED)
