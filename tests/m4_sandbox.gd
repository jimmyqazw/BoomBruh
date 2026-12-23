extends ArenaRegistry
## Play or measure any game mode: two keyboard seats plus bots on any arena, rounds repeating.
## Play:  godot --path . res://tests/m4_sandbox.tscn -- --mode=res://config/modes/ctf.tres --arena=football
## Perf:  M4_MODE=<rule .tres> M4_ARENA=<map> GODOT_MCP_RUNTIME=0 godot --path . --disable-vsync
##        --max-fps 0 --script res://tests/perf_audit.gd -- --profile m1 --scene res://tests/m4_sandbox.tscn
## Without a mode it plays the default rule (config/game_mode_rule.tres). B changes the map (Shift+B back).
## With `arena_matches` on (tests/play_models.gd) and no mode given, every arena starts its own signature match
## (config/arena_modes.json) and M goes to the arena's next one.

const BOTS: Array[String] = [
	"res://config/bots/tier1_brawler.tres", "res://config/bots/tier1_bomber.tres",
	"res://config/bots/tier1_charger.tres", "res://config/bots/tier2_sticky.tres",
	"res://config/bots/tier2_impact.tres", "res://config/bots/tier2_heavy.tres",
]

signal match_started(entry: Dictionary, number: int, count: int)

var rule: GameModeRule
## Set before adding to the tree.
var arena_matches: bool = false
var bot_count: int = 6
## The original's follow camera (GroupCamera): players are framed, bots are not.
var _camera: GroupCamera
var _lens: LensEffects
var _music: MusicManager
var _environment: Environment
var _sun: DirectionalLight3D
var _match: int = 0
var _director: MatchDirector
var _score: Label
## The match screen (T-704): scoreboard, clock, tags and arrows.
var _hud: HudInGame
var _banner: Label


func _ready() -> void:
	var rule_path: String = OS.get_environment("M4_MODE")
	var arena_id: String = OS.get_environment("M4_ARENA")
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			rule_path = arg.trim_prefix("--mode=")
		elif arg.begins_with("--arena="):
			arena_id = arg.trim_prefix("--arena=")
		elif arg.begins_with("--match="):
			_match = maxi(arg.trim_prefix("--match=").to_int() - 1, 0)
		elif arg.begins_with("--bots="):
			bot_count = clampi(arg.trim_prefix("--bots=").to_int(), 0, 6)
	rule = load(rule_path) as GameModeRule if ResourceLoader.exists(rule_path) else null
	if rule == null:
		rule = MatchDirector.DEFAULT_RULE
	else:
		arena_matches = false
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
	_environment = environment.environment
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	add_child(sun)
	_sun = sun
	_camera = GroupCamera.new()
	_camera.auto_arena = false
	# Keyboard seat 2 usually stands idle here: follow seat 1 only.
	_camera.lead_seat = 1
	_lens = LensEffects.new()
	add_child(_lens)
	# Sound effects and music, as in the real match scene (main_graybox.tscn).
	var audio := AudioManager.new()
	audio.name = &"Audio"
	add_child(audio)
	_music = MusicManager.new()
	_music.name = &"Music"
	add_child(_music)
	add_child(_camera)
	var hud: CanvasLayer = CanvasLayer.new()
	add_child(hud)
	_score = Label.new()
	_score.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_score.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_score.offset_top = 8.0
	HudStyle.score(_score, 24)
	hud.add_child(_score)
	_banner = Label.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	HudStyle.ribbon(_banner, 50)
	_banner.hide()
	hud.add_child(_banner)


func _start(id: StringName, map: Node3D) -> void:
	var look: ArenaLook = ArenaLook.of(id)
	if look != null:
		look.apply(_environment, _sun, _lens)
	_music.set_arena(id)
	var entry: Dictionary = ArenaModes.match_at(id, _match) if arena_matches else {}
	var own_rule: GameModeRule = ArenaModes.rule_for(entry)
	if own_rule != null:
		rule = own_rule
	var director: MatchDirector = MatchDirector.new()
	_director = director
	_banner.hide()
	director.rule = rule
	director.arena = map
	director.spawn_registry = self
	_camera.clear_targets()
	_camera.arena = map
	director.score_label = _score
	_score.hide()
	if not is_instance_valid(_hud):
		_hud = load("res://scenes/ui/hud_in_game.tscn").instantiate() as HudInGame
		add_child(_hud)
	director.banner_label = _banner
	map.add_child(director)
	director.add_player(1)
	director.add_player(2)
	# A co-op match (survival) sets its own number of allied bots: none, the enemies come in waves.
	for i: int in int(entry.get("bots", bot_count)):
		director.add_bot(load(BOTS[i % BOTS.size()]) as BotProfile)
	_hud.bind(director)
	director.start()
	_camera.snap()
	if own_rule != null:
		var count: int = ArenaModes.matches(id).size()
		match_started.emit(entry, posmod(_match, count) + 1, count)


## The arena's next match, on the same map.
func next_match() -> void:
	if not arena_matches or not is_instance_valid(arena) or not is_instance_valid(_director) or _director.is_queued_for_deletion():
		return
	_match += 1
	_director.stop()
	_director.get_parent().remove_child(_director)
	_director.queue_free()
	_start.call_deferred(active_id, arena)


func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_M and arena_matches:
		next_match()
		get_viewport().set_input_as_handled()
		return
	if key.keycode != KEY_B:
		return
	_match = 0
	var ids: Array[StringName] = MAPS.keys()
	switch_arena(ids[posmod(ids.find(active_id) + (-1 if key.shift_pressed else 1), ids.size())])
	get_viewport().set_input_as_handled()
