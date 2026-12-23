extends Node
## Pictures for the character grid (T-708): each character in config/characters/ from the chest up on a clear
## background, 256×256, into assets/ui/character_portraits/<id>.png. Run with a window, import, then `--link`:
##   godot --path . res://tools/make_character_portraits.tscn
##   godot --headless --path . --import
##   godot --headless --path . res://tools/make_character_portraits.tscn -- --link

const OUT: String = "res://assets/ui/character_portraits/"
const SIZE: int = 256


func _ready() -> void:
	if OS.get_cmdline_user_args().has("--link"):
		for entry: CharacterEntry in ContentCatalog.characters(true):
			var path: String = OUT + String(entry.character_id) + ".png"
			if ResourceLoader.exists(path):
				entry.portrait = load(path) as Texture2D
				print(entry.character_id, " ", ResourceSaver.save(entry, entry.resource_path))
		get_tree().quit()
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var view: SubViewport = SubViewport.new()
	view.size = Vector2i.ONE * SIZE * 2
	view.transparent_bg = true
	view.own_world_3d = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.72, 0.68, 0.64)
	view.add_child(world)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, -25, 0)
	view.add_child(sun)
	var camera: Camera3D = Camera3D.new()
	camera.fov = 24.0
	view.add_child(camera)
	camera.make_current()
	for entry: CharacterEntry in ContentCatalog.characters(true):
		var spot: Node3D = Node3D.new()
		view.add_child(spot)
		var model: Node3D = PodiumResults.stand_model(spot, entry.model_path, "")
		model.rotation.y = PI + 0.3
		var box: AABB = AABB()
		for node: Node in model.find_children("*", "MeshInstance3D", true, false):
			var part: MeshInstance3D = node as MeshInstance3D
			var own: AABB = part.global_transform * part.get_aabb()
			box = own if box.size == Vector3.ZERO else box.merge(own)
		var top: float = box.end.y
		var span: float = box.size.y * 0.66
		var centre: Vector3 = Vector3(0, top - span * 0.5 + 0.03, 0)
		camera.look_at_from_position(centre + Vector3(0, 0.12, span * 1.15 / (2.0 * tan(deg_to_rad(12.0)))), centre)
		for i: int in 6:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var picture: Image = view.get_texture().get_image()
		picture.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
		print(entry.character_id, " ", box.size, " ", picture.save_png(ProjectSettings.globalize_path(OUT + String(entry.character_id) + ".png")))
		spot.queue_free()
	get_tree().quit()
