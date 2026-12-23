class_name AIPerception
extends RefCounted

const RADIUS: float = 0.35
var _sphere := SphereShape3D.new()
var _query := PhysicsShapeQueryParameters3D.new()
var _ray := PhysicsRayQueryParameters3D.new()

func _init() -> void:
	_query.shape = _sphere
	_ray.collision_mask = 1

## Same key as TeamManager.TEAM_META (not referenced, to keep the AI free of match scripts).
const TEAM_META: StringName = &"team"

static func flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)

static func live(node: Node) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()

static func aim(offset: Vector2, velocity: Vector2, lead: float) -> Vector2:
	if not offset.is_finite() or not velocity.is_finite() or not is_finite(lead):
		return Vector2.ZERO
	return offset + velocity.limit_length(120.0) * offset.length() * 0.3 * clampf(lead, 0.0, 1.0)

func nearby(actor: SpazBody, radius: float, mask: int) -> Array[Dictionary]:
	_sphere.radius = radius
	_query.transform = Transform3D(Basis.IDENTITY, actor.global_position)
	_query.collision_mask = mask
	return actor.get_world_3d().direct_space_state.intersect_shape(_query, 128)

## Inside a match (TeamManager sets the `team` meta) bots go for anyone on another team, bots
## included; outside one they only go for non-bots, as before (T-498).
func target(actor: SpazBody) -> SpazBody:
	var best: SpazBody
	var closest: float = INF
	var team: Variant = actor.get_meta(TEAM_META) if actor.has_meta(TEAM_META) else null
	for hit: Dictionary in nearby(actor, 64.0, 4):
		var other: SpazBody = SpazBody.of(hit.collider)
		if not live(other) or other == actor:
			continue
		if team == null:
			if other.is_in_group(&"ai_bots"):
				continue
		elif other.has_meta(TEAM_META) and other.get_meta(TEAM_META) == team:
			continue
		var hp := other.get_node_or_null("Health") as HealthComponent
		if not live(hp) or hp.is_dead:
			continue
		var offset: Vector3 = other.global_position - actor.global_position
		var distance: float = flat(offset).length_squared()
		if offset.y >= -5.0 and distance < closest:
			closest = distance
			best = other
	return best

func threat(actor: SpazBody, held: RigidBody3D) -> BombBase:
	var nearest: BombBase
	var margin: float = INF
	for hit: Dictionary in nearby(actor, 8.0, 16):
		var bomb := hit.collider as BombBase
		if not live(bomb) or held == bomb or not is_instance_valid(bomb.weapon):
			continue
		var distance: float = actor.global_position.distance_to(blast_position(bomb)) - bomb.weapon.explosion_radius
		if distance <= RADIUS and distance < margin:
			nearest = bomb
			margin = distance
	return nearest

## Extrapolate rolling bombs over the immediate reaction window.
static func blast_position(bomb: BombBase) -> Vector3:
	var velocity: Vector2 = flat(bomb.linear_velocity).limit_length(12.0)
	var horizon: float = clampf(bomb.get_fuse_time_left(), 0.0, 0.25)
	return bomb.global_position + Vector3(velocity.x, 0, velocity.y) * horizon

## Probe the entire corridor, including intermediate footing and chest-height walls.
func safe(actor: SpazBody, heading: Vector2, length: float) -> bool:
	if heading.is_zero_approx() or not heading.is_finite() or not is_finite(length) or length > 16.0:
		return false
	var direction := Vector3(heading.x, 0, heading.y).normalized()
	var space := actor.get_world_3d().direct_space_state
	var start: Vector3 = actor.global_position
	_ray.from = start + Vector3.UP * 0.25
	_ray.to = _ray.from + direction * length
	if not space.intersect_ray(_ray).is_empty():
		return false
	for zone: Node in actor.get_tree().get_nodes_in_group(&"ai_avoid"):
		if zone.has_method(&"blocks") and bool(zone.call(&"blocks", start, start + direction * length)):
			return false
	var steps: int = maxi(1, ceili(length / 0.4))
	var height: float = start.y
	for i: int in range(1, steps + 1):
		var foot: Vector3 = start + direction * length * float(i) / float(steps)
		foot.y = height
		_ray.from = foot + Vector3.UP * 0.45
		_ray.to = foot + Vector3.DOWN * (1.45 if i == 1 else 0.55)
		var hit: Dictionary = space.intersect_ray(_ray)
		if hit.is_empty() or (hit.normal as Vector3).y < 0.70:
			return false
		height = (hit.position as Vector3).y
	return true


## The way out of an arena hazard about to strike where the actor stands (a railway track before a train), or zero.
## Hazards join the group "ai_avoid" and answer escape(at: Vector3) -> Vector2 and blocks(from, to) -> bool.
func escape(actor: SpazBody) -> Vector2:
	if not live(actor) or not actor.is_inside_tree():
		return Vector2.ZERO
	for zone: Node in actor.get_tree().get_nodes_in_group(&"ai_avoid"):
		if zone.has_method(&"escape"):
			var out: Vector2 = zone.call(&"escape", actor.global_position)
			if not out.is_zero_approx():
				return out
	return Vector2.ZERO
