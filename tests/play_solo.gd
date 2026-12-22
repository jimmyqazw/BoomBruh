extends "res://tests/play_models.gd"
## One character alone on a map: no bots, no match, no timer. P changes the character on the spot.
##   godot --path . res://tests/play_solo.tscn -- [--player=teddy_bear] [--quality=low|medium|high] [--arena=football|hockey|bridgit|rampage|shroom|crag|lake]
## Falling off or dying brings the character back. C switches the close camera, B the map, V opens the themes.

const NAMES: Dictionary[String, String] = {
	"teddy_bear": "泰迪熊", "plush_penguin": "布偶企鵝", "plush_dog": "布偶狗", "plush_cow": "布偶牛",
	"plush_cat": "布偶貓", "plush_raccoon": "布偶浣熊",
	"tabby_cat": "虎斑貓", "chubby_penguin": "胖企鵝",
}


## The sandbox's map and view with a single player in place of the match.
class Solo extends "res://tests/m4_sandbox.gd":
	const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
	const BACK_SECONDS: float = 1.5
	var actor: SpazBody
	var _bounds: MatchDirector
	var _wait: float = 0.0

	func _start(_id: StringName, map: Node3D) -> void:
		# Never started: only lends its centre and out-of-bounds checks.
		_bounds = MatchDirector.new()
		_bounds.arena = map
		map.add_child(_bounds)
		actor = null
		_wait = 0.0
		var size: Vector2 = map.get_meta(&"focus_size", Vector2(20, 14))
		var centre: Vector3 = _bounds.arena_centre() - Vector3(0, 0.6, 0)
		_camera.look_at_from_position(centre + Vector3(0, 0.68, 0.74).normalized() * maxf(size.y, size.x * 0.6) * 1.2, centre)

	func _physics_process(delta: float) -> void:
		if not is_instance_valid(arena) or not is_instance_valid(_bounds):
			return
		if _wait > 0.0:
			_wait -= delta
		elif not is_instance_valid(actor) or actor.is_queued_for_deletion():
			_spawn()
		elif actor.dead:
			actor.queue_free()
		elif _bounds.out_of_bounds(actor.global_position):
			EventBus.publish_entity_fell_out(actor)

	func _spawn() -> void:
		var marker: Marker3D = reserve_spawn(Kind.FREE_FOR_ALL)
		if marker == null:
			return
		actor = PLAYER.instantiate() as SpazBody
		(actor.get_node(^"Movement") as MovementComponent).player_slot = 1
		actor.name = "P1_%d" % actor.get_instance_id()
		actor.position = arena.to_local(marker.global_position)
		arena.add_child(actor)
		var health: HealthComponent = actor.get_node(^"Health") as HealthComponent
		health.died.connect(func() -> void: _wait = BACK_SECONDS, CONNECT_ONE_SHOT)
		EventBus.publish_character_spawned(actor, 1)


var _solo: Solo


func _ready() -> void:
	_player_character = CHARACTERS[0]
	var has_arena: bool = false
	for arg: String in OS.get_cmdline_user_args():
		has_arena = has_arena or arg.begins_with("--arena=")
		if arg.begins_with("--quality="):
			ModelQuality.level = ModelQuality.from_id(StringName(arg.trim_prefix("--quality=")))
		if arg.begins_with("--player=") and CHARACTERS.has(arg.trim_prefix("--player=")):
			_player_character = arg.trim_prefix("--player=")
	if not has_arena and OS.get_environment("M4_ARENA").is_empty():
		OS.set_environment("M4_ARENA", "football")
	for id: String in CHARACTERS:
		_model(CHARACTER_DIR % [id, id])
	get_tree().node_added.connect(_on_node_added)
	_solo = Solo.new()
	add_child(_solo)
	_add_feedback()
	_build_hint()
	_add_picker({"P1": "玩家 1"})
	var tuner: Node3D = TUNER.new() as Node3D
	tuner.name = "Tuner"
	add_child(tuner)
	var panel: Control = tuner.get(&"_box") as Control
	if panel != null:
		panel.visible = false
	tuner.call(&"toggle_camera")


func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and not key.echo and (key.keycode == KEY_P or key.physical_keycode == KEY_P):
		next_character()
		get_viewport().set_input_as_handled()
		return
	super(event)


func next_character() -> void:
	_player_character = CHARACTERS[(CHARACTERS.find(_player_character) + 1) % CHARACTERS.size()]
	_cast["P1"] = _player_character
	if is_instance_valid(_solo.actor) and _solo.actor.is_in_group(BODY_GROUP):
		_solo.actor.set_meta(&"play_models_character", CHARACTER_DIR % [_player_character, _player_character])
		_dress(_solo.actor)
	_picker.refresh()
	_hint.text = _hint_text()


func _hint_text() -> String:
	return "角色：%s（P 換下一個）　畫質：%s（F6 切換）\nC 近／遠鏡頭　B 換場地　V 外觀　T 調校面板　F2 模型／灰盒\n移動 WASD／方向鍵　J 出拳　K 跑（按住）　空白鍵 跳　L 抓／丟　I 炸彈" \
		% [NAMES.get(_player_character, _player_character), QUALITY_NAMES[ModelQuality.level]]
