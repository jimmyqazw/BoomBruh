extends Node3D
## T-601 R2: dynamic group camera framing, smoothing, edge cases and lifecycle.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m6_camera.tscn

const SHROOM: PackedScene = preload("res://scenes/arenas/arena_shroom.tscn")
const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const WIDE := Vector2i(1280, 720)
const NARROW := Vector2i(540, 960)
const ULTRAWIDE := Vector2i(1920, 640)
const EDGE_MARGIN: float = 0.02

var _checks: int = 0
var _failures: int = 0
var _arena: Node3D
var _view: SubViewport
var _camera: GroupCamera


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_arena = SHROOM.instantiate() as Node3D
	add_child(_arena)
	_view = SubViewport.new()
	_view.size = WIDE
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_view)
	_camera = _new_camera()
	await _frames(2)
	_empty_arena()
	_groups()
	_aspects()
	_smoothing()
	await _deaths()
	_edges()
	await _blocker()
	_auto_arena()
	_extremes()
	_rapid()
	await _cycles()
	print("T-601 CAMERA %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _new_camera() -> GroupCamera:
	var camera := GroupCamera.new()
	camera.arena = _arena
	camera.track_spawns = false
	_view.add_child(camera)
	camera.current = true
	return camera


func _empty_arena() -> void:
	_camera.clear_targets()
	_camera.snap()
	var focus: Vector3 = _camera.goal_focus()
	_check(absf(focus.x) < 0.01 and absf(focus.z) < 0.01 and _camera.goal_distance() > 0.0,
		"nobody alive: frames the arena focus box centre (d=%.2f)" % _camera.goal_distance())
	var size: Vector2 = _arena.get_meta(&"focus_size")
	var y: float = focus.y
	var corners: Array[Vector3] = []
	for sx: float in [-0.5, 0.5]:
		for sz: float in [-0.5, 0.5]:
			corners.append(Vector3(size.x * sx, y, size.y * sz))
	_check(_all_visible(corners), "nobody alive: the whole focus box is on screen")


## Players spread to the focus box corners and centre, 1, 2, 4 and 8 of them.
func _groups() -> void:
	var size: Vector2 = _arena.get_meta(&"focus_size")
	var half := Vector3(size.x * 0.4, 0.0, size.y * 0.4)
	var spots: Array[Vector3] = [Vector3.ZERO, Vector3(-half.x, 0, -half.z), Vector3(half.x, 0, half.z),
		Vector3(-half.x, 0, half.z), Vector3(half.x, 0, -half.z), Vector3(0, 0, -half.z),
		Vector3(0, 0, half.z), Vector3(half.x, 0, 0)]
	var heights: Array[String] = []
	for count: int in [1, 2, 4, 8]:
		var markers: Array[Node3D] = _markers(spots.slice(0, count).map(func(p: Vector3) -> Vector3: return p + Vector3(0, 2.3, 0)))
		_camera.snap()
		var points: Array[Vector3] = []
		for marker: Node3D in markers:
			points.append(marker.global_position + Vector3(0, 0.59, 0))
			points.append(marker.global_position - Vector3(0, 0.59, 0))
		_check(_all_visible(points) and _camera.global_position.is_finite(),
			"%d player(s): every body is on screen (d=%.2f)" % [count, _camera.goal_distance()])
		heights.append("%d:%.1f%%" % [count, _screen_height(markers[0]) * 100.0])
		_free_all(markers)
	print("T-601 CHARACTER_SCREEN_HEIGHT %s" % " ".join(heights))
	var lone: Array[Node3D] = _markers([Vector3(0, 2.3, 0)])
	_camera.snap()
	_check(_screen_height(lone[0]) < 0.35 and _camera.goal_distance() >= _camera.min_distance,
		"one player keeps the minimum framing (%.1f%% of the height)" % (_screen_height(lone[0]) * 100.0))
	_free_all(lone)


func _aspects() -> void:
	var size: Vector2 = _arena.get_meta(&"focus_size")
	var spots: Array[Vector3] = [Vector3(-size.x * 0.4, 2.3, 0), Vector3(size.x * 0.4, 2.3, 0),
		Vector3(0, 2.3, -size.y * 0.4), Vector3(0, 2.3, size.y * 0.4)]
	var markers: Array[Node3D] = _markers(spots)
	for aspect: Vector2i in [NARROW, ULTRAWIDE, WIDE]:
		_view.size = aspect
		_camera.snap()
		var points: Array[Vector3] = []
		for marker: Node3D in markers:
			points.append(marker.global_position)
		var axis: String = "height" if _camera.keep_aspect == Camera3D.KEEP_HEIGHT else "width"
		_check(_all_visible(points), "%dx%d: four spread players fit (keeps %s, fov %.0f)" % [aspect.x, aspect.y, axis, _camera.fov])
	_view.size = NARROW
	_camera.snap()
	var narrow: bool = _camera.keep_aspect == Camera3D.KEEP_WIDTH and is_equal_approx(_camera.fov, 45.0)
	_view.size = WIDE
	_camera.snap()
	_check(narrow and _camera.keep_aspect == Camera3D.KEEP_HEIGHT and is_equal_approx(_camera.fov, 30.0),
		"the tighter base axis is chosen per aspect")
	_free_all(markers)


## Expanding to a far player is faster than shrinking back (0.12 s vs 0.35 s half-lives).
func _smoothing() -> void:
	var markers: Array[Node3D] = _markers([Vector3(0, 2.3, 0)])
	_camera.snap()
	var near: float = _camera.current_distance()
	var far: Array[Node3D] = _markers([Vector3(8.0, 2.3, 5.0)])
	var out_steps: int = _steps_to_close(near)
	var wide: float = _camera.current_distance()
	_free_all(far)
	var in_steps: int = _steps_to_close(wide)
	var ratio: float = float(in_steps) / maxf(1.0, float(out_steps))
	_check(wide > near + 1.0 and ratio > 2.0 and ratio < 3.6,
		"zooming out is %.1f× faster than zooming in (%d vs %d frames to 90%%)" % [ratio, out_steps, in_steps])
	_check(is_equal_approx(GroupCamera.ease_alpha(0.12, 0.12), 0.5) and GroupCamera.ease_alpha(0.0, 0.3) == 0.0
		and GroupCamera.ease_alpha(-1.0, 0.3) == 0.0 and GroupCamera.ease_alpha(0.1, 0.0) == 1.0
		and GroupCamera.ease_alpha(NAN, 0.3) == 0.0 and GroupCamera.ease_alpha(0.1, INF) == 0.0,
		"easing is 1 − 2^(−Δt/t½) and safe for 0, negative and non-finite input")
	_free_all(markers)


## Steps of 1/60 s until 90% of the gap from `start` to the goal is closed.
func _steps_to_close(start: float) -> int:
	_camera.step(0.0)
	var goal: float = _camera.goal_distance()
	for i: int in 600:
		_camera.step(1.0 / 60.0)
		if absf(_camera.current_distance() - goal) <= absf(goal - start) * 0.1:
			return i + 1
	return 600


func _deaths() -> void:
	var tracker: GroupCamera = _camera
	tracker.track_spawns = true
	var player := PLAYER.instantiate() as CharacterBody3D
	add_child(player)
	player.global_position = Vector3(6.0, 2.4, 4.0)
	await _frames(1)
	EventBus.publish_character_spawned(player, 1)
	_check(tracker.live_targets().has(player), "EventBus.character_spawned adds the character")
	tracker.snap()
	var framed: Vector3 = tracker.goal_focus()
	var health := player.get_node("Health") as HealthComponent
	health.is_dead = true
	tracker.step(1.0 / 60.0)
	_check(tracker.live_targets().is_empty() and absf(tracker.goal_focus().x) < 0.01 and absf(framed.x) > 1.0,
		"the last player dying returns the goal to the arena framing")
	var before: float = tracker.current_distance()
	tracker.step(1.0 / 60.0)
	_check(tracker.current_distance() > before and tracker.current_distance() < tracker.goal_distance(),
		"the return is smooth, not a cut")
	health.is_dead = false
	EventBus.publish_character_died(player, null)
	_check(tracker.live_targets().is_empty(), "EventBus.character_died removes the character")
	player.queue_free()
	await _frames(1)
	tracker.step(1.0 / 60.0)
	_check(tracker.live_targets().is_empty() and tracker.global_position.is_finite(), "a freed target is dropped safely")
	tracker.track_spawns = false


func _edges() -> void:
	var size: Vector2 = _arena.get_meta(&"focus_size")
	var falling: Array[Node3D] = _markers([Vector3(size.x * 2.0, -40.0, size.y * 2.0)])
	_camera.snap()
	var focus: Vector3 = _camera.goal_focus()
	_check(absf(focus.x) <= size.x * 0.5 + 0.01 and absf(focus.z) <= size.y * 0.5 + 0.01 and _camera.global_position.is_finite(),
		"a player falling off the edge keeps the centre inside the focus box")
	_free_all(falling)
	var same: Array[Node3D] = _markers([Vector3(1, 2.3, 1), Vector3(1, 2.3, 1), Vector3(1, 2.3, 1)])
	_camera.snap()
	_check(_camera.global_position.is_finite() and _camera.goal_distance() > 0.0, "players stacked on one spot: no zero-size failure")
	_free_all(same)
	var bare := Node3D.new()
	add_child(bare)
	_camera.arena = bare
	_camera.snap()
	_camera.arena = null
	_camera.snap()
	_check(_camera.global_position.is_finite() and _camera.goal_distance() > 0.0, "an arena without focus_size, or none: still finite")
	bare.queue_free()
	_camera.arena = _arena


## T-698: a camera with no `arena` finds the map by its `focus_size` meta (main_graybox wiring).
func _auto_arena() -> void:
	var finder := GroupCamera.new()
	finder.track_spawns = false
	_view.add_child(finder)
	finder.snap()
	var found: bool = finder.arena == _arena
	var off := GroupCamera.new()
	off.track_spawns = false
	off.auto_arena = false
	_view.add_child(off)
	off.snap()
	_check(found and off.arena == null and finder.global_position.is_finite() and off.global_position.is_finite(),
		"no arena set: the sibling map with focus_size is found; auto_arena off keeps none, both finite")
	finder.queue_free()
	off.queue_free()


## A layer-8 camera_blocker wall in the line of sight moves the camera to the backup angle.
func _blocker() -> void:
	_camera.clear_targets()
	_camera.snap()
	var wall := StaticBody3D.new()
	wall.collision_layer = 1 << 7
	wall.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40.0, 0.4, 40.0)
	shape.shape = box
	wall.add_child(shape)
	var normal: Vector3 = _camera.global_position
	add_child(wall)
	var mid: Vector3 = (_camera.goal_focus() + normal) * 0.5
	wall.global_position = mid
	await _frames(2)
	_camera.snap()
	var blocked: bool = _camera.using_backup()
	var beside: bool = _camera.global_position.y < wall.global_position.y and _camera.global_position.is_finite()
	_check(blocked and beside, "a camera_blocker in the way: backup angle, camera kept in front of the blocker")
	wall.queue_free()
	await _frames(2)
	_camera.snap()
	_check(not _camera.using_backup() and _camera.global_position.is_equal_approx(normal), "blocker gone: back to the normal spot")


func _extremes() -> void:
	_check(not _camera.add_target(null), "add_target(null) is refused")
	_camera.remove_target(null)
	var markers: Array[Node3D] = _markers([Vector3(-3, 2.3, 0), Vector3(3, 2.3, 0)])
	var camera := _camera
	var saved: Array = [camera.feel, camera.base_hfov, camera.base_vfov, camera.min_distance, camera.max_distance, camera.min_frame_size]
	camera.feel = null
	camera.snap()
	var ok: bool = camera.global_position.is_finite()
	var tuned := FeelConfig.new()
	tuned.padding_margin = NAN
	camera.feel = tuned
	camera.snap()
	ok = ok and camera.global_position.is_finite()
	tuned.padding_margin = -5.0
	camera.snap()
	ok = ok and camera.global_position.is_finite()
	_check(ok, "no FeelConfig, NaN or negative padding: finite")
	camera.feel = saved[0]
	camera.base_hfov = 0.0
	camera.base_vfov = 999.0
	camera.snap()
	ok = camera.global_position.is_finite()
	camera.base_hfov = 170.0
	camera.base_vfov = 1.0
	camera.min_distance = 300.0
	camera.max_distance = 0.0
	camera.snap()
	ok = ok and camera.global_position.is_finite()
	camera.min_frame_size = 0.0
	camera.snap()
	ok = ok and camera.global_position.is_finite()
	_check(ok, "extreme FOVs, min > max distance and zero frame size: finite")
	camera.base_hfov = saved[1]
	camera.base_vfov = saved[2]
	camera.min_distance = saved[3]
	camera.max_distance = saved[4]
	camera.min_frame_size = saved[5]
	camera.snap()
	for dt: float in [0.0, -1.0, NAN, INF, 0.5, 1000.0]:
		camera.step(dt)
	_check(camera.global_position.is_finite() and camera.current_distance() > 0.0, "steps of 0, -1, NaN, INF, 0.5 and 1000 s: finite")
	var scale: float = Engine.time_scale
	Engine.time_scale = 0.0
	camera._process(1.0 / 60.0)
	Engine.time_scale = 0.32
	camera._process(1.0 / 60.0)
	Engine.time_scale = scale
	_check(camera.global_position.is_finite(), "time_scale 0 and 0.32: finite (real-time easing)")
	_check(is_equal_approx(camera.view_tangents(0.0).x, camera.view_tangents(-1.0).x)
		and camera.view_tangents(NAN).is_finite(), "zero, negative and NaN aspect fall back to the base view")
	_free_all(markers)


func _rapid() -> void:
	var markers: Array[Node3D] = _markers([Vector3(-4, 2.3, 2), Vector3(5, 2.3, -3)])
	var ok: bool = true
	for i: int in 30:
		if i % 2 == 0:
			_camera.remove_target(markers[1])
		else:
			_camera.add_target(markers[1])
		_camera.step(0.05)
		ok = ok and _camera.global_position.is_finite() and _camera.current_distance() > 0.0
	_check(ok and _camera.live_targets().size() == 2, "30 add/remove toggles at 0.05 s: consistent and finite")
	_free_all(markers)


func _cycles() -> void:
	_camera.clear_targets()
	await _frames(2)
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for i: int in 50:
		var camera := _new_camera()
		var markers: Array[Node3D] = _markers([Vector3(i % 5, 2.3, 0), Vector3(-2, 2.3, i % 3)], camera)
		camera.step(1.0 / 60.0)
		camera.queue_free()
		_free_all(markers)
		await _frames(1)
	_camera.current = true
	await _frames(3)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - before
	var growth: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - nodes
	_check(orphans == 0 and growth == 0, "50 camera create/free cycles: orphan growth %d, node growth %d" % [orphans, growth])
	var bus_ok: bool = EventBus.character_spawned.get_connections().size() <= 2
	_check(bus_ok, "freed cameras disconnect from EventBus (%d listeners left)" % EventBus.character_spawned.get_connections().size())


func _markers(points: Array, camera: GroupCamera = null) -> Array[Node3D]:
	var made: Array[Node3D] = []
	for point: Vector3 in points:
		var marker := Node3D.new()
		add_child(marker)
		marker.global_position = point
		(camera if camera != null else _camera).add_target(marker)
		made.append(marker)
	return made


func _free_all(nodes: Array[Node3D]) -> void:
	for node: Node3D in nodes:
		if is_instance_valid(node):
			_camera.remove_target(node)
			node.queue_free()


func _all_visible(points: Array[Vector3]) -> bool:
	var size: Vector2 = Vector2(_view.size)
	for point: Vector3 in points:
		if _camera.is_position_behind(point):
			return false
		var at: Vector2 = _camera.unproject_position(point)
		if at.x < -size.x * EDGE_MARGIN or at.y < -size.y * EDGE_MARGIN \
				or at.x > size.x * (1.0 + EDGE_MARGIN) or at.y > size.y * (1.0 + EDGE_MARGIN):
			return false
	return true


func _screen_height(body: Node3D) -> float:
	var top: Vector2 = _camera.unproject_position(body.global_position + Vector3(0, 0.59, 0))
	var bottom: Vector2 = _camera.unproject_position(body.global_position - Vector3(0, 0.59, 0))
	return absf(bottom.y - top.y) / maxf(1.0, float(_view.size.y))


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if ok:
		print("T-601 PASS: %s" % label)
	else:
		_failures += 1
		print("T-601 FAIL: %s" % label)
