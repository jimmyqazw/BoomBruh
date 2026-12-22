class_name ArenaRegistry
extends Node3D
## Queue a switch from any gameplay callback. Only the latest pending request is installed.
signal arena_changed(id: StringName, arena: Node3D)

const MAPS: Dictionary[StringName, PackedScene] = {
	&"shroom": preload("res://scenes/arenas/arena_shroom.tscn"),
	&"bridgit": preload("res://scenes/arenas/arena_bridgit.tscn"),
	&"hockey": preload("res://scenes/arenas/arena_hockey.tscn"),
	&"football": preload("res://scenes/arenas/arena_football.tscn"),
	&"crag": preload("res://scenes/arenas/arena_crag.tscn"),
	&"rampage": preload("res://scenes/arenas/arena_rampage.tscn"),
	&"lake": preload("res://scenes/arenas/arena_lake.tscn"),
	&"rail": preload("res://scenes/arenas/arena_rail.tscn"),
}
enum Kind { TEAM, FREE_FOR_ALL, ITEM, WAVE }
const ANCHORS: Array[NodePath] = [^"SpawnPoints", ^"SpawnPoints", ^"ItemPoints", ^"WavePoints"]
var active_id: StringName
var arena: Node3D
var _pending: StringName
var _queued: bool = false
var _cursor: Dictionary[int, int] = {}
var _reserved: Dictionary[Vector3, int] = {}
var _clearance := CapsuleShape3D.new()

func _init() -> void:
	_clearance.radius = 0.34
	_clearance.height = 1.18

func switch_arena(id: StringName) -> bool:
	if not is_inside_tree() or is_queued_for_deletion() or not MAPS.has(id):
		return false
	_pending = id
	if not _queued:
		_queued = true
		_install.call_deferred()
	return true

func _install() -> void:
	_queued = false
	if not is_inside_tree() or is_queued_for_deletion():
		return
	var id: StringName = _pending
	if id == active_id and is_instance_valid(arena):
		return
	ModelSkin.warm_props()
	var next := MAPS[id].instantiate() as Node3D
	if is_instance_valid(arena):
		remove_child(arena)
		arena.queue_free()
	_cursor.clear()
	_reserved.clear()
	arena = next
	active_id = id
	add_child(arena)
	arena_changed.emit(id, arena)

## Returns null when no safe anchor is available. Callers may retry next physics step.
## A reservation bridges the delay before a newly spawned body enters the physics world.
func reserve_spawn(kind: Kind, team: int = 0) -> Marker3D:
	if kind < 0 or kind >= ANCHORS.size() or (kind == Kind.TEAM and team not in [1, 2]):
		return null
	if not is_instance_valid(arena) or not arena.is_inside_tree() or arena.is_queued_for_deletion() or _queued:
		return null
	var folder := arena.get_node_or_null(ANCHORS[kind])
	if folder == null or folder.get_child_count() == 0:
		return null
	var frame: int = Engine.get_physics_frames()
	for p: Vector3 in _reserved.keys():
		if _reserved[p] < frame:
			_reserved.erase(p)
	var key: int = int(kind) * 3 + (team if kind == Kind.TEAM else 0)
	var count: int = folder.get_child_count()
	for offset: int in count:
		var index: int = (_cursor.get(key, 0) + offset) % count
		var marker := folder.get_child(index) as Marker3D
		if marker == null or marker.is_queued_for_deletion():
			continue
		if kind == Kind.TEAM and marker.get_meta(&"team", 0) != team:
			continue
		var point: Vector3 = marker.global_position
		if _safe(point):
			_reserved[point] = frame + 2
			_cursor[key] = (index + 1) % count
			return marker
	return null

func _safe(point: Vector3) -> bool:
	if not point.is_finite():
		return false
	for taken: Vector3 in _reserved:
		if point.distance_squared_to(taken) < 0.7 * 0.7:
			return false
	var space := get_world_3d().direct_space_state
	var shape := PhysicsShapeQueryParameters3D.new()
	shape.shape = _clearance
	shape.transform.origin = point
	# Solid geometry, fall zones, players, ragdolls, throwables, blast volumes and pickups.
	shape.collision_mask = 1 | 2 | 4 | 8 | 16 | 32 | 64
	shape.collide_with_areas = true
	if not space.intersect_shape(shape, 1).is_empty():
		return false
	for offset: Vector3 in [Vector3.ZERO, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var start: Vector3 = point + offset * _clearance.radius
		var ray := PhysicsRayQueryParameters3D.create(start, start + Vector3.DOWN * 0.95, 1)
		var hit: Dictionary = space.intersect_ray(ray)
		if hit.is_empty() or (hit.normal as Vector3).y < 0.7 or not arena.is_ancestor_of(hit.collider):
			return false
	return true
