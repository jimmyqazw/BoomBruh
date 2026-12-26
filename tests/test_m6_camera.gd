extends Node3D
## T-601: the original's follow camera (game_camera.cc): fixed spot with a side pan, aim and field
## of view from the players' areas of interest, smoothing, aspect fit, lifecycle and edge cases.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m6_camera.tscn

const SHROOM: PackedScene = preload("res://scenes/arenas/arena_shroom.tscn")
const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const WIDE := Vector2i(1280, 720)
const NARROW := Vector2i(540, 960)
const ULTRAWIDE := Vector2i(1920, 640)
const EDGE_MARGIN: float = 0.02
const HEAD_Y: float = 2.3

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
	_fixed_spot()
	_groups()
	_zoom()
	_radius()
	_aspects()
	_smoothing()
	_pan()
	_own()
	await _players_and_bots()
	_edges()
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


## Nobody to frame: aim at the middle of the area-of-interest box with the base 45° × 30°.
func _empty_arena() -> void:
	_camera.clear_targets()
	_camera.snap()
	var focus: Vector3 = _camera.goal_focus()
	var height: Vector2 = _arena.get_meta(&"focus_height")
	_check(absf(focus.x) < 0.01 and absf(focus.z) < 0.01 and absf(focus.y - (height.x + height.y) * 0.5) < 0.01
		and _camera.goal_fov().is_equal_approx(GroupCamera.BASE_FOV),
		"nobody: aims at the box middle with the base 45° x 30° (%s)" % _camera.goal_fov())


## The camera stays at the map's camera spot; only the aim and the field of view follow the players.
func _fixed_spot() -> void:
	var spot: Vector3 = _arena.get_meta(&"camera_spot")
	_camera.clear_targets()
	_camera.snap()
	var empty: Vector3 = _camera.global_position
	var markers: Array[Node3D] = _markers([Vector3(-6, HEAD_Y, 4), Vector3(-4, HEAD_Y, 5)])
	_camera.snap()
	var framed: Vector3 = _camera.global_position
	_check(empty.distance_to(spot) < 0.2 and absf(framed.y - spot.y) < 0.2 and absf(framed.z - spot.z) < 0.2,
		"the camera stands at the map's spot %s, framing or not (%s, %s)" % [spot, empty, framed])
	_free_all(markers)


## Players spread over the focus box, 1, 2, 4 and 8 of them: every head on screen.
func _groups() -> void:
	var size: Vector2 = _arena.get_meta(&"focus_size")
	var half := Vector3(size.x * 0.4, 0.0, size.y * 0.4)
	var spots: Array[Vector3] = [Vector3.ZERO, Vector3(-half.x, 0, -half.z), Vector3(half.x, 0, half.z),
		Vector3(-half.x, 0, half.z), Vector3(half.x, 0, -half.z), Vector3(0, 0, -half.z),
		Vector3(0, 0, half.z), Vector3(half.x, 0, 0)]
	var heights: Array[String] = []
	for count: int in [1, 2, 4, 8]:
		var markers: Array[Node3D] = _markers(spots.slice(0, count).map(func(p: Vector3) -> Vector3: return p + Vector3(0, HEAD_Y, 0)))
		_camera.snap()
		var points: Array[Vector3] = []
		for marker: Node3D in markers:
			points.append(marker.global_position)
		_check(_all_visible(points) and _camera.global_position.is_finite(),
			"%d player(s): every head is on screen (fov %s)" % [count, _camera.goal_fov()])
		heights.append("%d:%.1f%%" % [count, _screen_height(markers[0]) * 100.0])
		_free_all(markers)
	print("T-601 CHARACTER_SCREEN_HEIGHT %s" % " ".join(heights))


## A smaller area-of-interest radius frames the players closer (they look bigger).
func _radius() -> void:
	var lone: Array[Node3D] = _markers([Vector3(0, HEAD_Y, 0)])
	_camera.aoi_radius = 5.0
	_camera.snap()
	var original: float = _screen_height(lone[0])
	_camera.aoi_radius = -1.0
	_camera.snap()
	var tuned: float = _screen_height(lone[0])
	var radius: float = _camera.interest_radius()
	_check((radius < 5.0) == (tuned > original + 0.005) or is_equal_approx(radius, 5.0),
		"radius %.1f m: a lone player is %.1f%% of the height (original 5 m: %.1f%%)" % [radius, tuned * 100.0, original * 100.0])
	# camera_distance below 1 brings the camera itself closer once it is following.
	var saved: FeelConfig = _camera.feel
	var gaps: Array[float] = []
	for share: float in [1.0, 0.6]:
		_camera.feel = saved.duplicate() as FeelConfig
		_camera.feel.camera_distance = share
		_camera.snap()
		for i: int in 240:
			_camera.step(1.0 / 60.0)
		gaps.append(_camera.global_position.distance_to(lone[0].global_position))
	_check(gaps[1] < gaps[0] * 0.75 and _all_visible([lone[0].global_position]),
		"camera_distance 0.6 brings the camera from %.1f m to %.1f m, the player still in view" % [gaps[0], gaps[1]])
	_camera.feel = saved
	_camera.snap()
	_free_all(lone)


## Close together the view narrows; spread apart it widens (zoom by field of view, never by moving).
func _zoom() -> void:
	var close: Array[Node3D] = _markers([Vector3(-0.5, HEAD_Y, 0), Vector3(0.5, HEAD_Y, 0)])
	_camera.snap()
	var near: Vector2 = _camera.goal_fov()
	var near_spot: Vector3 = _camera.global_position
	_free_all(close)
	var far: Array[Node3D] = _markers([Vector3(-9, HEAD_Y, -6), Vector3(9, HEAD_Y, 6)])
	_camera.snap()
	var wide: Vector2 = _camera.goal_fov()
	_check(wide.x > near.x + 5.0 and wide.y > near.y + 3.0 and absf(_camera.global_position.z - near_spot.z) < 0.2,
		"spread players open the view (%s -> %s) without moving the camera closer" % [near, wide])
	_free_all(far)


func _aspects() -> void:
	var size: Vector2 = _arena.get_meta(&"focus_size")
	var spots: Array[Vector3] = [Vector3(-size.x * 0.4, HEAD_Y, 0), Vector3(size.x * 0.4, HEAD_Y, 0),
		Vector3(0, HEAD_Y, -size.y * 0.4), Vector3(0, HEAD_Y, size.y * 0.4)]
	var markers: Array[Node3D] = _markers(spots)
	for aspect: Vector2i in [NARROW, ULTRAWIDE, WIDE]:
		_view.size = aspect
		_camera.snap()
		var points: Array[Vector3] = []
		for marker: Node3D in markers:
			points.append(marker.global_position)
		_check(_all_visible(points), "%dx%d: four spread players fit (fov %.0f)" % [aspect.x, aspect.y, _camera.fov])
	_view.size = WIDE
	_camera.snap()
	_free_all(markers)


## The view widens 2.5× faster than it narrows (fov_speed_out 0.0025 / fov_speed_in 0.001 per ms).
func _smoothing() -> void:
	var markers: Array[Node3D] = _markers([Vector3(0, HEAD_Y, 0)])
	_camera.snap()
	var near: float = _camera.current_fov().x
	var far: Array[Node3D] = _markers([Vector3(8.0, HEAD_Y, 5.0)])
	var out_steps: int = _steps_to_close(near)
	var wide: float = _camera.current_fov().x
	_free_all(far)
	var in_steps: int = _steps_to_close(wide)
	var ratio: float = float(in_steps) / maxf(1.0, float(out_steps))
	_check(wide > near + 3.0 and ratio > 2.0 and ratio < 3.2,
		"widening is %.1f× faster than narrowing (%d vs %d frames to 90%%)" % [ratio, out_steps, in_steps])
	_check(is_equal_approx(GroupCamera.fov_half_life(true), log(2.0) / 2.5) and is_equal_approx(GroupCamera.fov_half_life(false), log(2.0)),
		"field of view half-lives from the original speeds")
	_check(is_equal_approx(GroupCamera.ease_alpha(0.12, 0.12), 0.5) and GroupCamera.ease_alpha(0.0, 0.3) == 0.0
		and GroupCamera.ease_alpha(-1.0, 0.3) == 0.0 and GroupCamera.ease_alpha(0.1, 0.0) == 1.0
		and GroupCamera.ease_alpha(NAN, 0.3) == 0.0 and GroupCamera.ease_alpha(0.1, INF) == 0.0,
		"easing is 1 − 2^(−Δt/t½) and safe for 0, negative and non-finite input")
	_free_all(markers)


## Steps of 1/60 s until 90% of the field-of-view gap from `start` is closed.
func _steps_to_close(start: float) -> int:
	_camera.step(0.0)
	var goal: float = _camera.goal_fov().x
	for i: int in 900:
		_camera.step(1.0 / 60.0)
		if absf(_camera.current_fov().x - goal) <= absf(goal - start) * 0.1:
			return i + 1
	return 900


## Players off to one side pull the camera along sideways, at most 9 m from its spot.
func _pan() -> void:
	var spot: Vector3 = _arena.get_meta(&"camera_spot")
	var markers: Array[Node3D] = _markers([Vector3(8, HEAD_Y, 0), Vector3(9, HEAD_Y, 2)])
	_camera.snap()
	for i: int in 240:
		_camera.step(1.0 / 60.0)
	var x: float = _camera.global_position.x - spot.x
	_check(x > 1.0 and x <= GroupCamera.PAN_MAX + 0.5, "players on the right pan the camera right (%.2f m)" % x)
	_free_all(markers)
	_camera.snap()


## With a lead the picture is as wide as without, but the own character is near its middle, also at the edge (T-737).
func _own() -> void:
	var size: Vector2 = _arena.get_meta(&"focus_size")
	for own: Vector3 in [Vector3(-6, HEAD_Y, 3), Vector3(size.x * 0.45, HEAD_Y, -size.y * 0.4)]:
		var markers: Array[Node3D] = _markers([own, Vector3(5, HEAD_Y, -3), Vector3(-1, HEAD_Y, -4)])
		var off: Array[float] = []
		var tall: Array[float] = []
		var wide: Array[float] = []
		for lead: Node3D in [null, markers[0]]:
			_camera.lead = lead
			_camera.snap()
			for i: int in 420:
				_camera.step(1.0 / 60.0)
			off.append(((_camera.unproject_position(own) - Vector2(_view.size) * 0.5) / Vector2(_view.size)).length())
			tall.append(_screen_height(markers[0]) * 100.0)
			wide.append(_camera.fov)
		_camera.lead = null
		_check(off[1] < 0.12 and off[1] < off[0] * 0.6 and absf(tall[1] / tall[0] - 1.0) < 0.15,
			"the own character at %s is %.2f of the picture from its middle, without a lead %.2f; size %.1f%% to %.1f%%, view %.1f to %.1f" % [own, off[1], off[0], tall[0], tall[1], wide[0], wide[1]])
		_free_all(markers)
	_camera.snap()


## Players are framed, bots are not; a dead player stays framed until the body is removed.
func _players_and_bots() -> void:
	var tracker: GroupCamera = _camera
	tracker.clear_targets()
	tracker.track_spawns = true
	var player := PLAYER.instantiate() as SpazBody
	add_child(player)
	player.global_position = Vector3(6.0, 2.4, 4.0)
	var bot := PLAYER.instantiate() as SpazBody
	var brain := Node.new()
	brain.name = "Brain"
	bot.add_child(brain)
	add_child(bot)
	bot.global_position = Vector3(-6.0, 2.4, 4.0)
	await _frames(1)
	EventBus.publish_character_spawned(player, 1)
	EventBus.publish_character_spawned(bot, 2)
	_check(tracker.live_targets().size() == 1 and tracker.live_targets().has(player), "a spawned player is framed, a bot is not")
	var second := PLAYER.instantiate() as SpazBody
	add_child(second)
	second.global_position = Vector3(-3.0, 2.4, 0.0)
	tracker.lead_seat = 1
	EventBus.publish_character_spawned(second, 3)
	_check(not tracker.live_targets().has(second), "with lead_seat 1, a second player is left out of the shot")
	tracker.lead_seat = 0
	EventBus.publish_character_spawned(second, 3)
	_check(tracker.live_targets().has(second), "with lead_seat 0 every player is framed, as the original")
	tracker.remove_target(second)
	second.queue_free()
	tracker.snap()
	var head: Vector3 = player.head().global_position
	_check(_all_visible([head]), "the player's head is on screen")
	(player.get_node("Health") as HealthComponent).is_dead = true
	EventBus.publish_character_died(player, null)
	tracker.step(1.0 / 60.0)
	_check(tracker.live_targets().has(player), "a dead player's body stays framed")
	player.queue_free()
	bot.queue_free()
	await _frames(1)
	tracker.step(1.0 / 60.0)
	_check(tracker.live_targets().is_empty() and tracker.global_position.is_finite(), "a removed body is dropped safely")
	tracker.track_spawns = false


func _edges() -> void:
	var size: Vector2 = _arena.get_meta(&"focus_size")
	var falling: Array[Node3D] = _markers([Vector3(size.x * 2.0, -40.0, size.y * 2.0)])
	_camera.snap()
	var focus: Vector3 = _camera.goal_focus()
	_check(focus.is_finite() and absf(focus.x) <= size.x * 0.5 + 0.01 and _camera.global_position.is_finite(),
		"a player falling far off the edge: the aim stays inside the box (%s)" % focus)
	_free_all(falling)
	var same: Array[Node3D] = _markers([Vector3(1, HEAD_Y, 1), Vector3(1, HEAD_Y, 1), Vector3(1, HEAD_Y, 1)])
	_camera.snap()
	_check(_camera.global_position.is_finite() and _camera.fov >= 5.0, "players stacked on one spot: no zero-size failure")
	_free_all(same)
	var bare := Node3D.new()
	add_child(bare)
	_camera.arena = bare
	_camera.snap()
	_camera.arena = null
	_camera.snap()
	_check(_camera.global_position.is_finite() and _camera.fov >= 5.0, "an arena without focus_size, or none: still finite")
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


func _extremes() -> void:
	_check(not _camera.add_target(null), "add_target(null) is refused")
	_camera.remove_target(null)
	var markers: Array[Node3D] = _markers([Vector3(-3, HEAD_Y, 0), Vector3(3, HEAD_Y, 0)])
	var camera := _camera
	camera.snap()
	camera.aoi_radius = 0.001
	camera.snap()
	var ok: bool = camera.global_position.is_finite()
	camera.aoi_radius = 500.0
	camera.snap()
	ok = ok and camera.global_position.is_finite() and camera.fov <= 179.0
	camera.aoi_radius = -1.0
	var saved: FeelConfig = camera.feel
	camera.feel = null
	ok = ok and is_equal_approx(camera.interest_radius(), 5.0)
	camera.feel = saved
	ok = ok and is_equal_approx(camera.interest_radius(), saved.camera_aoi_radius)
	_check(ok, "area-of-interest radius 0.001 and 500: finite; it comes from FeelConfig, else the original 5")
	for dt: float in [0.0, -1.0, NAN, INF, 0.5, 1000.0]:
		camera.step(dt)
	_check(camera.global_position.is_finite() and camera.current_fov().is_finite(), "steps of 0, -1, NaN, INF, 0.5 and 1000 s: finite")
	var scale: float = Engine.time_scale
	Engine.time_scale = 0.0
	camera._process(1.0 / 60.0)
	Engine.time_scale = 0.32
	camera._process(1.0 / 60.0)
	Engine.time_scale = scale
	_check(camera.global_position.is_finite(), "time_scale 0 and 0.32: finite (real-time easing)")
	_free_all(markers)


func _rapid() -> void:
	var markers: Array[Node3D] = _markers([Vector3(-4, HEAD_Y, 2), Vector3(5, HEAD_Y, -3)])
	var ok: bool = true
	for i: int in 30:
		if i % 2 == 0:
			_camera.remove_target(markers[1])
		else:
			_camera.add_target(markers[1])
		_camera.step(0.05)
		ok = ok and _camera.global_position.is_finite() and _camera.current_fov().x > 0.0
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
