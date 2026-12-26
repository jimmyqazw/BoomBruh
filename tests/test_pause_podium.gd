extends Node
## T-705: settings applied and kept (volumes, quality, full screen, keys with swaps), the pause menu stopping and
## resuming the game, leaving from it, the podium after a series and after a co-op level, all without leftovers.
##   godot --headless --path . res://tests/test_pause_podium.tscn

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	SaveManager.load_save("user://t705/save.json")
	for item: Dictionary in SaveManager.profiles():
		SaveManager.delete_profile(item["id"])
	GameSettings.reset_keys()
	GameSettings.apply_all()
	_settings()
	_keys()
	await _pause()
	await _podium()
	await _standings()
	await _next_arena()
	await _coop()
	GameSettings.reset_keys()
	InputHub.release_all()
	SaveManager.load_save("user://save.json")
	GameSettings.apply_all()
	print("T-705 PAUSE PODIUM %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _settings() -> void:
	_check(AudioServer.get_bus_index(&"Music") > 0 and AudioServer.get_bus_index(&"SFX") > 0, "music and effects buses exist")
	_check(GameSettings.set_volume(&"music", 0.25), "set the music volume")
	_check(absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index(&"Music")) - linear_to_db(0.25)) < 0.01, "the bus follows at once")
	GameSettings.set_volume(&"sfx", 0.0)
	_check(AudioServer.is_bus_mute(AudioServer.get_bus_index(&"SFX")), "zero mutes")
	_check(not GameSettings.set_volume(&"sfx", NAN) and not GameSettings.set_volume(&"nope", 0.5), "NaN and unknown sliders refused")
	GameSettings.set_volume(&"master", 7.0)
	_check(GameSettings.volume(&"master") == 1.0, "volumes clamp to 1")
	GameSettings.set_quality(2)
	_check(ModelQuality.level == ModelQuality.Level.HIGH, "quality high")
	GameSettings.set_quality(-4)
	_check(ModelQuality.level == ModelQuality.Level.LOW, "a bad quality clamps")
	GameSettings.set_quality(1)
	SaveManager.load_save("user://t705/save.json")
	ModelQuality.level = ModelQuality.Level.LOW
	GameSettings.apply_all()
	_check(ModelQuality.level == ModelQuality.Level.MEDIUM and is_equal_approx(GameSettings.volume(&"music"), 0.25), "settings come back after loading (%d, %.3f)" % [ModelQuality.level, GameSettings.volume(&"music")])
	_check(not GameSettings.show_latency(), "the delay is hidden until asked for")
	var panel: PauseSettings = (load("res://scenes/ui/pause_settings.tscn") as PackedScene).instantiate() as PauseSettings
	panel.in_game = false
	add_child(panel)
	panel._latency.button_pressed = true
	SaveManager.load_save("user://t705/save.json")
	_check(GameSettings.show_latency(), "the switch shows the delay and is kept")
	panel._share.button_pressed = true
	var shares: bool = GameSettings.share_data()
	panel._share.button_pressed = false
	_check(shares and not GameSettings.share_data(), "sharing the numbers is a switch too")
	var label: LatencyLabel = LatencyLabel.new()
	add_child(label)
	label.show_line(0.0)
	_check(not label.visible, "nothing to show without a server")
	label.show_line(0.0482)
	_check(label.visible and label.text == "延遲 48 ms", "the delay in words (%s)" % label.text)
	panel._latency.button_pressed = false
	label.show_line(0.05)
	_check(not label.visible, "switched off it goes at once")
	panel._loss.button_pressed = true
	SaveManager.load_save("user://t705/save.json")
	label._next = 0.0
	label.show_line(0.05, func() -> float: return 0.024)
	_check(GameSettings.show_loss() and label.visible and label.text == "丟包率 2.4%", "only the packets lost (%s)" % label.text)
	panel._latency.button_pressed = true
	label._next = 0.0
	label.show_line(0.05, func() -> float: return 0.12)
	_check(label.text == "延遲 50 ms　丟包率 12%", "both side by side (%s)" % label.text)
	panel._latency.button_pressed = false
	panel._loss.button_pressed = false
	panel.queue_free()
	label.queue_free()
	GameSettings.set_quality(0)
	GameSettings.set_volume(&"sfx", 1.0)
	GameSettings.set_volume(&"music", 1.0)


func _keys() -> void:
	InputHub.assign(1, &"kb:keyboard_main")
	_check(GameSettings.rebind(&"keyboard_main", &"jump", _key(KEY_B)), "jump moves to B")
	_check(_pressed(KEY_B, &"p1_jump") and not _pressed(KEY_K, &"p1_jump"), "B jumps at once, K no longer")
	_check(GameSettings.rebind(&"keyboard_main", &"bomb", _key(KEY_J)), "bomb takes punch's J")
	var punch: Array = InputHub.layout(&"keyboard_main").bindings[&"punch"]
	_check(punch.size() == 1 and GameSettings.encode(punch[0]) == {"key": KEY_I}, "punch gets bomb's old I (swap) (%s)" % [punch.map(GameSettings.encode)])
	_check(not GameSettings.rebind(&"keyboard_main", &"jump", _button(0)) and not GameSettings.rebind(&"gamepad", &"jump", _key(KEY_Q)), "keys for keyboards, buttons for pads")
	_check(not GameSettings.rebind(&"touch", &"jump", _key(KEY_Q)) and not GameSettings.rebind(&"keyboard_main", &"fly", _key(KEY_Q)), "touch and unknown actions refused")
	_check(GameSettings.rebind(&"gamepad", &"bomb", _button(JOY_BUTTON_RIGHT_SHOULDER)), "a pad button rebinds")
	InputHub.clear_custom_layouts()
	GameSettings.apply_all()
	_check(GameSettings.encode(InputHub.layout(&"keyboard_main").bindings[&"jump"][0]) == {"key": KEY_B}, "changed keys come back from the save")
	var panel: PauseSettings = (load("res://scenes/ui/pause_settings.tscn") as PackedScene).instantiate() as PauseSettings
	panel.in_game = false
	add_child(panel)
	panel.show_page(&"keys")
	panel.wait_for_key(&"grab")
	Input.parse_input_event(_key(KEY_G))
	Input.flush_buffered_events()
	_check(GameSettings.encode(InputHub.layout(&"keyboard_main").bindings[&"grab"][0]) == {"key": KEY_G}, "the keys page takes the next key press")
	GameSettings.reset_keys()
	_check(GameSettings.encode(InputHub.layout(&"keyboard_main").bindings[&"jump"][0]) == {"key": KEY_K}, "reset brings the shipped keys back")
	var closed: Array = []
	panel.closed.connect(func() -> void: closed.append(true))
	panel.back()
	panel.back()
	_check(closed.size() == 1, "back from keys to settings, then closed")
	panel.queue_free()
	InputHub.release(1)
	_check(GameSettings.decode({"key": -3}) == null and GameSettings.decode("junk") == null and GameSettings.decode({"axis": 99, "sign": NAN}) != null, "bad saved keys are dropped or clamped")


func _session(kind: StringName, bots: int) -> GameSession:
	var setup: GameSetup = GameSetup.new()
	var all: Array[Dictionary] = GameSetup.choices(kind)
	setup.use(all[1] if all.size() > 1 and kind != GameSetup.COOP else all[0])
	setup.players = [{"seat": 1, "device": &"kb:keyboard_main", "profile": ""}]
	setup.bots = bots
	var session: GameSession = GameSession.create(setup)
	add_child(session)
	return session


func _pause() -> void:
	var session: GameSession = _session(GameSetup.FFA, 1)
	await _until(func() -> bool: return session.director() != null and session.director().state == MatchDirector.State.PLAYING, 15.0)
	var cancel: InputEventAction = InputEventAction.new()
	cancel.action = &"ui_cancel"
	cancel.pressed = true
	Input.parse_input_event(cancel)
	Input.flush_buffered_events()
	await get_tree().process_frame
	_check(session.is_paused() and get_tree().paused, "Esc pauses the game")
	var clock: float = session.director().time_left()
	for i: int in 10:
		await get_tree().process_frame
	_check(is_equal_approx(session.director().time_left(), clock), "the clock stands still while paused")
	session._pause.show_page(&"settings")
	session._pause.back()
	_check(session._pause.page() == &"pause", "settings goes back to the pause page")
	session._pause.back()
	await get_tree().process_frame
	_check(not session.is_paused() and not get_tree().paused, "back again resumes")
	GameSettings.set_quality(2)
	await get_tree().process_frame
	var body: SpazBody = session.find_children("*", "SpazBody", true, false)[0] as SpazBody
	_check(body.model != null and body.model.resource_path.contains("_high"), "a new quality shows on the characters at once (%s)" % [body.model.resource_path if body.model else "none"])
	GameSettings.set_quality(0)
	var ended: Array = []
	session.finished.connect(func(r: Dictionary) -> void: ended.append(r))
	session.pause()
	session._pause.leave_requested.emit()
	await get_tree().process_frame
	_check(ended.size() == 1 and ended[0].is_empty() and not get_tree().paused, "leave from the pause menu ends the session")
	session.queue_free()
	await get_tree().process_frame


func _podium() -> void:
	var session: GameSession = _session(GameSetup.FFA, 3)
	await _until(func() -> bool: return session.director() != null, 15.0)
	var result: Dictionary = {"winner": 2, "totals": {1: 10, 2: 24, 3: 5, 4: 17}, "players": [
		{"id": 1, "team": 1, "score": 9, "kills": 9, "deaths": 4, "suicides": 1},
		{"id": 2, "team": 2, "score": 20, "kills": 20, "deaths": 2, "suicides": 0},
		{"id": 3, "team": 3, "score": 4, "kills": 4, "deaths": 8, "suicides": 2},
		{"id": 4, "team": 4, "score": 15, "kills": 15, "deaths": 5, "suicides": 0}],
		"awards": [{"award": AwardCalc.MOST_KILLS, "id": 2, "value": 20}]}
	session.playlist.series_finished.emit(result)
	await get_tree().process_frame
	await get_tree().process_frame
	var podium: PodiumResults = session.podium()
	_check(podium != null and podium.listed() == 4, "everyone is listed")
	var said: Array = podium._rows.get_children().map(func(row: Node) -> String:
		return "%s %s %s" % [(row.find_child("Place", true, false).get_child(0) as Label).text, (row.find_child("Name", true, false) as Label).text,
			(row.find_child("Points", true, false) as Label).text]) if podium != null else []
	_check(podium != null and podium._title.text == "電腦 2 獲勝！" and said == ["1 電腦 2 24 分", "2 電腦 4 17 分", "3 玩家 1 10 分", "4 電腦 3 5 分"], "from first to last with their points (%s)" % str(said))
	result["totals"][3] = 10
	var tied: Array = session._ranking(result["players"], result["totals"], 2).map(func(p: Dictionary) -> int: return p["place"])
	result["totals"][3] = 5
	_check(tied == [1, 2, 3, 3], "equal points share a place (%s)" % str(tied))
	_check(session._ranking([], {}, 0).is_empty(), "nobody: an empty list")
	_check(not is_instance_valid(session.playlist.director), "the games stop behind the podium")
	var ended: Array = []
	session.finished.connect(func(r: Dictionary) -> void: ended.append(r))
	podium.continued.emit()
	var expected: Dictionary = result.duplicate()
	expected["next"] = "again"                               # T-709: 繼續 goes on into the next series
	_check(ended.size() == 1 and ended[0] == expected, "continue ends the session with the result, asking for the next series")
	session.queue_free()
	await get_tree().process_frame


## T-718: between the games of a series everyone's place so far, and on with the button.
func _standings() -> void:
	var setup: GameSetup = GameSetup.new()
	setup.series = GameSetup.TEAMS
	setup.games.assign([{"mode": "res://config/modes/team_deathmatch.tres", "arena": "shroom", "team_mode": true, "rule": {}}])
	setup.length = 3
	setup.bots = 1
	setup.looks = [2, 1] as Array[int]
	setup.bot_sides = [2] as Array[int]
	setup.players = [{"seat": 1, "device": &"", "profile": "", "team": 1}]
	var session: GameSession = GameSession.create(setup)
	add_child(session)
	for number: int in [1, 2]:
		await _until(func() -> bool: return session.director() != null and session.director().state == MatchDirector.State.PLAYING, 15.0)
		if number == 1:
			for i: int in 2:
				EventBus.publish_entity_hit(session.director().teams.members[1].actor(), 1.0, 0.0, session.director().teams.members[0].actor(), &"punch")
			(session.director().teams.members[1].actor().get_node(^"Health") as HealthComponent).kill()
		session.director().add_score(1, 999)
		session.director().request_end()
		await _until(func() -> bool: return session.podium() != null, 15.0)
		var shown: PodiumResults = session.podium()
		if shown == null:
			_check(false, "game %d ends with everyone's place" % number)
			break
		if number == 1:
			var line: String = (shown._rows.get_child(0).find_child("Points", true, false) as Label).text
			_check(shown.listed() == 2 and shown._title.text == "第 1 場　紅隊 獲勝" and shown._note.text.contains("2 場") and line == "1 勝・1 擊倒", "after a game: the winner, the target and all places (%s / %s / %s)" % [shown._title.text, shown._note.text, line])
			_check(is_instance_valid(session.playlist) and session.playlist.game_number == 1, "it waits for the button")
			shown.continued.emit()
			_check(session.podium() == null and session.hud.visible, "下一場 goes on")
		else:
			_check(shown._title.text == "紅隊 獲勝！" and session.playlist.game_number == 2, "two wins of three end the series (%s)" % shown._title.text)
	session.queue_free()
	await get_tree().process_frame


## The next game of a series on another arena: the camera frames the new one at once, not the one just taken away.
func _next_arena() -> void:
	var setup: GameSetup = GameSetup.new()
	setup.use(GameSetup.choices(GameSetup.FFA)[0])
	setup.shuffle = false
	setup.players = [{"seat": 1, "device": &"", "profile": ""}]
	var session: GameSession = GameSession.create(setup)
	add_child(session)
	await _until(func() -> bool: return session.director() != null, 15.0)
	var before: Node3D = session.arena
	var seen: Array = []
	session.playlist.game_started.connect(func(_n: int, _r: GameModeRule, _a: StringName) -> void: seen.append(session.camera.arena))
	session.playlist.next_game()
	await _until(func() -> bool: return not seen.is_empty(), 15.0)
	_check(seen.size() == 1 and session.arena != before and seen[0] == session.arena, "the camera has the new arena when the next game starts")
	session.queue_free()
	await get_tree().process_frame


func _coop() -> void:
	var session: GameSession = _session(GameSetup.COOP, 3)
	session.playlist.scores_path = ""                          # not into the player's own records
	await _until(func() -> bool: return session.director() != null, 15.0)
	_check(session.playlist.players.size() == 1, "co-op adds no bots of ours")
	# A real end of the level, through the playlist's own result (its co-op rating is a Dictionary).
	session.director().request_end()
	await _until(func() -> bool: return session.podium() != null, 10.0)
	var podium: PodiumResults = session.podium()
	_check(podium != null and podium._title.text in ["過關！", "失敗"] and podium._note.text.begins_with("評價："), "the level's result and stars show (%s / %s)" % [podium._title.text if podium else "", podium._note.text if podium else ""])
	_check(podium != null and podium.listed() == 1, "the player alone in the list")
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	session.leave()
	session.queue_free()
	for i: int in 3:
		await get_tree().process_frame
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) <= orphans, "nothing left behind")


func _pressed(code: Key, action: StringName) -> bool:
	Input.parse_input_event(_key(code))
	Input.flush_buffered_events()
	var on: bool = Input.is_action_pressed(action)
	var up: InputEventKey = _key(code)
	up.pressed = false
	Input.parse_input_event(up)
	Input.flush_buffered_events()
	return on


func _key(code: Key) -> InputEventKey:
	var event: InputEventKey = InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = true
	return event


func _button(index: JoyButton) -> InputEventJoypadButton:
	var event: InputEventJoypadButton = InputEventJoypadButton.new()
	event.button_index = index
	event.pressed = true
	return event


func _until(done: Callable, seconds: float) -> void:
	var limit: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < limit:
		await get_tree().physics_frame


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL ", what)
