extends Node
## T-703: the front end. Choices come from the catalog, arena_modes.json and the playlists, sorted by the rules they
## build; the mode screen and lobby work with keys alone; the menu runs a real game and comes back; nothing lingers.
##   godot --headless --path . res://tests/test_menu.tscn

const MENU: PackedScene = preload("res://scenes/ui/main_menu.tscn")

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	SaveManager.load_save("user://t703/save.json")
	for item: Dictionary in SaveManager.profiles():
		SaveManager.delete_profile(item["id"])
	# The last run's lists and lengths would change where this one starts.
	SaveManager.set_setting(RoomCreate.PICKS_KEY, {})
	for key: String in ["series_teams", "series_ffa", RoomCreate.BOTS_KEY] as Array[String]:
		SaveManager.set_setting(key, {"series_teams": 7, "series_ffa": 24}.get(key, 3))
	var bear: String = SaveManager.create_profile("小熊", &"teddy_bear")
	SaveManager.create_profile("企鵝", &"chubby_penguin")
	_choices()
	await _room_create()
	await _lobby(bear)
	await _flow()
	InputHub.release_all()
	SaveManager.load_save("user://save.json")
	print("T-703 MENU %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _choices() -> void:
	var seen: Dictionary[String, bool] = {}
	for kind: StringName in GameSetup.KINDS:
		var all: Array[Dictionary] = GameSetup.choices(kind)
		_check(not all.is_empty(), "%s has games" % kind)
		var right_kind: bool = true
		for choice: Dictionary in all:
			for game: Dictionary in choice["games"]:
				right_kind = right_kind and GameSetup.kind_of(game) == kind
				seen[str(game["arena"])] = true
		_check(right_kind, "every %s choice builds a %s rule" % [kind, kind])
	var arenas: Array = ContentCatalog.arenas().map(func(e: ArenaEntry) -> String: return String(e.arena_id))
	_check(arenas.all(func(id: String) -> bool: return seen.has(id)), "every arena in the catalog can be played")
	var coop: Array = GameSetup.choices(GameSetup.COOP).map(func(c: Dictionary) -> String: return c["title"])
	_check(coop.has("生存") and coop.all(func(t: String) -> bool: return t == "生存"), "co-op is survival (%s)" % ", ".join(coop))
	for mode: Dictionary in GameSetup.all_modes():
		if not str(mode["solo_goal"]).is_empty():
			_check((mode["games"] as Array).all(func(g: Dictionary) -> bool: return g.has("solo") and GameSetup.kind_of(g) == GameSetup.TEAMS \
				and GameSetup.kind_of(g["solo"]) == GameSetup.FFA), "%s has both versions on each of its arenas" % mode["title"])
	var teams: Array[Dictionary] = GameSetup.choices(GameSetup.TEAMS)
	_check(teams[0]["title"] == "團隊輪替" and (teams[0]["games"] as Array).size() > 1 and teams[0]["shuffle"], "the team rotation comes first, shuffled")
	_check(ContentCatalog.arenas().all(func(e: ArenaEntry) -> bool: return e.preview != null), "every arena has a picture")
	var setup: GameSetup = GameSetup.new()
	setup.use(teams[1])
	_check(not setup.is_valid() and setup.bots == GameSetup.DEFAULT_BOTS[GameSetup.TEAMS], "a setup needs players; bots default by kind")
	_check(GameSetup.kind_of({"mode": "res://nope.tres"}) == &"", "a missing mode is no kind")


## The window that opens a room: arenas left, every mode right, no kind to choose (T-711).
func _room_create() -> void:
	var screen: RoomCreate = RoomCreate.new()
	add_child(screen)
	await get_tree().process_frame
	var titles: Array[String] = screen.mode_titles()
	_check(["死鬥", "淘汰賽", "護旗戰", "賽跑", "流星雨", "搶旗", "冰球", "炸彈橄欖球", "生存"].all(func(t: String) -> bool: return titles.has(t)) \
		and titles.all(func(t: String) -> bool: return titles.count(t) == 1), "the right side lists every mode once (%s)" % ", ".join(titles))
	_check(titles.all(func(t: String) -> bool: return not (t.contains("團隊") or t.contains("個人") or t.contains("猛攻") or t.contains("守門"))), "no team or solo names, no onslaught or runaround")
	for grid: GridContainer in [screen._arena_grid, screen._mode_grid]:
		_check(grid.size.y <= (grid.get_parent() as Control).size.y, "everything is seen without scrolling")
	_check(screen.find_children("*", "Button", true, false).all(func(b: Button) -> bool: return b.text not in ["合作", "團隊", "混戰"]), "no kind buttons")
	_check(screen._arena_grid.get_child_count() == ContentCatalog.arenas().size() and screen._mode_grid.get_child_count() == titles.size(), "the left side shows every arena")
	_check(screen._arena_grid.get_global_rect().position.x < screen._mode_grid.get_global_rect().position.x, "arenas left, modes right")
	var frame: Rect2 = screen.get_global_rect()
	_check(screen.get_child_count() > 0 and (screen.get_child(0) as Control).get_combined_minimum_size().x <= frame.size.x \
		and frame.encloses(screen._go.get_global_rect()), "the whole window fits the screen")
	_check(screen.ticked_modes().size() == titles.size() - 1 and not screen.ticked_modes().has("生存") and screen.ticked_arenas().size() == screen.arena_ids().size() \
		and not screen._go.disabled, "everything but survival starts ticked")
	_check(screen.kind(false) == "teams" and screen.kind(true) == "mixed", "several: a team series; alone: flags still need teams, so game by game")
	screen.change_length(GameSetup.TEAMS, -1)
	_check(int(screen.rules()["length"]) == 5 and int(screen.rules()["points"]) == 24, "teams: best of odd numbers; alone 24 points")
	screen.change_length(GameSetup.TEAMS, -99)
	_check(int(screen.rules()["length"]) == 1, "at least one")
	screen.tick_all_modes()
	_check(screen.ticked_modes().size() == titles.size() and screen.kind(false) == "mixed" and not screen._length_rows[GameSetup.TEAMS].visible \
		and screen._bots_row.visible and screen._info.text.contains("最多 4 人"), "everything ticked is a mixed room of four")
	screen.tick_all_modes()
	_check(screen.ticked_modes().is_empty() and screen._go.disabled and screen.kind(true).is_empty(), "no mode: no room")
	screen.confirm()
	(screen._mode_grid.get_child(titles.find("流星雨")) as Button).pressed.emit()
	screen.set_mode("死鬥", true)
	screen.tick_all_arenas()
	_check(screen.ticked_arenas().is_empty() and screen._go.disabled, "no arena: no room")
	screen.set_arena(&"rampage", true)
	var plan: Array = screen.games().map(func(g: Dictionary) -> String: return str(g["mode"]).get_file() + "@" + str(g["arena"]))
	_check(plan.size() == 2 and plan.has("meteor.tres@rampage") and plan.has("team_deathmatch.tres@rampage"), "one arena, two modes: both games there (%s)" % ", ".join(plan))
	screen.set_arena(&"crag", true)
	_check(screen.games().size() == 3, "meteor is not played where it does not exist")
	screen.set_arena(&"nowhere", true)
	_check(not screen.ticked_arenas().has(&"nowhere"), "an arena not on show cannot be ticked")
	screen.set_mode("死鬥", false)
	screen.set_arena(&"rampage", false)
	_check(screen.games().is_empty() and screen._go.disabled and screen._info.text.contains("沒有這些模式"), "ticks that do not meet say so")
	screen.set_arena(&"rampage", true)
	screen.set_mode("死鬥", true)
	_check(screen.kind(true) == "ffa" and screen.kind(false) == "teams" and screen._length_rows.values().all(func(l: HBoxContainer) -> bool: return l.visible), "both lengths can be set")
	var got: Array = []
	screen.confirmed.connect(func(rules: Dictionary) -> void: got.append(rules))
	screen._epic.button_pressed = true
	screen.confirm()
	_check(got.size() == 1 and got[0]["epic"] == true and (got[0]["games"] as Array).size() == 3 and int(got[0]["bots"]) == 3, "創建房間 sends the room's rules")
	screen.tick_all_modes()
	screen.load_picks()
	_check(screen.ticked_modes().size() == 2 and screen.ticked_arenas().size() == 2, "the last ticks are kept")
	for title: String in titles:
		screen.set_mode(title, title == "生存")
	for id: StringName in screen.arena_ids():
		screen.set_arena(id, true)
	_check(screen.kind(true) == "coop" and screen.kind(false) == "coop" and not screen._bots_row.visible, "only survival: a co-op room, without bots")
	for bad: Variant in [{"modes": ["沒有"], "arenas": ["rampage"]}, {"modes": 3, "arenas": "x"}, {}, 5, null]:
		_check(GameSetup.from_picks(bad).is_empty(), "%s makes no games" % str(bad))
	screen.queue_free()
	await get_tree().process_frame


func _rules(kind: StringName, bots: int) -> Dictionary:
	return {"kind": String(kind), "title": "測試", "games": GameSetup.modes(kind)[0]["games"], "bots": bots}


func _lobby(bear: String) -> void:
	var service: RoomService = RoomService.new()
	add_child(service)
	var lobby: JoinLobby = JoinLobby.create(service)
	add_child(lobby)
	var room: PartyRoom = service.room
	var members: Dictionary[int, Dictionary] = room.members
	service.send({"do": "rules", "rules": _rules(GameSetup.TEAMS, 3)})
	await get_tree().process_frame
	_check(lobby.tips().size() == 1, "with nobody here the only tip is how to join")
	_key(KEY_W)
	_check(members.has(1) and InputHub.device_of(1) == &"kb:keyboard_main", "W joins seat 1 with the main keyboard")
	_key(KEY_KP_8)
	_check(members.has(2) and service.local[2] == &"kb:keyboard_numpad", "numpad joins seat 2")
	_check(service.join(&"kb:keyboard_main") == 0, "a device joins once")
	var penguin: String = str(members[2]["profile"])
	_check(members[1]["profile"] == bear and not penguin.is_empty() and penguin != bear, "joining takes the first free profile")
	_key(KEY_S)
	_check(members[1]["profile"] == "", "down passes over the profile in use, to guest")
	_key(KEY_KP_5)
	_key(KEY_KP_5)
	_check(members[2]["profile"] == bear, "the freed profile can be taken (%s)" % members[2]["profile"])
	_key(KEY_W)
	_check(members[1]["profile"] == penguin, "up goes round the other way, past the taken one")
	var first: String = members[1]["character"]
	_key(KEY_I)
	var second: String = members[1]["character"]
	_check(second != first and str(SaveManager.profile(penguin).get("character", "")) == second, "bomb changes the character and the profile keeps it (%s -> %s)" % [first, second])
	_key(KEY_A)
	_key(KEY_KP_4)
	_check(members[1]["team"] == 1 and members[2]["team"] == 1, "left puts both people on blue")
	_key(KEY_D)
	_check(members[1]["team"] == 2, "right moves 1P to red")
	_check(Array(GameSetup.bot_teams([{"team": 1}, {"team": 1}, {"team": 2}] as Array[Dictionary], 3)) == [2, 1, 2], "bots balance the teams")
	_key(KEY_J)
	_key(KEY_A)
	_key(KEY_S)
	_check(bool(members[1]["ready"]) and members[1]["team"] == 2 and members[1]["profile"] == penguin and room.phase == PartyRoom.Phase.LOBBY, "punch is ready: nothing changes any more, and it waits for 2P")
	_key(KEY_I)
	_check(not bool(members[1]["ready"]) and members[1]["character"] == second, "any button takes ready back")
	_key(KEY_SPACE)
	lobby.toggle_ready(2)
	_check(room.phase == PartyRoom.Phase.PLAY, "jump and a tap ready both: it starts")
	var setup: GameSetup = GameSetup.from_room(room)
	_check(setup.players.size() == 2 and int(setup.players[0]["team"]) == 2 and setup.bots == 3, "with each person's team and the bots")
	_check(service.join(&"touch") == 0, "nobody joins a running game")
	service.leave_all()
	_check(members.is_empty() and InputHub.seats().is_empty() and room.phase == PartyRoom.Phase.LOBBY, "leave_all empties the room and frees the seats")
	service.send({"do": "rules", "rules": _rules(GameSetup.COOP, 5)})
	for i: int in 6:
		service.join(StringName("pad:%d" % i))
	_check(members.size() == PartyRoom.MAX_COOP and InputHub.seats().size() == PartyRoom.MAX_COOP and service.bot_count() == 0, "co-op takes four people and no bots (%d)" % members.size())
	service.leave_all()
	_check(lobby._touch_join.visible == DisplayServer.is_touchscreen_available(), "touch join shows only with a touch screen")
	# A stick counts once per push, and again after it came back to the middle.
	var stick: SeatInput = SeatInput.new()
	var pushes: int = 0
	for value: float in [0.7, 0.9, 1.0, 0.4, 0.8, 0.1, 0.0, 0.8, -0.9]:
		var motion: InputEventJoypadMotion = InputEventJoypadMotion.new()
		motion.device = 6
		motion.axis = JOY_AXIS_LEFT_X
		motion.axis_value = value
		pushes += 0 if stick.read(motion).is_empty() else 1
	_check(pushes == 3, "a stick steps once per push (%d)" % pushes)
	lobby.queue_free()
	service.queue_free()
	await get_tree().process_frame


func _playing(menu: MainMenu) -> bool:
	await _until(func() -> bool: return is_instance_valid(menu.session) and menu.session.director() != null \
		and menu.session.director().state == MatchDirector.State.PLAYING, 20.0)
	return is_instance_valid(menu.session) and menu.session.director() != null


func _cancel() -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = &"ui_cancel"
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()


## With keys: title → room or code → the window → the room → real games → on into the next series and level → out.
func _flow() -> void:
	var menu: MainMenu = MENU.instantiate() as MainMenu
	add_child(menu)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(menu.current() == &"title" and get_viewport().gui_get_focus_owner() == menu._title_first, "the title has the focus on 開始遊戲")
	_check(menu.find_children("*", "SpazBody", true, false).is_empty() and menu._back.arena_id != &"", "no characters on it, an arena behind")
	for entry: ArenaEntry in ContentCatalog.arenas():
		_check(menu._back.show_arena(entry.arena_id), "%s can stand behind the menu" % entry.arena_id)
		await get_tree().process_frame
	_key(KEY_ENTER)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(menu.current() == &"entry" and get_viewport().gui_get_focus_owner() == menu._entry._create, "Enter shows 創建房間 and 加入房間")
	var entry_screen: RoomEntry = menu._entry
	_check(entry_screen._code.get_global_rect().position.y > entry_screen._join.get_global_rect().position.y, "the code field is under 加入房間")
	entry_screen._join.pressed.emit()
	_check(get_viewport().gui_get_focus_owner() == entry_screen._code and not entry_screen._note.text.is_empty(), "without a code it asks for one")
	entry_screen._code.text = "ab1"
	entry_screen.submit()
	_check(entry_screen._note.text.contains("6 個"), "a code of a wrong shape is told so")
	entry_screen._code.text = "abc-234"
	entry_screen._code.text_submitted.emit(entry_screen._code.text)
	_check(entry_screen._note.text.contains("還沒開放") and menu.current() == &"entry", "a good one: no server yet, said plainly")
	_cancel()
	await get_tree().process_frame
	if menu.current() == &"entry":
		_cancel()                                             # the first Esc may only leave the field
	_check(menu.current() == &"title", "Esc goes back to the title")
	menu.show_screen(&"entry")
	entry_screen._create.pressed.emit()
	_check(menu.current() == &"create", "創建房間 opens the window")
	var window: RoomCreate = menu._create
	for title: String in window.mode_titles():
		window.set_mode(title, title == "死鬥")
	for id: StringName in window.arena_ids():
		window.set_arena(id, id == &"shroom")
	for i: int in 30:
		window.change_length(GameSetup.FFA, -1)
	var orphans: int = -1
	for round_number: int in 3:
		window._epic.button_pressed = round_number == 1
		window.confirm()
		var room: PartyRoom = menu.service.room
		_check(menu.current() == &"lobby" and room.members.is_empty() and PartyRoom.clean_code(room.code) == room.code and menu._lobby._title.text.contains(room.code), "the room opens with its code (%s)" % room.code)
		_key(KEY_A)
		_key(KEY_I)
		var picked: CharacterEntry = ContentCatalog.character(StringName(str(room.members[1]["character"])))
		_key(KEY_J)
		var playing: bool = await _playing(menu)
		_check(playing and menu._back.arena_id == &"", "ready starts a real game, the arena behind the menu gone (%d)" % round_number)
		if playing:
			_check(str(menu.session.player_look(0).get("model", "")) == picked.model_path, "the picked character plays (%s)" % picked.character_id)
			_check(menu.session.hud.tags().size() >= 2 and menu.session.playlist.ffa_series_points == 1, "with the HUD, and the series as long as chosen")
			_check(menu.session.setup.series == GameSetup.FFA and not menu.session.director().rule.team_mode, "one person: everyone for themselves")
			if round_number == 1:
				_check(Engine.time_scale < 0.5, "Epic plays slowly (%.2f)" % Engine.time_scale)
			if round_number == 2:
				await _next_series(menu)
		_cancel()
		await get_tree().process_frame
		_check(is_instance_valid(menu.session) and menu.session.is_paused(), "Esc pauses the game (T-705)")
		if is_instance_valid(menu.session) and menu.session.is_paused():
			menu.session._pause.leave_requested.emit()
		for i: int in 3:
			await get_tree().process_frame
		_check(not is_instance_valid(menu.session) and menu.current() == &"lobby" and is_equal_approx(Engine.time_scale, 1.0) and not get_tree().paused, "leaving goes back to the room")
		_check(room.members.has(1) and not bool(room.members[1]["ready"]) and menu._back.arena_id != &"", "1P still in it, not ready")
		_cancel()
		_check(menu.current() == &"create" and InputHub.seats().is_empty() and room.members.is_empty(), "out of the room: the seats are free")
		if round_number == 0:
			orphans = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	await _survival(menu)
	_cancel()
	await _one_or_many(menu)
	var left: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - orphans
	_check(left <= 0, "no orphan nodes after more games (%d)" % left)
	menu.queue_free()
	await get_tree().process_frame


## A game that ends for real (the winning score reached) ends this one-point series; 繼續 starts the next.
func _next_series(menu: MainMenu) -> void:
	var before: GameSession = menu.session
	var director: MatchDirector = before.director()
	director.add_score(director.scores().keys()[0], 999)
	await _until(func() -> bool: return is_instance_valid(menu.session) and menu.session.podium() != null, 20.0)
	_check(before.podium() != null, "the series ends on the podium")
	if before.podium() == null:
		return
	before.podium().continued.emit()
	for i: int in 3:
		await get_tree().process_frame
	var again: bool = await _playing(menu)
	_check(again and menu.session != before and menu.service.room.members.has(1) and menu.service.room.round_number > 1, "繼續 goes on into the next series with 1P still in")


## The same room: with a second person the same game is played in teams; alone again, for oneself. 搶旗 beside it needs
## teams even for one, so alone the games come one by one, each to its own podium.
func _one_or_many(menu: MainMenu) -> void:
	var window: RoomCreate = menu._create
	for title: String in window.mode_titles():
		window.set_mode(title, title in ["死鬥", "搶旗"])
	for id: StringName in window.arena_ids():
		window.set_arena(id, id == &"rampage")
	window.confirm()
	var room: PartyRoom = menu.service.room
	_key(KEY_A)
	_check(room.kind() == "mixed" and room.limit() == 8 and menu._lobby._next.text.contains("個人賽"), "one person: said to be for oneself")
	_check(not menu._lobby._teams(), "and no teams to pick")
	_key(KEY_KP_4)
	_check(room.members.size() == 2 and room.kind() == "teams" and menu._lobby._teams() and menu._lobby._next.text.contains("・團隊賽"), "a second one: teams")
	_key(KEY_J)
	_key(KEY_KP_1)
	var many: bool = await _playing(menu)
	_check(many and menu.session.setup.series == GameSetup.TEAMS and menu.session.setup.games.size() == 2 and menu.session.director().rule.team_mode, "several people play in teams, as a series")
	if many:
		menu.session.leave()
		for i: int in 3:
			await get_tree().process_frame
	menu.service.leave(2)
	_key(KEY_J)
	var seen: Array[StringName] = []
	for i: int in 3:
		var playing: bool = await _playing(menu)
		_check(playing and menu.session.setup.mixed and menu.session.setup.games.size() == 1, "alone, game %d plays" % (i + 1))
		if not playing:
			return
		seen.append(menu.session.setup.series)
		_check(menu.session.director().rule.team_mode == (menu.session.setup.series == GameSetup.TEAMS), "by the right rule")
		if i == 2:
			break
		var session: GameSession = menu.session
		session.director().add_score(session.director().scores().keys()[0], 999)
		session.director().request_end()                      # flags only look at the score when one is brought home
		await _until(func() -> bool: return is_instance_valid(session) and session.podium() != null, 20.0)
		_check(session.podium() != null, "it ends on its own podium")
		if session.podium() == null:
			return
		session.podium().continued.emit()
		for k: int in 3:
			await get_tree().process_frame
	_check(seen.has(GameSetup.TEAMS) and seen.has(GameSetup.FFA), "both came in turn (%s)" % str(seen))
	menu.session.leave()
	for i: int in 3:
		await get_tree().process_frame


func _survival(menu: MainMenu) -> void:
	var window: RoomCreate = menu._create
	for id: StringName in window.arena_ids():
		window.set_arena(id, true)
	for title: String in window.mode_titles():
		window.set_mode(title, title == "生存")
	window.confirm()
	var levels: Array = menu.service.room.games()
	_check(levels.size() == 2, "survival on its two arenas, one after another (%d)" % levels.size())
	_key(KEY_A)
	_key(KEY_J)
	for i: int in levels.size():
		var playing: bool = await _playing(menu)
		_check(playing and menu.session.setup.games.size() == 1 and menu.session.setup.games[0]["arena"] == levels[i]["arena"] \
			and menu.session.setup.has_next == (i < levels.size() - 1), "survival %d plays, the next offered except after the last" % (i + 1))
		if not playing:
			return
		if i < levels.size() - 1:
			menu.session._finish(GameSession._with_next({}, "next"))
			for k: int in 3:
				await get_tree().process_frame
	menu.session.leave()
	for i: int in 3:
		await get_tree().process_frame
	_check(menu.current() == &"lobby" and menu.service.room.at == 0, "leaving goes back to the room, from its first game")


func _key(code: Key) -> void:
	for down: bool in [true, false]:
		var event: InputEventKey = InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = down
		Input.parse_input_event(event)
	Input.flush_buffered_events()


func _until(done: Callable, seconds: float) -> void:
	var limit: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < limit:
		await get_tree().physics_frame


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL ", what)
