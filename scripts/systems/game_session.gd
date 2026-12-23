class_name GameSession
extends ArenaRegistry
## One sitting of play (T-703), started from the menus with a GameSetup: the chosen games run as a series
## (PlaylistManager) with the group camera, hit feedback, the match HUD, and each player in the character and colours
## of their profile. Nothing here names a mode, arena or character: they all come from the setup and the catalog.
## `finished` reports the series' result (empty when the players left early); the menu takes over again.
##   var session := GameSession.create(setup); add_child(session); session.finished.connect(...)

signal finished(result: Dictionary)

const HUD: PackedScene = preload("res://scenes/ui/hud_in_game.tscn")
const PAUSE: PackedScene = preload("res://scenes/ui/pause_settings.tscn")
const PODIUM: PackedScene = preload("res://scenes/ui/podium_results.tscn")
const RING_GROUP: StringName = &"game_session_ring"
const BOT_OWNER: String = "Bot"

var setup: GameSetup
var playlist: PlaylistManager
var hud: HudInGame
var camera: GroupCamera
var juice: JuiceDirector
## Sound effects and music (T-721). Both listen to EventBus themselves.
var audio: AudioManager
var music: MusicManager

var _environment: Environment
var _sun: DirectionalLight3D
var _banner: Label
var _models: Dictionary[String, PackedScene] = {}
## "P1" / "Bot3" (the start of an actor's name) -> its character's model file.
var _cast: Dictionary[String, String] = {}
var _next_bot_character: int = 0
var _pause: PauseSettings
var _podium: PodiumResults
var _ui: CanvasLayer
var _done: bool = false


static func create(what: GameSetup) -> GameSession:
	var session: GameSession = (load("res://scenes/game_session.tscn") as PackedScene).instantiate() as GameSession
	session.setup = what
	return session


func _ready() -> void:
	if setup == null or not setup.is_valid():
		push_warning("GameSession: nothing to play")
		_finish.call_deferred({})
		return
	SaveManager.restore_looks()
	_build_view()
	arena_changed.connect(_on_arena_changed)
	get_tree().node_added.connect(_on_node_added)
	playlist = PlaylistManager.new()
	playlist.name = "Playlist"
	playlist.registry = self
	playlist.games.assign(setup.games.duplicate(true))
	playlist.series = setup.series
	playlist.shuffle = setup.shuffle
	playlist.team_looks = setup.looks.duplicate()
	if setup.length > 0:
		playlist.series_length = setup.length
		playlist.ffa_series_points = setup.length
	playlist.banner_label = _banner
	add_child(playlist)
	var coop: bool = setup.series == GameSetup.COOP
	var teams: bool = setup.series == GameSetup.TEAMS
	for player: Dictionary in setup.players:
		# Teams picked in the party lobby (T-707); 0 lets the playlist alternate.
		playlist.add_player(int(player.get("seat", 1)), 1 if coop else (clampi(int(player.get("team", 0)), 0, PartyRoom.TEAMS) if teams else 0))
	var bots: Array[Resource] = ContentCatalog.bots()
	var count: int = 0 if coop else clampi(setup.bots, 0, PlaylistManager.MAX_PLAYERS - setup.players.size())
	var sides: Array[int] = []
	if teams and not setup.bot_sides.is_empty():
		sides = setup.bot_sides
	elif teams and setup.players.all(func(p: Dictionary) -> bool: return int(p.get("team", 0)) > 0):
		sides = GameSetup.bot_teams(setup.players, count)
	for i: int in count:
		if bots.is_empty():
			break
		playlist.add_bot(bots[i % bots.size()] as BotProfile, sides[i] if i < sides.size() else 0)
	playlist.game_started.connect(_on_game_started)
	playlist.series_finished.connect(_on_series_finished)
	playlist.auto_advance = setup.series == GameSetup.COOP   # else the standings' button goes on (T-718)
	playlist.game_finished.connect(_on_game_finished)
	SaveManager.setting_changed.connect(_on_setting_changed)
	if not playlist.start():
		push_warning("GameSession: the playlist did not start")
		_finish.call_deferred({})


## A new model quality shows at once on everyone.
func _on_setting_changed(key: String, _value: Variant) -> void:
	if key != GameSettings.KEY_QUALITY:
		return
	_models.clear()
	SpazBody.forget_looks()
	ModelSkin.refresh_all(get_tree())
	for node: Node in find_children("*", "SpazBody", true, false):
		var body: SpazBody = node as SpazBody
		if body.has_meta(&"game_session_model"):
			body.model = _model(str(body.get_meta(&"game_session_model")))


func _exit_tree() -> void:
	if SaveManager.setting_changed.is_connected(_on_setting_changed):
		SaveManager.setting_changed.disconnect(_on_setting_changed)
	if get_tree().paused:
		get_tree().paused = false
	if get_tree().node_added.is_connected(_on_node_added):
		get_tree().node_added.disconnect(_on_node_added)
	Engine.time_scale = 1.0


## Leaves at once (the pause menu's "leave"); `finished` reports an empty result.
func leave() -> void:
	resume()
	if is_instance_valid(playlist):
		playlist.stop()
	_finish({})


func director() -> MatchDirector:
	return playlist.director if is_instance_valid(playlist) and is_instance_valid(playlist.director) else null


## The model file the actor named `who` ("P1", "Bot3") wears.
func character_of(who: String) -> String:
	return _cast.get(who, "")


func _unhandled_input(event: InputEvent) -> void:
	if _done or is_instance_valid(_podium) or is_paused():
		return
	if InputHub.asks_for_menu(event):
		get_viewport().set_input_as_handled()
		pause()


## Stops the game and shows the pause menu (resume, settings, leave).
func pause() -> void:
	if is_paused() or _done:
		return
	_pause = PAUSE.instantiate() as PauseSettings
	_pause.in_game = true
	_pause.resumed.connect(resume)
	_pause.leave_requested.connect(leave)
	_ui.add_child(_pause)
	get_tree().paused = true


func resume() -> void:
	if is_instance_valid(_pause):
		_pause.queue_free()
	_pause = null
	get_tree().paused = false


func is_paused() -> bool:
	return is_instance_valid(_pause) and not _pause.is_queued_for_deletion()


func podium() -> PodiumResults:
	return _podium if is_instance_valid(_podium) else null


func _build_view() -> void:
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.55, 0.68, 0.82)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.7, 0.7, 0.75)
	add_child(world)
	_environment = world.environment
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-55, -30, 0)
	add_child(_sun)
	camera = GroupCamera.new()
	camera.name = "Camera"
	add_child(camera)
	camera.make_current()
	juice = JuiceDirector.new()
	juice.name = "Juice"
	juice.camera = camera
	add_child(juice)
	var vfx: VfxPool = VfxPool.new()
	vfx.name = "Vfx"
	add_child(vfx)
	var hits: HitFeedback = HitFeedback.new()
	hits.name = "HitFeedback"
	add_child(hits)
	audio = AudioManager.new()
	audio.name = "Audio"
	add_child(audio)
	music = MusicManager.new()
	music.name = "Music"
	add_child(music)
	hud = HUD.instantiate() as HudInGame
	hud.camera = camera
	for player: Dictionary in setup.players:
		var profile: Dictionary = SaveManager.profile(str(player.get("profile", "")))
		if not profile.is_empty():
			hud.names[int(player.get("seat", 1))] = profile["name"]
	add_child(hud)
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	_ui = CanvasLayer.new()
	_ui.layer = 15
	_ui.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_ui)
	_banner = Label.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	HudStyle.ribbon(_banner, 50)
	_banner.hide()
	layer.add_child(_banner)


func _on_arena_changed(id: StringName, map: Node3D) -> void:
	# The arena before is out of the tree but not deleted yet, so the camera would still look at it.
	camera.arena = map
	music.set_arena(id)
	var look: ArenaLook = ArenaLook.of(id)
	if look != null:
		look.apply(_environment, _sun)


func _on_game_started(_number: int, _rule: GameModeRule, _arena_id: StringName) -> void:
	hud.bind(playlist.director)
	juice.set_epic(setup.epic)
	camera.snap()


func _on_series_finished(result: Dictionary) -> void:
	if _done or is_instance_valid(_podium):
		return
	var totals: Dictionary = result.get("totals", {})
	var winner: int = int(result.get("winner", 0))
	var ffa: bool = setup.series == GameSetup.FFA
	var places: Array[Dictionary] = _ranking(result.get("players", []), totals, winner)
	var title: String = "%s 獲勝！" % (places[0]["name"] if ffa and not places.is_empty() else \
		HudInGame.TEAM_WORDS[clampi(setup.look_of(winner) - 1, 0, HudInGame.TEAM_WORDS.size() - 1)])
	# Deferred: the playlist is still inside its own result handler and uses its match right after.
	_show_podium.call_deferred(title, places, "", result)


## A co-op level ends after each game: the players in order with the stars it earned.
func _on_game_finished(result: Dictionary) -> void:
	if setup.series != GameSetup.COOP:
		_show_standings.call_deferred(result)
		return
	if _done or is_instance_valid(_podium):
		return
	var places: Array[Dictionary] = _ranking(result.get("players", []), {}, 0)
	var won: bool = (result.get("winners", []) as Array).has(1)
	# PlaylistManager.record_coop_score: {rank, total, rating, stars, best_rating, best_stars}.
	var rating: Variant = result.get("rating", {})
	var stars: int = clampi(int((rating as Dictionary).get("stars", 0)), 0, 3) if rating is Dictionary else 0
	var note: String = "評價：%s" % ("★".repeat(stars) + "☆".repeat(3 - stars))
	_show_podium.call_deferred("過關！" if won else "失敗", places, note, result)


## Everyone in the match, best first (PodiumResults.show_results): the winning side, then by its series points, then by
## their own knock-outs (their score in co-op); equals share a place. A free-for-all counts each player's series points.
## Not the score in a team series: each mode counts something else there (seconds held, milliseconds, nothing).
func _ranking(records: Array, totals: Dictionary, winner: int) -> Array[Dictionary]:
	var ffa: bool = setup.series == GameSetup.FFA
	var worth: Callable = func(record: Dictionary) -> Array:
		var team: int = int(record["team"])
		return [1 if team == winner else 0, int(totals.get(team, 0)), 0 if ffa else int(record["kills" if setup.series == GameSetup.TEAMS else "score"])]
	var order: Array = records.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var one: Array = worth.call(a)
		var other: Array = worth.call(b)
		return one > other if one != other else int(a["id"]) < int(b["id"]))
	var places: Array[Dictionary] = []
	var place: int = 0
	for i: int in order.size():
		var record: Dictionary = order[i]
		if i == 0 or worth.call(record) != worth.call(order[i - 1]):
			place = i + 1
		var index: int = int(record["id"]) - 1
		var look: Dictionary = player_look(index)
		if look.is_empty():
			continue
		look["person"] = int(playlist.players[index]["seat"]) > 0
		look["place"] = place
		look["team"] = setup.look_of(int(record["team"])) if setup.series == GameSetup.TEAMS else 0
		look["line"] = "%d 分" % (int(totals.get(int(record["team"]), 0)) if ffa else int(record["score"]))
		if setup.series == GameSetup.TEAMS:
			look["line"] = "%d 勝・%d 擊倒" % [int(totals.get(int(record["team"]), 0)), int(record["kills"])]
		places.append(look)
	return places


## Between two games of a series: who won this one and everyone's place so far; its button starts the next game.
func _show_standings(result: Dictionary) -> void:
	if _done or result.has("series") or is_instance_valid(_podium) or not is_inside_tree() or not is_instance_valid(playlist):
		return
	resume()
	hud.visible = false
	var teams: bool = setup.series == GameSetup.TEAMS
	var won: PackedStringArray = []
	for id: Variant in result.get("winners", []) as Array:
		won.append(HudInGame.TEAM_WORDS[clampi(setup.look_of(int(id)) - 1, 0, HudInGame.TEAM_WORDS.size() - 1)] if teams \
			else str(player_look(int(id) - 1).get("name", "?")))
	var title: String = "第 %d 場　%s" % [int(result.get("game", 1)), "平手" if won.is_empty() else "%s 獲勝" % "、".join(won)]
	var note: String = "先贏 %d 場的隊伍拿下勝利" % AwardCalc.team_series_target(playlist.series_length) if teams \
		else "先得 %d 分的人拿下勝利" % playlist.ffa_series_points
	_podium = PODIUM.instantiate() as PodiumResults
	_podium.continued.connect(_next_game)
	_podium.chose.connect(func(_id: StringName) -> void: leave())
	_ui.add_child(_podium)
	_podium.offer(&"leave", "選單")
	_podium.name_continue("下一場")
	_podium.show_results(title, _ranking(playlist.series_records(), result.get("totals", {}), 0), note)


func _next_game() -> void:
	if _done or not is_instance_valid(_podium):
		return
	_podium.queue_free()
	_podium = null
	hud.visible = true
	playlist.next_game()


func _show_podium(title: String, places: Array[Dictionary], note: String, result: Dictionary) -> void:
	if _done or is_instance_valid(_podium) or not is_inside_tree():
		return
	resume()
	if is_instance_valid(playlist):
		playlist.stop()
	hud.bind(null)
	hud.visible = false
	_podium = PODIUM.instantiate() as PodiumResults
	_podium.continued.connect(func() -> void: _finish(_with_next(result, "next" if setup.mixed and setup.has_next else "again")))
	_podium.chose.connect(func(id: StringName) -> void: _finish(_with_next(result, String(id))))
	_ui.add_child(_podium)
	# As in the original: a series goes on into the next one; a co-op level offers the menu, again and the next level.
	# In a mixed room every game ends here and 下一場 is the way on (T-711).
	_podium.offer(&"leave", "選單")
	if setup.mixed and setup.has_next:
		_podium.offer(&"again", "再玩一次")
		_podium.name_continue("下一場")
	elif setup.series == GameSetup.COOP:
		_podium.name_continue("再玩一次")
		if setup.has_next:
			_podium.offer(&"next", "下一場")
	_podium.show_results(title, places, note)


## The result with what the players want next: "again", "next" or "leave".
static func _with_next(result: Dictionary, what: String) -> Dictionary:
	var out: Dictionary = result.duplicate()
	out["next"] = what
	return out


func _finish(result: Dictionary) -> void:
	if _done:
		return
	_done = true
	get_tree().paused = false
	Engine.time_scale = 1.0
	finished.emit(result)


# --- Characters ----------------------------------------------------------------------------------

func _on_node_added(node: Node) -> void:
	if node is SpazBody:
		_skin.call_deferred(node)


## The actor's model and colours: the series' players (people and their bots) by player_look(), anyone else
## (a co-op level's enemies) in turn.
func _skin(body: SpazBody) -> void:
	if not is_instance_valid(body) or not body.is_inside_tree() or body.has_meta(&"game_session_done") \
			or not is_ancestor_of(body):
		return
	body.set_meta(&"game_session_done", true)
	var who: String = String(body.name).get_slice("_", 0)
	var look: Dictionary = player_look(_index_of(who))
	if look.is_empty():
		look = {"model": _bot_model(_next_bot_character), "owner": BOT_OWNER}
		_next_bot_character += 1
	if str(look["model"]).is_empty():
		return
	if not _cast.has(who):
		_cast[who] = look["model"]
	body.set_meta(&"game_session_model", _cast[who])
	body.model = _model(_cast[who])
	ThemeManager.dress(body, str(look["owner"]))
	var now: MatchDirector = director()
	if now != null and now.active_rule().team_mode and now.active_rule().teams() >= 2:
		add_ring(body)


## The look of the series' player number `index` (from 0): {model, owner (ThemeManager), name}; empty when none.
## People wear their profile's character (a guest one by seat); bots take the characters no person wears, in turn.
func player_look(index: int) -> Dictionary:
	var players: Array[Dictionary] = playlist.players if is_instance_valid(playlist) else []
	if index < 0 or index >= players.size():
		return {}
	var seat: int = int(players[index]["seat"])
	if seat > 0:
		var profile: Dictionary = _profile_of(seat)
		return {"model": _person_model(seat), "owner": SaveManager.owner_of(profile["id"]) if not profile.is_empty() else "P%d" % seat,
			"name": profile.get("name", "玩家 %d" % seat)}
	var bot_number: int = 0
	for i: int in index:
		if int(players[i]["seat"]) == 0:
			bot_number += 1
	return {"model": _bot_model(bot_number), "owner": BOT_OWNER, "name": "電腦 %d" % (index + 1)}


## "P2" -> the player with seat 2, "Bot3" -> player 3 when that is a bot; -1 for anyone else.
func _index_of(who: String) -> int:
	var players: Array[Dictionary] = playlist.players if is_instance_valid(playlist) else []
	if who.begins_with("P") and who.trim_prefix("P").is_valid_int():
		for i: int in players.size():
			if int(players[i]["seat"]) == who.trim_prefix("P").to_int():
				return i
	elif who.begins_with("Bot") and who.trim_prefix("Bot").is_valid_int():
		var index: int = who.trim_prefix("Bot").to_int() - 1
		if index >= 0 and index < players.size() and int(players[index]["seat"]) == 0:
			return index
	return -1


func _person_model(seat: int) -> String:
	var characters: Array[CharacterEntry] = ContentCatalog.characters()
	# The lobby's pick (T-706) first, then the profile's.
	var entry: CharacterEntry = ContentCatalog.character(StringName(str(_player_of(seat).get("character", ""))))
	if entry == null:
		entry = ContentCatalog.character(StringName(str(_profile_of(seat).get("character", ""))))
	if entry == null and not characters.is_empty():
		entry = characters[posmod(seat - 1, characters.size())]
	return entry.model_path if entry != null else ""


func _bot_model(number: int) -> String:
	var characters: Array[CharacterEntry] = ContentCatalog.characters()
	var taken: Array[String] = []
	for player: Dictionary in setup.players:
		taken.append(_person_model(int(player.get("seat", 1))))
	var free: Array[CharacterEntry] = characters.filter(func(e: CharacterEntry) -> bool: return not taken.has(e.model_path))
	var pool: Array[CharacterEntry] = free if not free.is_empty() else characters
	return pool[posmod(number, pool.size())].model_path if not pool.is_empty() else ""


func _player_of(seat: int) -> Dictionary:
	for player: Dictionary in setup.players:
		if int(player.get("seat", 0)) == seat:
			return player
	return {}


func _profile_of(seat: int) -> Dictionary:
	for player: Dictionary in setup.players:
		if int(player.get("seat", 0)) == seat:
			return SaveManager.profile(str(player.get("profile", "")))
	return {}


func _model(base: String) -> PackedScene:
	var path: String = ModelQuality.path(base)
	if not _models.has(path):
		_models[path] = load(path) as PackedScene if ResourceLoader.exists(path) else null
	return _models[path]


## Team games: a light in the team's colour on the floor under each character.
static func add_ring(body: SpazBody) -> void:
	var ring: FloorGlow = FloorGlow.create(0.8, body.body_color, 0.65, 0.0)
	ring.name = "TeamRing"
	ring.top_level = true
	ring.add_to_group(RING_GROUP)
	body.add_child(ring)


func _physics_process(_delta: float) -> void:
	follow_rings(get_tree())


static func follow_rings(tree: SceneTree) -> void:
	for node: Node in tree.get_nodes_in_group(RING_GROUP):
		var ring: FloorGlow = node as FloorGlow
		if ring == null or not ring.is_inside_tree():
			continue
		var from: Vector3 = (ring.get_parent() as Node3D).global_position
		var hit: Dictionary = {}
		if from.is_finite():
			hit = ring.get_world_3d().direct_space_state.intersect_ray(
				PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * 4.0, 1))
		ring.visible = not hit.is_empty()
		if not hit.is_empty():
			ring.follow(hit["position"] as Vector3, hit["normal"] as Vector3)
