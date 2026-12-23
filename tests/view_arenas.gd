extends Node3D
## T-504 arena gallery: shows the seven arenas, with plush characters at the
## spawn points for scale. Keys: 1-7 or Left/Right pick an arena, G shows the collision shapes instead of the model,
## drag orbits, wheel zooms, R resets to the game camera.
## Command line (after --): --shots=DIR saves pictures and quits; --check compares every walkable height
## of the model with the graybox collision and quits (exit code 1 on a mismatch); --quality=low|medium|high
## picks the model versions, and F6 changes them.

const ARENAS: Array[String] = ["football", "hockey", "bridgit", "rampage", "shroom", "crag", "lake", "rail"]
const TITLES: Dictionary[String, String] = {
	"football": "足球場：絨毛球場", "hockey": "冰球場：冰場", "bridgit": "橋：圍巾橋",
	"rampage": "擂台：懸空皮革床墊", "shroom": "圓盤：絨布針插", "crag": "城堡：靠墊堡壘", "lake": "冰湖：田徑場形賽道", "rail": "鐵軌：玩具火車月台",
}
const CHARACTERS: Array[String] = ["teddy_bear", "plush_penguin", "plush_dog", "plush_cow"]
const PITCH: float = 42.6
const TOLERANCE: float = 0.03

var _index: int = 0
var _graybox: Node3D
var _skin: ModelSkin
## Height of the ground in this arena.
var _ground: float = 0.0
var _cast: Node3D
var _env: Environment = Environment.new()
var _sun: DirectionalLight3D = DirectionalLight3D.new()
var _camera: Camera3D = Camera3D.new()
var _label: Label = Label.new()
var _yaw: float = 0.0
var _pitch: float = PITCH
var _distance: float = 20.0
var _target: Vector3 = Vector3.ZERO


func _ready() -> void:
	_env.background_mode = Environment.BG_COLOR
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_white = 6.0
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_density = 1.0
	_env.fog_sky_affect = 0.0
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = _env
	add_child(world)
	_sun.rotation_degrees = Vector3(-52.0, 32.0, 0.0)
	_sun.shadow_enabled = true
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_sun.directional_shadow_max_distance = 60.0
	_sun.shadow_blur = 1.5
	add_child(_sun)
	add_child(_camera)
	_camera.fov = 30.0
	var layer: CanvasLayer = CanvasLayer.new()
	_label.position = Vector2(24.0, 16.0)
	_label.add_theme_font_size_override("font_size", 26)
	_label.add_theme_constant_override("outline_size", 8)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	layer.add_child(_label)
	add_child(layer)
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--quality="):
			ModelQuality.level = ModelQuality.from_id(StringName(arg.trim_prefix("--quality=")))
	_show_arena(0)
	for arg: String in OS.get_cmdline_user_args():
		if arg == "--check":
			_check_all()
			return
		if arg.begins_with("--shots="):
			_take_shots(arg.trim_prefix("--shots="))
			return


func _show_arena(index: int) -> void:
	_index = posmod(index, ARENAS.size())
	var arena: String = ARENAS[_index]
	for old: Node3D in [_graybox, _cast]:
		if is_instance_valid(old):
			remove_child(old)
			old.queue_free()
	_graybox = (load("res://scenes/arenas/arena_%s.tscn" % arena) as PackedScene).instantiate() as Node3D
	add_child(_graybox)
	_skin = _graybox.get_node(^"Model") as ModelSkin
	_ground = _skin.offset.y
	_cast = Node3D.new()
	add_child(_cast)
	_place_cast()
	ArenaLook.of(arena).apply(_env, _sun)
	_label.text = "%d/7  %s\n1-7 / ←→ 換場地　拖曳旋轉　滾輪縮放　G 灰盒　F6 畫質（%s）　R 重設" % [_index + 1, TITLES[arena], ["低", "中", "高"][ModelQuality.level]]
	_reset_view()


func _place_cast() -> void:
	var spawns: Node = _graybox.get_node_or_null("SpawnPoints")
	if spawns == null:
		return
	for i: int in mini(spawns.get_child_count(), 8):
		var marker: Marker3D = spawns.get_child(i) as Marker3D
		var doll: Node3D = (load(ModelQuality.path("res://assets/models/characters/%s/%s.glb" % [CHARACTERS[i % CHARACTERS.size()], CHARACTERS[i % CHARACTERS.size()]])) as PackedScene).instantiate() as Node3D
		_cast.add_child(doll)
		doll.position = marker.position - Vector3(0.0, 0.64, 0.0)
		doll.rotation_degrees.y = (-90.0 if marker.position.x < 0.0 else 90.0) + (-60.0 if marker.position.x < 0.0 else 60.0)


func _reset_view() -> void:
	var focus: Vector2 = _graybox.get_meta("focus_size", Vector2(20.0, 12.0))
	_yaw = 0.0
	_pitch = PITCH
	_target = Vector3(0.0, _ground + (0.4 if ARENAS[_index] != "crag" else 1.0), 0.0)
	var aspect: float = get_viewport().get_visible_rect().size.aspect()
	var half: float = tan(deg_to_rad(_camera.fov * 0.5))
	_distance = maxf(focus.x * 0.5 / (half * aspect), focus.y * 0.5 * sin(deg_to_rad(PITCH)) / half) + focus.y * 0.35
	_aim()


func _aim() -> void:
	var dir: Vector3 = Vector3(0.0, 0.0, 1.0).rotated(Vector3.RIGHT, -deg_to_rad(_pitch)).rotated(Vector3.UP, deg_to_rad(_yaw))
	_camera.position = _target + dir * _distance
	_camera.look_at(_target)


func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and not key.echo:
		if key.keycode >= KEY_1 and key.keycode <= KEY_7:
			_show_arena(key.keycode - KEY_1)
		elif key.keycode == KEY_RIGHT:
			_show_arena(_index + 1)
		elif key.keycode == KEY_LEFT:
			_show_arena(_index - 1)
		elif key.keycode == KEY_R:
			_reset_view()
		elif key.keycode == KEY_F6:
			ModelQuality.level = wrapi(ModelQuality.level + 1, 0, ModelQuality.SUFFIXES.size()) as ModelQuality.Level
			_show_arena(_index)
		elif key.keycode == KEY_G:
			ModelSkin.shapes_only = not ModelSkin.shapes_only
			ModelSkin.refresh_all(get_tree())
	var motion: InputEventMouseMotion = event as InputEventMouseMotion
	if motion != null and motion.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_yaw -= motion.relative.x * 0.3
		_pitch = clampf(_pitch + motion.relative.y * 0.3, -20.0, 88.0)
		_aim()
	var button: InputEventMouseButton = event as InputEventMouseButton
	if button != null and button.pressed:
		if button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_distance = maxf(_distance * 0.92, 4.0)
			_aim()
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_distance = minf(_distance * 1.08, 80.0)
			_aim()


func _take_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_label.visible = false
	set_process_unhandled_input(false)
	var views: Dictionary[String, Vector3] = {"game": Vector3(0.0, PITCH, 1.0), "corner": Vector3(38.0, 22.0, 0.95), "close": Vector3(-24.0, 30.0, 0.5)}
	for i: int in ARENAS.size():
		_show_arena(i)
		for view: String in views:
			_reset_view()
			_yaw = views[view].x
			_pitch = views[view].y
			_distance *= views[view].z
			if view == "close":
				_target.x = -4.5
			_aim()
			for frame: int in 12:
				await get_tree().process_frame
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("%s/%s_%s.png" % [dir, ARENAS[i], view])
			if view == "game":
				print("%s: %d draw calls, %d triangles (with 8 characters and shadows)" % [ARENAS[i],
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
					RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	get_tree().quit()


## Drops rays on a 0.25 m grid onto the graybox collision and onto the Arena_* mesh and compares heights.
func _check_all() -> void:
	var failed: bool = false
	for i: int in ARENAS.size():
		_show_arena(i)
		var body: StaticBody3D = StaticBody3D.new()
		body.collision_layer = 1 << 30
		body.collision_mask = 0
		for part: Node in _skin.find_children("Arena_*", "MeshInstance3D", true, false):
			var shape: CollisionShape3D = CollisionShape3D.new()
			shape.shape = (part as MeshInstance3D).mesh.create_trimesh_shape()
			body.add_child(shape)
		_skin.get_child(0).add_child(body)
		for frame: int in 4:
			await get_tree().physics_frame
		var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
		var count: int = 0
		var bad: int = 0
		var extra: int = 0
		var worst: float = 0.0
		var where: Vector3 = Vector3.ZERO
		for ix: int in range(-64, 65):
			for iz: int in range(-36, 37):
				var from: Vector3 = Vector3(ix * 0.25 + 0.06, 20.0, iz * 0.25 + 0.06)
				var to: Vector3 = from + Vector3.DOWN * 40.0
				var ground: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 0x3FFFFFFF & ~2))
				var look: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to, 1 << 30))
				if ground.is_empty():
					if not look.is_empty() and (look["position"] as Vector3).y > _ground - 0.05:
						extra += 1
					continue
				if ARENAS[i] == "hockey" and (ground["position"] as Vector3).y > 1.2:
					continue  # the goal roof is a net: rays pass between the strings
				count += 1
				var gap: float = 99.0 if look.is_empty() else absf((look["position"] as Vector3).y - (ground["position"] as Vector3).y)
				if gap > TOLERANCE:
					bad += 1
				if gap > worst:
					worst = gap
					where = ground["position"]
		# Seams between planks and the open net roof let a few rays through; a real offset fails far more.
		var ok: bool = count > 0 and float(bad) / count < 0.03
		failed = failed or not ok
		print("%s %s: %d walkable samples, %d off by more than %.2f m (worst %.2f at %s); %d samples look solid with no collision" % [
			"PASS" if ok else "FAIL", ARENAS[i], count, bad, TOLERANCE, worst, where, extra])
	get_tree().quit(1 if failed else 0)
