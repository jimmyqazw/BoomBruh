class_name GroupCamera
extends Camera3D
## The original's follow camera (game_camera.cc, ballistica v1.8.7, UpdatePosition / Update /
## ApplyToFrameDef). It stands at a fixed spot high above and behind the map and only slides left
## and right (`pan`, ±9 m); it never dollies in. Every area of interest — a player's head with a
## 5 m radius (spaz_node.h area_of_interest_radius_) — is clamped into the map's area-of-interest
## box; the camera aims at the middle of them and opens its field of view until all of them fit,
## widening 2.5× faster than it narrows. With none it looks at the middle of the box with the base
## 45°×30°. The radius is FeelConfig.camera_aoi_radius (the original 5). Bots are no areas of interest (spazbot.py), and a dead player stays one until its body
## is removed (the original keeps the node 2 s). With a `lead` (online: the own character, T-737; also a lone player)
## the view is as wide as ever, but the aim goes to that one instead of the middle, right to the edge of the box. Shake stays with JuiceDirector (h/v offsets).
##
## Maps give `focus_size` (X × Z of the box, centred on the map origin), and from the original map
## `camera_spot` (the camera's place, map space) and `focus_height` (the box's Y range).

const DEFAULT_FEEL: FeelConfig = preload("res://config/feel_config.tres")
const MIN_TIME_SCALE: float = 0.01
## Original constants (game_camera.cc).
const PAN_MAX: float = 9.0
const FOV_SPEED_OUT: float = 0.0025
const FOV_SPEED_IN: float = 0.001
const TARGET_SPEED: float = 0.000012
const TARGET_DAMPING: float = 0.006
const DRIFT_SPEED: float = 0.00005
const DRIFT_DAMPING: float = 0.006
const DRIFT_RANDOM: float = 0.000005
const XY_BLEND_SPEED: float = 0.0002
## With a lead the aim keeps up this many times better: running, one's own character would be 3 m ahead of it.
const LEAD_PACE: float = 2.0
const PAN_SPRING: float = 0.00004
const PAN_EDGE_SPRING: float = 0.00003
const PAN_DAMPING: float = 0.97
const MAX_STEP_MS: float = 100.0
const BASE_FOV := Vector2(45.0, 30.0)
## Original camera place: world (0, 20.5, 22) (UpdatePosition SetPosition).
const ORIGINAL_SPOT := Vector3(0.0, 20.5, 22.0)
## Maps without `camera_spot`: about the originals' camera, over the spawn floor.
const DEFAULT_SPOT_HEIGHT: float = 18.5
const DEFAULT_SPOT_BACK: float = 24.0
## Maps without `focus_height`: the box from this far under the floor to this far above it.
const DEFAULT_BOX_BELOW: float = 3.0
const DEFAULT_BOX_ABOVE: float = 7.5
const SPAWN_HEIGHT: float = 0.6

@export var feel: FeelConfig = DEFAULT_FEEL
## The map root. Left empty, the nearest ancestor (or an ancestor's child, or the `arena` an
## ancestor's child holds, like ArenaRegistry) carrying `focus_size` is used.
@export var arena: Node3D:
	set(value):
		arena = value
		_floor_y = NAN
		_smooth_next = false
## Radius of a player's area of interest; 0 or less takes FeelConfig.camera_aoi_radius (original 5,
## spaz_node.h area_of_interest_radius_).
@export var aoi_radius: float = -1.0
## Track characters announced on EventBus.character_spawned (players, not bots).
@export var track_spawns: bool = true
## When above 0, only this seat's character is followed (other players are left out of the shot).
## 0 frames every player equally, as the original does.
@export_range(0, 8) var lead_seat: int = 0
## The character this screen belongs to. The aim goes to it by FeelConfig.camera_own_focus.
var lead: Node3D
## Look for the map automatically when `arena` is empty.
@export var auto_arena: bool = true
## Move in real time, so slow motion and hitstop do not slow the camera.
@export var use_real_time: bool = true

var _targets: Dictionary[int, WeakRef] = {}
var _floor_y: float = NAN
var _smooth_next: bool = false
var _rng := RandomNumberGenerator.new()
var _clock_ms: float = 0.0
var _carry_ms: float = 0.0
## The original's camera state (world space).
var _position: Vector3 = Vector3.ZERO
var _target: Vector3 = Vector3.ZERO
var _target_smoothed: Vector3 = Vector3.ZERO
var _smooth_speed: Vector3 = Vector3.ZERO
var _drift: Vector3 = Vector3.ZERO
var _drift_speed: Vector3 = Vector3.ZERO
var _fov: Vector2 = BASE_FOV
var _fov_smoothed: Vector2 = BASE_FOV
var _x_constrained: bool = false
var _xy_blend: float = 0.0
var _pan: float = 0.0
var _pan_speed: float = 0.0
var _pan_target: float = 0.0
var _real_interest: bool = false
var _pace: float = 1.0


func _enter_tree() -> void:
	if not EventBus.character_spawned.is_connected(_on_spawned):
		EventBus.character_spawned.connect(_on_spawned)


func _ready() -> void:
	keep_aspect = Camera3D.KEEP_HEIGHT
	snap()


func _exit_tree() -> void:
	if EventBus.character_spawned.is_connected(_on_spawned):
		EventBus.character_spawned.disconnect(_on_spawned)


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


## Areas of interest right now: targets still in the scene (a dead body counts until removed).
func live_targets() -> Array[Node3D]:
	var live: Array[Node3D] = []
	for id: int in _targets.keys():
		var node: Node3D = _targets[id].get_ref() as Node3D
		if not _usable(node):
			_targets.erase(id)
		else:
			live.append(node)
	return live


## Jumps straight to the current framing (round start, arena switch).
func snap() -> void:
	_smooth_next = false
	step(0.0)


## Where the camera aims, before smoothing.
func goal_focus() -> Vector3:
	return _target


## Where it aims now.
func current_focus() -> Vector3:
	return _target_smoothed


## The field of view (x, y degrees) it is heading for, and the one it has now.
func goal_fov() -> Vector2:
	return _fov


func current_fov() -> Vector2:
	return _fov_smoothed


## The camera's place before its small drift (world space).
func spot() -> Vector3:
	return _position


## Fraction `1 − 2^(−Δt/t½)` of the remaining gap to close this step (used by JuiceDirector).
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


## Half-life of the field of view widening and narrowing (from FOV_SPEED_OUT / IN per ms).
static func fov_half_life(widening: bool) -> float:
	return log(2.0) / ((FOV_SPEED_OUT if widening else FOV_SPEED_IN) * 1000.0)


func _process(delta: float) -> void:
	var dt: float = delta
	if use_real_time:
		dt = delta / maxf(Engine.time_scale, MIN_TIME_SCALE)
	step(dt if is_finite(dt) else 0.0)


## One update of `dt` seconds (public for tests): aim, smooth, then place the camera.
func step(dt: float) -> void:
	if auto_arena and not is_instance_valid(arena):
		_find_arena()
	_update_position()
	_update(clampf(dt * 1000.0, 0.0, MAX_STEP_MS) if is_finite(dt) else 0.0)
	_apply()


## UpdatePosition: the camera's place, its aim and the field of view that fits every area of interest.
func _update_position() -> void:
	var frame: Transform3D = _frame()
	var spot_local: Vector3 = _spot_local()
	if not _smooth_next:
		_pan = 0.0
		_pan_speed = 0.0
		_pan_target = 0.0
	var jitter: float = (sin(_clock_ms / 108.0) * 0.4 + sin(_clock_ms / 268.0)) * 0.05
	_position = frame * (spot_local + Vector3(_pan + jitter, 0.0, 0.0))
	# Closer than the original spot: slide toward where the camera is looking, so it follows the
	# action in depth too. The field of view below is fitted from here, so framing stays tight.
	var near: float = camera_distance()
	if near < 1.0 and _smooth_next and _target_smoothed.is_finite():
		_position = _target_smoothed + (_position - _target_smoothed) * near
	var box: AABB = _box_local()
	var interest: Array[Vector3] = []
	for node: Node3D in live_targets():
		var at: Vector3 = _interest_point(node)
		if at.is_finite():
			interest.append(frame.affine_inverse() * at)
	var radius: float = interest_radius()
	var x_min: float
	var x_max: float
	if interest.is_empty():
		var middle: Vector3 = box.get_center()
		x_min = middle.x
		x_max = middle.x
		_target = frame * middle
		_fov = BASE_FOV
		_real_interest = false
		_pace = 1.0
	else:
		var lo := Vector3.INF
		var hi := -Vector3.INF
		var clamped: Array[Vector3] = []
		for at: Vector3 in interest:
			var inside: Vector3 = _clamp_sphere(at, radius, box)
			clamped.append(inside)
			lo = lo.min(inside - Vector3.ONE * radius)
			hi = hi.max(inside + Vector3.ONE * radius)
		x_min = lo.x
		x_max = hi.x
		var aim: Vector3 = frame * ((lo + hi) * 0.5)
		var forward: Vector3 = (aim - _position).normalized()
		var side: Vector3 = forward.cross(Vector3.UP).normalized()
		var up: Vector3 = side.cross(forward).normalized()
		var angle_x := Vector2(INF, -INF)
		var angle_y := Vector2(INF, -INF)
		var corner: Vector3 = (side + up) * radius
		for inside: Vector3 in clamped:
			for sample: float in [-1.0, 1.0]:
				var to_point: Vector3 = (frame * inside + corner * sample - _position).normalized()
				var up_amt: float = to_point.dot(up)
				var side_amt: float = to_point.dot(side)
				var ax: float = 0.0 if absf(side_amt) < 0.001 else rad_to_deg((to_point - up * up_amt).angle_to(forward))
				var ay: float = 0.0 if absf(up_amt) < 0.001 else rad_to_deg((to_point - side * side_amt).angle_to(forward))
				if side_amt > 0.0:
					ax = -ax
				if up_amt > 0.0:
					ay = -ay
				angle_x = Vector2(minf(angle_x.x, ax), maxf(angle_x.y, ax))
				angle_y = Vector2(minf(angle_y.x, ay), maxf(angle_y.y, ay))
		var turn_x: float = 0.5 * (angle_x.x + angle_x.y)
		var turn_y: float = 0.5 * (angle_y.x + angle_y.y)
		var look: Vector3 = aim - _position
		look = look.rotated(up, deg_to_rad(turn_x))
		look = look.rotated(side, deg_to_rad(-turn_y))
		_target = _position + look
		_fov = Vector2(angle_x.y - angle_x.x, angle_y.y - angle_y.x)
		_real_interest = true
		_pace = 1.0
		var own: Node3D = lead_target()
		if own != null:
			var at: Vector3 = _interest_point(own)
			if at.is_finite():
				var focus: float = own_focus()
				var inside: Vector3 = _clamp_sphere(frame.affine_inverse() * at, 0.0, box)
				_target = _target.lerp(frame * inside, focus)
				x_min = lerpf((x_min + x_max) * 0.5, inside.x, focus)
				x_max = x_min
				_pace = lerpf(1.0, LEAD_PACE, focus)
	_pan_target = clampf((x_min + x_max) * 0.5 - spot_local.x, -PAN_MAX, PAN_MAX)


## Update: field of view, aim and pan ease toward their goals, millisecond by millisecond.
func _update(elapsed_ms: float) -> void:
	if not _smooth_next:
		_fov_smoothed = _fov
		_target_smoothed = _target
		_smooth_speed = Vector3.ZERO
		_xy_blend = 1.0 if _x_constrained else 0.0
		return
	_clock_ms += elapsed_ms
	var diff: Vector2 = _fov - _fov_smoothed
	_fov_smoothed.x += elapsed_ms * diff.x * (FOV_SPEED_OUT if diff.x > 0.0 else FOV_SPEED_IN)
	_fov_smoothed.y += elapsed_ms * diff.y * (FOV_SPEED_OUT if diff.y > 0.0 else FOV_SPEED_IN)
	if _x_constrained:
		_xy_blend = minf(1.0, _xy_blend + elapsed_ms * (1.0 - _xy_blend) * XY_BLEND_SPEED)
	else:
		_xy_blend = maxf(0.0, _xy_blend - elapsed_ms * _xy_blend * XY_BLEND_SPEED * elapsed_ms)
	# A small, slow wander of the aim and of the camera itself.
	_smooth_speed += Vector3(_rng.randf() - 0.5, _rng.randf() - 0.5, _rng.randf() - 0.5) * elapsed_ms * DRIFT_RANDOM
	if _rng.randf() < 0.1:
		_drift_speed += Vector3(_rng.randf() - 0.5, _rng.randf() - 0.5, _rng.randf() - 0.5) * elapsed_ms * DRIFT_RANDOM * 4.0
	var speed: float = TARGET_SPEED if _real_interest else TARGET_SPEED * 0.5
	speed *= _pace * _pace
	_carry_ms += elapsed_ms
	var local_x: float = _pan
	while _carry_ms >= 1.0:
		_carry_ms -= 1.0
		_smooth_speed += (_target - _target_smoothed) * speed
		_smooth_speed *= 1.0 - TARGET_DAMPING * _pace
		_target_smoothed += _smooth_speed
		_drift_speed += -_drift * DRIFT_SPEED
		_drift_speed *= 1.0 - DRIFT_DAMPING
		_drift += _drift_speed
		_pan_speed += PAN_SPRING * (_pan_target - local_x)
		_pan_speed *= PAN_DAMPING
		if local_x > PAN_MAX:
			_pan_speed -= (local_x - PAN_MAX) * PAN_EDGE_SPRING
		if local_x < -PAN_MAX:
			_pan_speed -= (local_x + PAN_MAX) * PAN_EDGE_SPRING
		_pan += _pan_speed


## ApplyToFrameDef: fit the field of view to the screen's shape and place the camera.
func _apply() -> void:
	var fov_y: float = clampf(_fov_smoothed.y, 1.0, 120.0)
	var fov_x: float = clampf(_fov_smoothed.x, 1.0, 120.0)
	var ratio: float = _aspect()
	_x_constrained = fov_x / fov_y >= ratio
	if not _smooth_next:
		_xy_blend = 1.0 if _x_constrained else 0.0
	fov_y = _xy_blend * (fov_x / ratio) + (1.0 - _xy_blend) * fov_y
	keep_aspect = Camera3D.KEEP_HEIGHT
	fov = clampf(maxf(5.0, fov_y), 1.0, 179.0)
	var from: Vector3 = _position + _drift * 2.0
	if from.is_finite() and _target_smoothed.is_finite() and not from.is_equal_approx(_target_smoothed):
		look_at_from_position(from, _target_smoothed, Vector3.UP)
	_smooth_next = true


## The radius every area of interest has now.
func interest_radius() -> float:
	if is_finite(aoi_radius) and aoi_radius > 0.0:
		return minf(aoi_radius, 50.0)
	if feel != null and is_finite(feel.camera_aoi_radius) and feel.camera_aoi_radius > 0.0:
		return minf(feel.camera_aoi_radius, 50.0)
	return 5.0


## The one the aim goes to: `lead`, or the only target there is; null for the middle of all.
func lead_target() -> Node3D:
	var live: Array[Node3D] = live_targets()
	if is_instance_valid(lead) and live.has(lead):
		return lead
	return live[0] if live.size() == 1 else null


## 0 the middle of all players, 1 the own character in the middle of the picture.
func own_focus() -> float:
	return clampf(feel.camera_own_focus, 0.0, 1.0) if feel != null and is_finite(feel.camera_own_focus) else 0.0


## Share of the original camera distance (1 = the original spot).
func camera_distance() -> float:
	if feel != null and is_finite(feel.camera_distance) and feel.camera_distance > 0.0:
		return clampf(feel.camera_distance, 0.3, 1.0)
	return 1.0


## Where a target's area of interest sits: a character's head, else the node itself.
func _interest_point(node: Node3D) -> Vector3:
	var body: SpazBody = node as SpazBody
	if body != null and not body.parts.is_empty():
		return body.head().global_position
	return node.global_position


## The sphere's centre kept inside the box by its radius; centred on an axis the sphere overfills.
static func _clamp_sphere(at: Vector3, radius: float, box: AABB) -> Vector3:
	var out: Vector3 = at
	for axis: int in 3:
		var lo: float = box.position[axis]
		var hi: float = box.end[axis]
		if radius * 2.0 > hi - lo:
			out[axis] = (lo + hi) * 0.5
		else:
			out[axis] = clampf(at[axis], lo + radius, hi - radius)
	return out


## The map's frame (world from map space); its origin is the focus box centre.
func _frame() -> Transform3D:
	if is_instance_valid(arena) and arena.is_inside_tree():
		return Transform3D(Basis.IDENTITY, arena.global_position)
	return Transform3D.IDENTITY


## The area-of-interest box in map space.
func _box_local() -> AABB:
	var half: Vector2 = _focus_half()
	if half.x <= 0.0 or half.y <= 0.0:
		half = Vector2(10.0, 7.0)
	var height: Vector2 = _focus_height()
	return AABB(Vector3(-half.x, height.x, -half.y), Vector3(half.x * 2.0, maxf(height.y - height.x, 0.01), half.y * 2.0))


func _focus_height() -> Vector2:
	if is_instance_valid(arena) and arena.has_meta(&"focus_height") and arena.get_meta(&"focus_height") is Vector2:
		var height: Vector2 = arena.get_meta(&"focus_height")
		if height.is_finite() and height.y > height.x:
			return height
	var floor_y: float = _arena_floor()
	return Vector2(floor_y - DEFAULT_BOX_BELOW, floor_y + DEFAULT_BOX_ABOVE)


## The camera's place in map space (the original's world (0, 20.5, 22) moved into the map's frame).
func _spot_local() -> Vector3:
	if is_instance_valid(arena) and arena.has_meta(&"camera_spot") and arena.get_meta(&"camera_spot") is Vector3:
		var spot_at: Vector3 = arena.get_meta(&"camera_spot")
		if spot_at.is_finite():
			return spot_at
	return Vector3(0.0, _arena_floor() + DEFAULT_SPOT_HEIGHT, DEFAULT_SPOT_BACK)


## The local height of the spawn floor (spawn markers stand SPAWN_HEIGHT above it).
func _arena_floor() -> float:
	if is_finite(_floor_y):
		return _floor_y
	if not is_instance_valid(arena):
		return 0.0
	var total: float = 0.0
	var count: int = 0
	var spawns: Node = arena.get_node_or_null(^"SpawnPoints")
	if spawns != null:
		for child: Node in spawns.get_children():
			var marker := child as Node3D
			if marker != null and marker.position.is_finite():
				total += marker.position.y
				count += 1
	_floor_y = total / float(count) - SPAWN_HEIGHT if count > 0 else 0.0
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


func _aspect() -> float:
	if not is_inside_tree():
		return BASE_FOV.x / BASE_FOV.y
	var size: Vector2 = get_viewport().get_visible_rect().size
	return size.x / maxf(size.y, 1.0) if size.x > 0.0 and size.y > 0.0 else BASE_FOV.x / BASE_FOV.y


## Players are areas of interest; bots (with an AI brain) are not (spazbot.py is_area_of_interest False).
func _on_spawned(character: Node3D, _seat: int) -> void:
	if track_spawns and is_instance_valid(character) and character.get_node_or_null(^"Brain") == null \
			and (lead_seat <= 0 or _seat == lead_seat):
		add_target(character)


static func _usable(node: Node3D) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()
