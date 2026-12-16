extends ArenaRegistry
## Play or measure any game mode: two keyboard seats plus bots on any arena, rounds repeating.
## Play:  godot --path . res://tests/m4_sandbox.tscn -- --mode=res://config/modes/ctf.tres --arena=football
## Perf:  M4_MODE=<rule .tres> M4_ARENA=<map> GODOT_MCP_RUNTIME=0 godot --path . --disable-vsync
##        --max-fps 0 --script res://tests/perf_audit.gd -- --profile m1 --scene res://tests/m4_sandbox.tscn
## Without a mode it plays the default rule (config/game_mode_rule.tres). Page Up/Down change maps.

const BOTS: Array[String] = [
	"res://config/bots/tier1_brawler.tres", "res://config/bots/tier1_bomber.tres",
	"res://config/bots/tier1_charger.tres", "res://config/bots/tier2_sticky.tres",
	"res://config/bots/tier2_impact.tres", "res://config/bots/tier2_heavy.tres",
]

var rule: GameModeRule
var bot_count: int = 6
var _camera: Camera3D
var _score: Label
var _banner: Label


func _ready() -> void:
	var rule_path: String = OS.get_environment("M4_MODE")
	var arena_id: String = OS.get_environment("M4_ARENA")
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			rule_path = arg.trim_prefix("--mode=")
		elif arg.begins_with("--arena="):
			arena_id = arg.trim_prefix("--arena=")
		elif arg.begins_with("--bots="):
			bot_count = clampi(arg.trim_prefix("--bots=").to_int(), 0, 6)
	rule = load(rule_path) as GameModeRule if ResourceLoader.exists(rule_path) else null
	if rule == null:
		rule = MatchDirector.DEFAULT_RULE
	if rule.team_mode and rule.teams() == 1:
		# Co-op: the mode brings the enemies; M4_WAVE starts at a later wave for measurements.
		bot_count = 0
		rule = rule.duplicate(true) as GameModeRule
		if OS.get_environment("M4_WAVE").is_valid_int():
			rule.options[&"start_wave"] = OS.get_environment("M4_WAVE").to_int()
		if arena_id.is_empty():
			arena_id = str(rule.options.get("arena", ""))
	_build_view()
	arena_changed.connect(_start)
	if arena_id.is_empty() or not switch_arena(StringName(arena_id)):
		switch_arena(&"shroom")


func _build_view() -> void:
	var environment: WorldEnvironment = WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.55, 0.68, 0.82)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color(0.7, 0.7, 0.75)
	add_child(environment)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	add_child(sun)
	_camera = Camera3D.new()
	_camera.fov = 45.0
	add_child(_camera)
	var hud: CanvasLayer = CanvasLayer.new()
	add_child(hud)
	_score = Label.new()
	_score.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score.add_theme_font_size_override(&"font_size", 26)
	hud.add_child(_score)
	_banner = Label.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.add_theme_font_size_override(&"font_size", 56)
	_banner.hide()
	hud.add_child(_banner)


func _start(_id: StringName, map: Node3D) -> void:
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = map
	director.spawn_registry = self
	director.score_label = _score
	director.banner_label = _banner
	map.add_child(director)
	director.add_player(1)
	director.add_player(2)
	for i: int in bot_count:
		director.add_bot(load(BOTS[i % BOTS.size()]) as BotProfile)
	director.start()
	var size: Vector2 = map.get_meta(&"focus_size", Vector2(20, 14))
	var centre: Vector3 = director.arena_centre() - Vector3(0, 0.6, 0)
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var span: float = maxf(size.y, size.x / maxf(viewport_size.x / maxf(1.0, viewport_size.y), 0.1))
	_camera.look_at_from_position(centre + Vector3(0, 0.68, 0.74).normalized() * span * 1.2, centre)


func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode not in [KEY_PAGEUP, KEY_PAGEDOWN]:
		return
	var ids: Array[StringName] = MAPS.keys()
	switch_arena(ids[posmod(ids.find(active_id) + (1 if key.keycode == KEY_PAGEDOWN else -1), ids.size())])
	get_viewport().set_input_as_handled()
