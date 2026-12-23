extends Node
## PO playtest: the M4 sandbox (keyboard seats + bots, any mode, B changes the map) with the characters' models on.
## Arenas, bombs, boxes, balls and flags bring their own models (ModelSkin, T-506). Bodies, physics and rules are the
## game's own, so mechanics and feel are the real ones.
##   godot --path . res://tests/play_models.tscn -- [--arena=football|hockey|bridgit|rampage|shroom|crag|lake] [--bots=0..6]
##     [--character=<id in config/characters/>] [--mode=res://config/modes/<mode>.tres]
## Each arena plays its original matches (config/arena_modes.json): the signature match first, M for the next one.
## --match=2 starts with the second; --mode=… keeps one mode on every arena instead.
## Without --character everyone gets one of the nine characters and keeps it all match. Several names (--character=plush_dog,plush_penguin) keep the match to those characters.
## --player=teddy_bear keeps player 1 on that character through every respawn, round and map.
## P, or the button at the top right, gives player 1 the next character on the spot, and keeps it like --player.
## T (or F4) shows or hides the sliders, C (or F5) switches the close camera (tests/play_tuner.gd); --tuner starts with both on.
## --quality=low|medium|high picks the model versions to start with (ModelQuality); F6 changes them on the spot.
## V opens the panel for the characters' themes, colours and rim light (ThemePicker), Shift+V gives player 1 the next theme.
## F2 toggles models / graybox (to compare a model against its collision shape).
## --grabber makes every bot one that grabs its target, holds it a while and lets go (tests/play_grabber_bot.gd).

const SANDBOX: PackedScene = preload("res://tests/m4_sandbox.tscn")
## The characters come from the content catalog (config/characters/, T-700): a new file there shows up here.
static var CHARACTERS: Array[String] = _catalog_ids()
static var NAMES: Dictionary[String, String] = _catalog_names()
const PICKER: PackedScene = preload("res://scenes/ui/theme_picker.tscn")
const TUNER: GDScript = preload("res://tests/play_tuner.gd")
const BODY_GROUP: StringName = &"play_models_body"
## Team match: a ring in the team's colour under each character, since the models keep their own colours.
const RING_GROUP: StringName = &"play_models_ring"
const QUALITY_NAMES: Array[String] = ["低", "中", "高"]
const GRABBER: GDScript = preload("res://tests/play_grabber_bot.gd")

var _roster: Array[String] = CHARACTERS.duplicate()
var _next_character: int = 0
var _player_character: String = ""
## Seat or bot label -> character, so nobody changes looks on a respawn.
var _cast: Dictionary[String, String] = {}
var _show_models: bool = true
var _models: Dictionary = {}
var _sandbox: Node
var _hint: Label
var _match_text: String = ""
var _intro: Label
var _intro_tween: Tween
var _grabber: bool = false
var _picker: ThemePicker
var _switch: Button


static func _catalog_ids() -> Array[String]:
	var ids: Array[String] = []
	for entry: CharacterEntry in ContentCatalog.characters():
		ids.append(String(entry.character_id))
	return ids


static func _catalog_names() -> Dictionary[String, String]:
	var names: Dictionary[String, String] = {}
	for entry: CharacterEntry in ContentCatalog.characters(true):
		names[String(entry.character_id)] = entry.title()
	return names


## The character's model file (low quality; ModelQuality picks the version).
static func _path(id: String) -> String:
	var entry: CharacterEntry = ContentCatalog.character(StringName(id))
	return entry.model_path if entry != null else ""


func _ready() -> void:
	var has_arena: bool = false
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--arena="):
			has_arena = true
		elif arg == "--grabber":
			_grabber = true
		elif arg.begins_with("--quality="):
			ModelQuality.level = ModelQuality.from_id(StringName(arg.trim_prefix("--quality=")))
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
	# Read every model now, not in the middle of a fight.
	for id: String in _roster:
		_model(_path(id))
	get_tree().node_added.connect(_on_node_added)
	_build_hint()
	_add_picker({"P1": "玩家 1", "P2": "玩家 2", "Bot": "電腦"})
	var sandbox: Node = SANDBOX.instantiate()
	_sandbox = sandbox
	sandbox.set(&"arena_matches", true)
	sandbox.connect(&"match_started", _on_match_started)
	add_child(sandbox)
	_add_feedback()
	var tuner: Node3D = TUNER.new() as Node3D
	tuner.name = "Tuner"
	add_child(tuner)
	var panel: Control = tuner.get(&"_box") as Control
	if panel != null and not OS.get_cmdline_user_args().has("--tuner-selftest"):
		panel.visible = OS.get_cmdline_user_args().has("--tuner")  # T opens it
		if panel.visible:
			tuner.call(&"toggle_camera")


func _exit_tree() -> void:
	ModelSkin.shapes_only = false
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)


func _on_node_added(node: Node) -> void:
	if node is SpazBody:
		_skin_character.call_deferred(node)


## The game's hit feedback, as in scenes/main_graybox.tscn: effects (hit flash, sparks),
## hitstop with camera shake, and the original's sweat, punch flash, life bar and
## damage count (HitFeedback). No sounds yet (developer, 2026-12-21). The sandbox alone has none of them.
func _add_feedback() -> void:
	var systems: Dictionary[String, Node] = {"Vfx": VfxPool.new(), "Juice": JuiceDirector.new(), "HitFeedback": HitFeedback.new()}
	for id: String in systems:
		systems[id].name = id
		add_child(systems[id])


func _skin_character(body: SpazBody) -> void:
	if not is_instance_valid(body) or not body.is_inside_tree() or body.has_meta(&"play_models_done"):
		return
	body.set_meta(&"play_models_done", true)
	# MatchDirector names the actors P<seat>_<id> and Bot<n>_<id>.
	var who: String = String(body.name).get_slice("_", 0)
	if not _cast.has(who):
		if who == "P1" and not _player_character.is_empty():
			_cast[who] = _player_character
		else:
			_cast[who] = _roster[_next_character % _roster.size()]
			_next_character += 1
	body.set_meta(&"play_models_character", _path(_cast[who]))
	if who == "P1" and is_instance_valid(_switch):
		_show_character()
	var brain: AIBrain = body.get_node_or_null(^"Brain") as AIBrain
	if _grabber and brain != null:
		brain.profile = GRABBER.new() as BotProfile
	body.add_to_group(BODY_GROUP)
	_add_ring(body)
	_dress(body)
	ThemeManager.dress(body, _owner_of(who))


## All bots share one look.
func _owner_of(who: String) -> String:
	return "Bot" if who.begins_with("Bot") else who


func _add_picker(owners: Dictionary[String, String]) -> void:
	ThemeManager.restore()
	_picker = PICKER.instantiate() as ThemePicker
	_picker.owners = owners
	_picker.model_of = _model_worn_by
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 11
	add_child(layer)
	var side: MarginContainer = MarginContainer.new()
	side.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	side.mouse_filter = Control.MOUSE_FILTER_IGNORE
	side.add_theme_constant_override(&"margin_right", 12)
	layer.add_child(side)
	_picker.size_flags_horizontal = Control.SIZE_SHRINK_END
	_picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	side.add_child(_picker)


func _model_worn_by(owner_id: String) -> String:
	for who: String in _cast:
		if _owner_of(who) == owner_id:
			return ModelQuality.path(_path(_cast[who]))
	return ""


func _add_ring(body: SpazBody) -> void:
	var rule: GameModeRule = _sandbox.get(&"rule") as GameModeRule if is_instance_valid(_sandbox) else null
	if rule == null or not rule.team_mode:
		return
	var ring: FloorGlow = FloorGlow.create(0.8, body.body_color, 0.65, 0.0)
	ring.name = "TeamRing"
	ring.top_level = true
	ring.add_to_group(RING_GROUP)
	body.add_child(ring)


## The team lights lie on the floor under their characters, also under a jump; none over a drop.
func _physics_process(_delta: float) -> void:
	for node: Node in get_tree().get_nodes_in_group(RING_GROUP):
		var ring: FloorGlow = node as FloorGlow
		var from: Vector3 = (ring.get_parent() as Node3D).global_position
		var hit: Dictionary = {}
		if from.is_finite():
			hit = ring.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 4.0, 1))
		ring.visible = not hit.is_empty()
		if not hit.is_empty():
			ring.follow(hit["position"] as Vector3, hit["normal"] as Vector3)


func _dress(body: SpazBody) -> void:
	body.model = _model(body.get_meta(&"play_models_character") as String) if _show_models else null


## The character model `base` for the current quality.
func _model(base: String) -> PackedScene:
	var path: String = ModelQuality.path(base)
	if not _models.has(path):
		_models[path] = load(path) as PackedScene if ResourceLoader.exists(path) else null
		if _models[path] == null:
			push_warning("play_models: missing model %s, keeping the graybox" % path)
	return _models[path]


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_P or key.physical_keycode == KEY_P:
		next_character()
		get_viewport().set_input_as_handled()
		return
	if key.keycode == KEY_F6:
		set_quality(wrapi(ModelQuality.level + 1, 0, ModelQuality.SUFFIXES.size()) as ModelQuality.Level)
		get_viewport().set_input_as_handled()
		return
	if key.keycode == KEY_V and key.shift_pressed:
		ThemeManager.next("P1")
		_picker.refresh()
		get_viewport().set_input_as_handled()
		return
	if key.keycode == KEY_V or (key.keycode == KEY_ESCAPE and _picker.visible):
		if _picker.visible:
			_picker.close()
		else:
			_picker.open()
		get_viewport().set_input_as_handled()
		return
	if key.keycode != KEY_F2:
		return
	_show_models = not _show_models
	ModelSkin.shapes_only = not _show_models
	ModelSkin.refresh_all(get_tree())
	for node: Node in get_tree().get_nodes_in_group(BODY_GROUP):
		_dress(node as SpazBody)
	_hint.text = _hint_text()
	get_viewport().set_input_as_handled()


## Shows every model on screen in another version; bodies, bombs and the match go on undisturbed.
func set_quality(level: ModelQuality.Level) -> void:
	ModelQuality.level = level
	_models.clear()
	SpazBody.forget_looks()
	ModelSkin.refresh_all(get_tree())
	for node: Node in get_tree().get_nodes_in_group(BODY_GROUP):
		_dress(node as SpazBody)
	_picker.refresh()
	_hint.text = _hint_text()


func _build_hint() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	_hint = Label.new()
	_hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)  # the scoreboard (T-704) has the top left
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_left = 12.0
	_hint.offset_bottom = -10.0
	HudStyle.plain(_hint, 15)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_hint.text = _hint_text()
	layer.add_child(_hint)
	_intro = Label.new()
	_intro.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_intro.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_intro.offset_top = 170.0
	_intro.offset_left = -420.0
	_intro.offset_right = 420.0
	_intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	HudStyle.ribbon(_intro, 26)
	_intro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_intro.hide()
	layer.add_child(_intro)
	_switch = Button.new()
	_switch.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_switch.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_switch.position = Vector2(-12, 64)
	_switch.focus_mode = Control.FOCUS_NONE  # the keys stay with the game
	_switch.add_theme_font_size_override(&"font_size", 18)
	_switch.pressed.connect(next_character)
	layer.add_child(_switch)
	_show_character()


## Player 1 takes the next character on the spot and keeps it through respawns, rounds and maps.
func next_character() -> void:
	var now: String = _player_character if not _player_character.is_empty() else _cast.get("P1", CHARACTERS[CHARACTERS.size() - 1])
	_player_character = CHARACTERS[(CHARACTERS.find(now) + 1) % CHARACTERS.size()]
	_cast["P1"] = _player_character
	for node: Node in get_tree().get_nodes_in_group(BODY_GROUP):
		var body: SpazBody = node as SpazBody
		if String(body.name).get_slice("_", 0) == "P1":
			body.set_meta(&"play_models_character", _path(_player_character))
			_dress(body)
	_picker.refresh()
	_hint.text = _hint_text()
	_show_character()


func _show_character() -> void:
	var id: String = _player_character if not _player_character.is_empty() else _cast.get("P1", "")
	_switch.text = "換角色（P）：%s" % NAMES.get(id, id) if not id.is_empty() else "換角色（P）"


## Name and goal of the match: large for a few seconds, then in the corner.
func _on_match_started(entry: Dictionary, number: int, count: int) -> void:
	_match_text = "比賽 %d/%d：%s（M 換比賽）\n" % [number, count, entry.get("title", "")]
	_hint.text = _hint_text()
	_show_character()
	_intro.text = "%s\n%s" % [entry.get("title", ""), entry.get("goal", "")]
	_intro.modulate.a = 1.0
	_intro.show()
	if _intro_tween != null:
		_intro_tween.kill()
	_intro_tween = create_tween()
	_intro_tween.tween_interval(4.0)
	_intro_tween.tween_property(_intro, ^"modulate:a", 0.0, 0.6)
	_intro_tween.tween_callback(_intro.hide)


func _hint_text() -> String:
	return _match_text + "模型試玩：%s（F2 切換模型／灰盒）　畫質：%s（F6 切換）　B 換場地\nP 換角色　V 角色外觀　T 調校面板　C 近／遠鏡頭\n移動 WASD／方向鍵　J 出拳　K 跑（按住）　空白鍵 跳　L 抓／丟　I 炸彈" \
		% ["顯示模型" if _show_models else "顯示灰盒", QUALITY_NAMES[ModelQuality.level]]
