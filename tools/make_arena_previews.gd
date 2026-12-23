extends SceneTree
## Map pictures for the menus (T-703): each arena in config/arenas/ seen from above in its own light, 480×300, into
## assets/ui/arena_previews/<id>.png. Run with a window (rendering needed), then import, then `--link` to set each
## ArenaEntry's preview:
##   godot --path . --script res://tools/make_arena_previews.gd
##   godot --headless --path . --import
##   godot --headless --path . --script res://tools/make_arena_previews.gd -- --link

const OUT: String = "res://assets/ui/arena_previews/"
const SIZE: Vector2i = Vector2i(480, 300)


func _initialize() -> void:
	if OS.get_cmdline_user_args().has("--link"):
		_link()
		quit()
		return
	_render.call_deferred()


func _link() -> void:
	for entry: ArenaEntry in ContentCatalog.arenas(true):
		var path: String = OUT + String(entry.arena_id) + ".png"
		if not ResourceLoader.exists(path):
			print("no picture for ", entry.arena_id)
			continue
		entry.preview = load(path) as Texture2D
		print(entry.arena_id, " ", ResourceSaver.save(entry, entry.resource_path))


func _render() -> void:
	var view: SubViewport = SubViewport.new()
	view.size = SIZE * 2
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.msaa_3d = Viewport.MSAA_4X
	root.add_child(view)
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.7, 0.7, 0.75)
	view.add_child(world)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.shadow_enabled = true
	view.add_child(sun)
	var camera: Camera3D = Camera3D.new()
	camera.fov = 40.0
	view.add_child(camera)
	camera.make_current()
	for entry: ArenaEntry in ContentCatalog.arenas(true):
		var map: Node3D = entry.scene().instantiate() as Node3D
		view.add_child(map)
		var look: ArenaLook = ArenaLook.of(entry.arena_id)
		if look != null:
			look.apply(world.environment, sun)
		var focus: Vector2 = map.get_meta(&"focus_size", Vector2(20, 14))
		var span: float = maxf(focus.y, focus.x / (float(SIZE.x) / SIZE.y))
		var centre: Vector3 = Vector3(0, 0, 0)
		camera.look_at_from_position(centre + Vector3(0, 0.78, 0.62).normalized() * span * 1.8, centre)
		for i: int in 8:
			await process_frame
		await RenderingServer.frame_post_draw
		var picture: Image = view.get_texture().get_image()
		picture.resize(SIZE.x, SIZE.y, Image.INTERPOLATE_LANCZOS)
		picture.convert(Image.FORMAT_RGB8)
		print(entry.arena_id, " ", picture.save_png(ProjectSettings.globalize_path(OUT + String(entry.arena_id) + ".png")))
		map.queue_free()
		await process_frame
	quit()
