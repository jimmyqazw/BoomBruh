extends Node
## PO playtest: the M4 sandbox (keyboard seats + bots, any mode, Page Up/Down change maps) with the
## M5 models shown in place of the graybox shapes. Only visuals change: every collision shape,
## physics value and rule stays the graybox one, so mechanics and feel are the game's real ones.
## Characters move with ModelAnimator (walk/run gaits, punches, jumps, carrying, soft head and arms).
## All six arenas show their model, light and background. Models still missing (other bombs) keep their graybox look.
##   godot --path . res://tests/play_models.tscn -- [--arena=football|hockey|bridgit|rampage|shroom|crag] [--bots=0..6]
##     [--character=teddy_bear|plush_penguin|plush_dog|plush_cow|penguin|shiba|bear] [--mode=res://config/modes/<mode>.tres]
## Without --character the four plush characters take turns. Several names (--character=plush_dog,plush_penguin) keep the match to those characters.
## --player=teddy_bear keeps player 1 on that character through every respawn, round and map.
## T (or F4) shows or hides the sliders, C (or F5) switches the close camera (tests/play_tuner.gd); --tuner starts with both on.
## F2 toggles models / graybox (to compare a model against its collision shape).

const SANDBOX: PackedScene = preload("res://tests/m4_sandbox.tscn")
const CHARACTERS: Array[String] = ["teddy_bear", "plush_penguin", "plush_dog", "plush_cow", "penguin", "shiba", "bear"]
const CHARACTER_DIR: String = "res://assets/models/characters/%s.glb"
## Motion sliders per character; a character without a file uses the ModelMotion defaults.
const MOTION: String = "res://config/motion_%s.tres"
const TUNER: GDScript = preload("res://tests/play_tuner.gd")
const BOMB_SCENE: String = "res://scenes/weapons/bomb_basic.tscn"
const BOMB_MODEL: String = "res://assets/models/weapons/bomb_basic.glb"
## Light, background and floor height per arena are shared with the arena gallery.
const GALLERY: GDScript = preload("res://tests/view_arenas.gd")
const ARENA_DIR: String = "res://assets/models/arenas/%s.glb"
const PLUSH: Array[String] = ["teddy_bear", "plush_penguin", "plush_dog", "plush_cow"]
## The graybox capsule is centred on the body; the models stand on their origin.
const FEET_Y: float = -0.59
const MODEL_GROUP: StringName = &"play_models_model"
const GRAYBOX_GROUP: StringName = &"play_models_graybox"
const FIST_GROUP: StringName = &"play_models_fist"

var _roster: Array[String] = PLUSH.duplicate()
var _next_character: int = 0
var _player_character: String = ""
var _show_models: bool = true
var _models: Dictionary = {}
var _hint: Label


func _ready() -> void:
	var has_arena: bool = false
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--arena="):
			has_arena = true
		elif arg.begins_with("--player="):
			var wanted: String = arg.trim_prefix("--player=")
			if CHARACTERS.has(wanted):
				_player_character = wanted
			else:
				push_warning("play_models: unknown --player=%s" % wanted)
		elif arg.begins_with("--character="):
			_roster.clear()
			for id: String in arg.trim_prefix("--character=").split(",", false):
				if CHARACTERS.has(id):
					_roster.append(id)
			if _roster.size() == 1:
				# One name: start there and go on through the rest of the list.
				_next_character = CHARACTERS.find(_roster[0])
				_roster.clear()
			if _roster.is_empty():
				_roster.assign(CHARACTERS)
	if not has_arena and OS.get_environment("M4_ARENA").is_empty():
		OS.set_environment("M4_ARENA", "bridgit")
	get_tree().node_added.connect(_on_node_added)
	add_child(SANDBOX.instantiate())
	_build_hint()
	var tuner: Node3D = TUNER.new() as Node3D
	tuner.name = "Tuner"
	add_child(tuner)
	var panel: Control = tuner.get(&"_box") as Control
	if panel != null and not OS.get_cmdline_user_args().has("--tuner-selftest"):
		panel.visible = OS.get_cmdline_user_args().has("--tuner")  # T opens it
		if panel.visible:
			tuner.call(&"toggle_camera")


func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)


func _on_node_added(node: Node) -> void:
	if node is CharacterBody3D or node is BombBase or node.has_meta(&"focus_size"):
		_skin.call_deferred(node)


func _skin(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree() or node.has_meta(&"play_models_done"):
		return
	node.set_meta(&"play_models_done", true)
	if node is CharacterBody3D:
		_skin_character(node as CharacterBody3D)
	elif node is BombBase:
		if node.scene_file_path == BOMB_SCENE:
			_swap(node, ["BodyMesh", "FuseMarker"], BOMB_MODEL, Vector3.ZERO)
	else:
		_skin_arena(node as Node3D)


func _skin_character(body: CharacterBody3D) -> void:
	var visuals: Node = body.get_node_or_null("Visuals")
	if visuals == null or visuals.get_node_or_null("BodyMesh") == null:
		return
	var id: String = _player_character
	# MatchDirector names the actors P<seat>_<id> and Bot<n>_<id>.
	if id.is_empty() or not String(body.name).begins_with("P1_"):
		id = _roster[_next_character % _roster.size()]
		_next_character += 1
	for child_name: String in ["BodyMesh", "FrontMarker"]:
		var mesh := visuals.get_node_or_null(child_name) as MeshInstance3D
		if mesh != null:
			_mark_graybox(mesh)
	# The model hangs on the body, not in Visuals: the ragdoll hides Visuals when knocked down,
	# and ModelAnimator then flies the model with the ragdoll instead of its graybox limbs.
	var ragdoll: Node = body.get_node_or_null("Ragdoll")
	if ragdoll != null:
		for mesh: Node in ragdoll.find_children("*", "MeshInstance3D", true, false):
			_mark_graybox(mesh as MeshInstance3D)
	var model: Node3D = _add_model(body, CHARACTER_DIR % id, Vector3(0.0, FEET_Y, 0.0))
	# The punch component shows its graybox fist during each punch: the model's own arm punches.
	var fist := visuals.get_node_or_null("PunchFist") as MeshInstance3D
	if fist != null and model != null:
		fist.set_meta(&"play_models_mesh", fist.mesh)
		fist.add_to_group(FIST_GROUP)
		fist.mesh = null if _show_models else fist.mesh
	var skeleton := model.find_child("Skeleton3D", true, false) as Skeleton3D if model != null else null
	if skeleton != null:
		var animator := ModelAnimator.new()
		animator.name = "Animator"
		animator.body = body
		animator.skeleton = skeleton
		if ResourceLoader.exists(MOTION % id):
			animator.motion = load(MOTION % id) as ModelMotion
		model.add_child(animator)


func _skin_arena(arena: Node3D) -> void:
	var file: String = arena.scene_file_path.get_file().get_basename()
	var id: String = file.trim_prefix("arena_")
	if not ResourceLoader.exists(ARENA_DIR % file):
		return
	# Only the map's own shapes: actors spawned later are skinned on their own.
	for mesh: Node in arena.find_children("*", "MeshInstance3D", true, false):
		if not _inside_actor(mesh, arena):
			_mark_graybox(mesh as MeshInstance3D)
	var model: Node3D = _add_model(arena, ARENA_DIR % file, Vector3(0.0, float(GALLERY.GROUND.get(id, 0.0)), 0.0))
	if model == null:
		return
	for scenery: Node in model.find_children("Backdrop_*", "MeshInstance3D", true, false):
		(scenery as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_light(id)


## True for meshes of characters, bombs and other bodies the match already put under the map.
func _inside_actor(node: Node, arena: Node) -> bool:
	var parent: Node = node.get_parent()
	while parent != null and parent != arena:
		if parent is CharacterBody3D or parent is RigidBody3D or parent is MatchDirector:
			return true
		parent = parent.get_parent()
	return false


func _light(id: String) -> void:
	var mood: Array = GALLERY.MOODS.get(id, [])
	var worlds: Array[Node] = find_children("*", "WorldEnvironment", true, false)
	var suns: Array[Node] = find_children("*", "DirectionalLight3D", true, false)
	if mood.size() < 8 or worlds.is_empty() or suns.is_empty():
		return
	var env: Environment = (worlds[0] as WorldEnvironment).environment
	env.background_color = mood[0]
	env.ambient_light_color = mood[3]
	env.ambient_light_energy = mood[5]
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_density = 1.0
	env.fog_sky_affect = 0.0
	env.fog_light_color = mood[1]
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 6.0
	env.fog_depth_begin = mood[6]
	env.fog_depth_end = mood[7]
	var sun: DirectionalLight3D = suns[0] as DirectionalLight3D
	sun.light_color = mood[2]
	sun.light_energy = mood[4]
	sun.rotation_degrees = Vector3(-52.0, 32.0, 0.0)
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 60.0


func _swap(parent: Node, graybox: Array, path: String, offset: Vector3) -> Node3D:
	for child_name: String in graybox:
		var mesh := parent.get_node_or_null(child_name) as MeshInstance3D
		if mesh != null:
			_mark_graybox(mesh)
	return _add_model(parent, path, offset)


func _mark_graybox(mesh: MeshInstance3D) -> void:
	mesh.add_to_group(GRAYBOX_GROUP)
	mesh.visible = not _show_models


func _add_model(parent: Node, path: String, offset: Vector3) -> Node3D:
	var scene := _model(path)
	if scene == null:
		return null
	var model := scene.instantiate() as Node3D
	model.name = "Model"
	model.position = offset
	model.visible = _show_models
	model.add_to_group(MODEL_GROUP)
	parent.add_child(model)
	return model


func _model(path: String) -> PackedScene:
	if not _models.has(path):
		_models[path] = load(path) as PackedScene if ResourceLoader.exists(path) else null
		if _models[path] == null:
			push_warning("play_models: missing model %s, keeping the graybox" % path)
	return _models[path]


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_F2:
		return
	_show_models = not _show_models
	for node: Node in get_tree().get_nodes_in_group(MODEL_GROUP):
		(node as Node3D).visible = _show_models
	for node: Node in get_tree().get_nodes_in_group(GRAYBOX_GROUP):
		(node as Node3D).visible = not _show_models
	for node: Node in get_tree().get_nodes_in_group(FIST_GROUP):
		(node as MeshInstance3D).mesh = null if _show_models else node.get_meta(&"play_models_mesh") as Mesh
	_hint.text = _hint_text()
	get_viewport().set_input_as_handled()


func _build_hint() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	_hint = Label.new()
	_hint.position = Vector2(12, 12)
	_hint.add_theme_font_size_override(&"font_size", 15)
	_hint.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_hint.add_theme_constant_override(&"outline_size", 4)
	_hint.text = _hint_text()
	layer.add_child(_hint)


func _hint_text() -> String:
	return "模型試玩：%s（F2 切換模型／灰盒）　Page Up/Down 換場地\nT 調校面板　C 近／遠鏡頭\n移動 WASD／方向鍵　J 出拳　K 跑（按住）　空白鍵 跳　L 抓／丟　I 炸彈" \
		% ("顯示模型" if _show_models else "顯示灰盒")
