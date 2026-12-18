class_name GroupCamera
extends Camera3D
## Dynamic group camera (T-601, DESIGN_ACTIVE §5.3). Frames every live tracked character:
## pads their bounding box, clamps its centre to the arena's focus box, then backs off along a
## fixed pitch until the box fits both the horizontal and the vertical FOV of the current aspect.
## Distance eases out faster than in (half-lives, `1 − 2^(−Δt/t½)`). With nobody alive it eases
## back to the arena's focus box. Layer 8 `camera_blocker` hits move it to a higher backup angle.
## Characters join on EventBus.character_spawned and leave on character_died or death; any node
## can be framed with add_target(). Shake is not applied here: h_offset / v_offset stay free for
## T-602's JuiceDirector.

const DEFAULT_FEEL: FeelConfig = preload("res://config/feel_config.tres")
const BLOCKER_MASK: int = 1 << 7
## Standard capsule (ARCHITECTURE_CORE §1), centred on the body origin.
const BODY_RADIUS: float = 0.30
const BODY_HALF_HEIGHT: float = 0.59
const MIN_TIME_SCALE: float = 0.01
const MAX_STEP: float = 1.0
const MIN_TAN: float = 0.01
const BLOCKER_GAP: float = 0.3
const BACKUP_PITCH_STEP: float = 20.0
## Arena framing with no live target: focus box this tall, floor taken from the spawn markers.
const SPAWN_HEIGHT: float = 0.6

@export var feel: FeelConfig = DEFAULT_FEEL
## The map root. Its `focus_size` meta (X × Z, centred on its origin) bounds the framing centre.
## Left empty, the nearest ancestor (or an ancestor's child, or the `arena` an ancestor's child holds,
## like ArenaRegistry) carrying `focus_size` is used, and looked up again when that map is freed.
@export var arena: Node3D:
	set(value):
		arena = value
		_floor_y = NAN
## Original base view: 45° horizontal, 30° vertical; the tighter one for the aspect wins.
@export_range(1.0, 170.0) var base_hfov: float = 45.0
@export_range(1.0, 170.0) var base_vfov: float = 30.0
## Downward view angle; the graybox camera uses about 42.6°.
@export_range(5.0, 89.0) var pitch_degrees: float = 42.6
## Smallest framed width and depth, so a lone player is not filled edge to edge.
@export_range(0.5, 100.0) var min_frame_size: float = 6.0
## Zoom-out is 2.5× faster than zoom-in, like the original (game_camera.cc fov_speed_out 0.0025 /
## fov_speed_in 0.001); the zoom-in keeps the design's 0.35 s (T-698).
@export_range(0.0, 10.0) var expand_half_life: float = 0.14
@export_range(0.0, 10.0) var shrink_half_life: float = 0.35
@export_range(0.0, 10.0) var pan_half_life: float = 0.2
@export_range(0.1, 500.0) var min_distance: float = 4.0
@export_range(0.1, 500.0) var max_distance: float = 80.0
## Track characters announced on EventBus.character_spawned.
@export var track_spawns: bool = true
## Look for the map automatically when `arena` is empty.
@export var auto_arena: bool = true
## Ease in real time, so slow motion and hitstop do not slow the framing.
@export var use_real_time: bool = true

var _targets: Dictionary[int, WeakRef] = {}
var _focus: Vector3 = Vector3.ZERO
var _distance: float = -1.0
var _goal_focus: Vector3 = Vector3.ZERO
var _goal_distance: float = -1.0
var _floor_y: float = NAN
var _backup: bool = false


func _enter_tree() -> void:
	if not EventBus.character_spawned.is_connected(_on_spawned):
		EventBus.character_spawned.connect(_on_spawned)
	if not EventBus.character_died.is_connected(_on_died):
		EventBus.character_died.connect(_on_died)


func _ready() -> void:
	snap()


func _exit_tree() -> void:
	if EventBus.character_spawned.is_connected(_on_spawned):
		EventBus.character_spawned.disconnect(_on_spawned)
	if EventBus.character_died.is_connected(_on_died):
		EventBus.character_died.disconnect(_on_died)


func add_target(node: Node3D) -> bool:
	if not _usable(node):
		return false
	_targets[node.get_instance_id()] = weakref(node)
	return true


func remove_target(node: Node3D) -> void:
	if node != null:
		_targets.erase(node.get_instance_id())


func clear_targets() -> void:
	_targets.clear()


## Targets that are framed right now.
func live_targets() -> Array[Node3D]:
	var live: Array[Node3D] = []
	for id: int in _targets.keys():
		var node: Node3D = _targets[id].get_ref() as Node3D
		if not is_instance_valid(node) or node.is_queued_for_deletion():
			_targets.erase(id)
		elif _alive(node):
			live.append(node)
	return live


## Jumps straight to the current goal (round start, arena switch).
func snap() -> void:
	_update_goal()
	_focus = _goal_focus
	_distance = _goal_distance
	_place()


func goal_focus() -> Vector3:
	return _goal_focus


func goal_distance() -> float:
	return _goal_distance


func current_distance() -> float:
	return _distance


## Tangents of the half view angles for an aspect, after picking the tighter base axis.
func view_tangents(aspect: float) -> Vector2:
	var tan_h: float = maxf(tan(deg_to_rad(_hfov()) * 0.5), MIN_TAN)
	var tan_v: float = maxf(tan(deg_to_rad(_vfov()) * 0.5), MIN_TAN)
	if not is_finite(aspect) or aspect <= 0.0:
		aspect = tan_h / tan_v
	if aspect >= tan_h / tan_v:
		return Vector2(tan_v * aspect, tan_v)
	return Vector2(tan_h, tan_h / aspect)


## Fraction `1 − 2^(−dt/half_life)` of the remaining gap to close this step.
static func ease_alpha(dt: float, half_life: float) -> float:
	if not is_finite(dt) or dt <= 0.0:
		return 0.0
	if is_nan(half_life):
		return 1.0
	if half_life <= 0.0:
		return 1.0
	if is_inf(half_life):
		return 0.0
	return clampf(1.0 - pow(2.0, -dt / half_life), 0.0, 1.0)


func _process(delta: float) -> void:
	var dt: float = delta
	if use_real_time:
		dt = delta / maxf(Engine.time_scale, MIN_TIME_SCALE)
	step(clampf(dt, 0.0, MAX_STEP) if is_finite(dt) else 0.0)


## One smoothing step of `dt` seconds (public for tests).
func step(dt: float) -> void:
	_update_goal()
	if _distance < 0.0:
		snap()
		return
	var half: float = expand_half_life if _goal_distance > _distance else shrink_half_life
	_distance = lerpf(_distance, _goal_distance, ease_alpha(dt, half))
	_focus = _focus.lerp(_goal_focus, ease_alpha(dt, pan_half_life))
	_place()


func _update_goal() -> void:
	if auto_arena and not is_instance_valid(arena):
		_find_arena()
	var box: AABB = _frame_box()
	if not box.position.is_finite() or not box.size.is_finite():
		return
	var centre: Vector3 = box.get_center()
	var limit: Vector2 = _focus_half()
	if limit.x > 0.0 and limit.y > 0.0 and is_instance_valid(arena):
		var local: Vector3 = arena.global_position
		centre.x = clampf(centre.x, local.x - limit.x, local.x + limit.x)
		centre.z = clampf(centre.z, local.z - limit.y, local.z + limit.y)
	box.position = centre - box.size * 0.5
	var fit: float = _fit_distance(box, centre)
	if is_finite(fit):
		_goal_focus = centre
		_goal_distance = clampf(fit, minf(min_distance, max_distance), maxf(min_distance, max_distance))
	if _goal_distance < 0.0:
		_goal_focus = centre
		_goal_distance = clampf(min_distance, 0.1, 500.0)


## Live targets' padded box, or the arena focus box with nobody to frame.
func _frame_box() -> AABB:
	var live: Array[Node3D] = live_targets()
	if live.is_empty():
		return _arena_box()
	var box := AABB()
	var first: bool = true
	for node: Node3D in live:
		var at: Vector3 = node.global_position
		if not at.is_finite():
			continue
		var body := AABB(at - Vector3(BODY_RADIUS, BODY_HALF_HEIGHT, BODY_RADIUS),
			Vector3(BODY_RADIUS, BODY_HALF_HEIGHT, BODY_RADIUS) * 2.0)
		box = body if first else box.merge(body)
		first = false
	if first:
		return _arena_box()
	var pad: float = _padding()
	box = box.grow(pad)
	var size: Vector3 = box.size
	var grow_x: float = maxf(0.0, min_frame_size - size.x) * 0.5
	var grow_z: float = maxf(0.0, min_frame_size - size.z) * 0.5
	box.position -= Vector3(grow_x, 0.0, grow_z)
	box.size += Vector3(grow_x, 0.0, grow_z) * 2.0
	return box


func _arena_box() -> AABB:
	if not is_instance_valid(arena) or not arena.is_inside_tree():
		if _goal_distance > 0.0:
			var hold: float = min_frame_size * 0.5
			return AABB(_goal_focus - Vector3(hold, 0.5, hold), Vector3(hold * 2.0, 1.0, hold * 2.0))
		return AABB(Vector3(-min_frame_size, 0.0, -min_frame_size) * 0.5, Vector3(min_frame_size, 1.0, min_frame_size))
	var half: Vector2 = _focus_half()
	if half.x <= 0.0 or half.y <= 0.0:
		half = Vector2(min_frame_size, min_frame_size) * 0.5
	var floor_y: float = _arena_floor()
	var centre: Vector3 = arena.global_position
	return AABB(Vector3(centre.x - half.x, floor_y, centre.z - half.y), Vector3(half.x * 2.0, SPAWN_HEIGHT * 2.0, half.y * 2.0))


func _arena_floor() -> float:
	if is_finite(_floor_y):
		return _floor_y
	var total: float = 0.0
	var count: int = 0
	var spawns: Node = arena.get_node_or_null(^"SpawnPoints")
	if spawns != null:
		for child: Node in spawns.get_children():
			var marker := child as Node3D
			if marker != null and marker.global_position.is_finite():
				total += marker.global_position.y
				count += 1
	_floor_y = total / float(count) - SPAWN_HEIGHT if count > 0 else arena.global_position.y
	return _floor_y


## Finds the map when none was given: an ancestor, a child of an ancestor, or the `arena` such a child
## holds, with `focus_size`.
func _find_arena() -> void:
	if is_instance_valid(arena) or not is_inside_tree():
		return
	var node: Node = get_parent()
	while node != null:
		if node is Node3D and node.has_meta(&"focus_size"):
			arena = node as Node3D
			return
		for child: Node in node.get_children():
			if child is Node3D and child != self and child.has_meta(&"focus_size"):
				arena = child as Node3D
				return
			# An arena switcher (ArenaRegistry) holding the live map in its `arena` property.
			var held: Variant = child.get(&"arena") if child != self else null
			if held is Node3D and is_instance_valid(held) and (held as Node3D).has_meta(&"focus_size"):
				arena = held as Node3D
				return
		node = node.get_parent()


func _focus_half() -> Vector2:
	if not is_instance_valid(arena) or not arena.has_meta(&"focus_size"):
		return Vector2.ZERO
	var size: Variant = arena.get_meta(&"focus_size")
	if not size is Vector2 or not (size as Vector2).is_finite():
		return Vector2.ZERO
	return ((size as Vector2) * 0.5).max(Vector2.ZERO)


## Smallest distance along the view axis at which every box corner fits both half angles.
func _fit_distance(box: AABB, centre: Vector3) -> float:
	var tangents: Vector2 = view_tangents(_aspect())
	var basis: Basis = _view_basis(pitch_degrees)
	var right: Vector3 = basis.x
	var up: Vector3 = basis.y
	var forward: Vector3 = -basis.z
	var need: float = 0.0
	for i: int in 8:
		var offset: Vector3 = box.get_endpoint(i) - centre
		var depth: float = offset.dot(forward)
		need = maxf(need, absf(offset.dot(right)) / tangents.x - depth)
		need = maxf(need, absf(offset.dot(up)) / tangents.y - depth)
	return need


func _place() -> void:
	if not _focus.is_finite() or not is_finite(_distance):
		return
	var tangents: Vector2 = view_tangents(_aspect())
	var base: Vector2 = view_tangents(-1.0)
	if tangents.x / tangents.y >= base.x / base.y - 0.0001:
		keep_aspect = Camera3D.KEEP_HEIGHT
		fov = _vfov()
	else:
		keep_aspect = Camera3D.KEEP_WIDTH
		fov = _hfov()
	var view: Basis = _view_basis(pitch_degrees)
	var spot: Vector3 = _focus + view.z * _distance
	_backup = false
	if _blocked(_focus, spot):
		var high: Basis = _view_basis(minf(pitch_degrees + BACKUP_PITCH_STEP, 85.0))
		var high_spot: Vector3 = _focus + high.z * _distance
		var hit: Dictionary = _blocker_hit(_focus, high_spot)
		view = high
		spot = high_spot
		_backup = true
		if not hit.is_empty():
			var at: Vector3 = hit["position"]
			spot = at + (_focus - at).normalized() * BLOCKER_GAP if _focus.distance_squared_to(at) > BLOCKER_GAP * BLOCKER_GAP else _focus + high.z * BLOCKER_GAP
	global_transform = Transform3D(view, spot)


## True when the last placement used the higher backup angle.
func using_backup() -> bool:
	return _backup


func _blocked(from: Vector3, to: Vector3) -> bool:
	return not _blocker_hit(from, to).is_empty()


func _blocker_hit(from: Vector3, to: Vector3) -> Dictionary:
	if not is_inside_tree() or get_world_3d() == null or from.is_equal_approx(to):
		return {}
	var query := PhysicsRayQueryParameters3D.create(from, to, BLOCKER_MASK)
	query.collide_with_areas = true
	return get_world_3d().direct_space_state.intersect_ray(query)


## Camera basis looking down `pitch` degrees toward -Z (+Z points from the focus to the camera).
static func _view_basis(pitch: float) -> Basis:
	return Basis(Vector3.RIGHT, -deg_to_rad(clampf(pitch, 1.0, 89.0)))


func _hfov() -> float:
	return clampf(base_hfov, 1.0, 170.0) if is_finite(base_hfov) else 45.0


func _vfov() -> float:
	return clampf(base_vfov, 1.0, 170.0) if is_finite(base_vfov) else 30.0


func _aspect() -> float:
	if not is_inside_tree():
		return -1.0
	var size: Vector2 = get_viewport().get_visible_rect().size
	return size.x / maxf(size.y, 1.0)


func _padding() -> float:
	var pad: float = feel.padding_margin if feel != null else 1.0
	return clampf(pad, 0.0, 50.0) if is_finite(pad) else 1.0


func _on_spawned(character: Node3D, _seat: int) -> void:
	if track_spawns:
		add_target(character)


func _on_died(character: Node3D, _killer: Node3D) -> void:
	remove_target(character)


static func _usable(node: Node3D) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()


static func _alive(node: Node3D) -> bool:
	if not _usable(node):
		return false
	var health: HealthComponent = node.get_node_or_null(^"Health") as HealthComponent
	return health == null or not health.is_dead
