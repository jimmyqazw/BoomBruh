extends Node
## T-723: the real menus with a real server and another player's program: open a room on the server, be joined, play,
## be told who left, then join someone else's room by its code, play to the end and come back.
##   godot [--headless] --path . res://tests/test_online_menu.tscn [-- --part=host|guest --arena=<id> --shots=<folder>]
## The two parts can run at the same time.

var _part: String = NetProtocol.argument("part")
var PORT: int = NetProtocol.argument("test-port", "43393" if _part == "guest" else "43392").to_int()

var _checks: int = 0
var _failures: int = 0
var _folder: String = ProjectSettings.globalize_path("user://online_menu_test%s/" % (NetProtocol.argument("part") + NetProtocol.argument("arena")))
var _menu: MainMenu
var _running: Array[int] = []


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(_folder)
	for file: String in DirAccess.get_files_at(_folder):
		DirAccess.remove_absolute(_folder + file)
	SaveManager.load_save("user://online_menu_test%s/save.json" % (_part + NetProtocol.argument("arena")))
	_menu = (load("res://scenes/ui/main_menu.tscn") as PackedScene).instantiate() as MainMenu
	add_child(_menu)
	await _asked()
	if _part != "guest":
		await _host()
	if _part != "host":
		await _guest()
	for process: int in _running:
		if OS.is_process_running(process):
			OS.kill(process)
	for file: String in DirAccess.get_files_at(_folder):
		if file.ends_with(".log"):
			var text: String = FileAccess.get_file_as_string(_folder + file)
			_check(not text.contains("SCRIPT ERROR"), "%s without script errors" % file)
	_menu.queue_free()
	InputHub.release_all()
	SaveManager.load_save("user://save.json")
	print("T-723 ONLINE MENU %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


## Whether to share how matches go (T-743): asked once, "no" is where the keys are, and nothing is sent before a yes.
func _asked() -> void:
	SaveManager.set_setting(GameSettings.KEY_SHARE, null)
	_check(not GameSettings.was_asked_to_share() and not GameSettings.share_data(), "nothing is shared before the question")
	_menu._ask_to_share()
	await _wait(0.2)
	_check(_menu._asks.visible and _menu._asks.get_cancel_button().has_focus(), "the question, with no chosen")
	_menu._asks.get_cancel_button().pressed.emit()
	await _wait(0.2)
	_menu._ask_to_share()
	_check(GameSettings.was_asked_to_share() and not GameSettings.share_data() and not is_instance_valid(_menu._asks), "no is no, and it is not asked again")


func _host() -> void:
	var service: NetRoomService = _menu.service
	_menu.show_screen(&"entry")
	_menu._create.open()
	_menu.show_screen(&"create")
	_menu._create._online.button_pressed = true
	var only: String = NetProtocol.argument("arena")
	if not only.is_empty():
		for id: StringName in _menu._create.arena_ids():
			_menu._create.set_arena(id, String(id) == only)
	_check(_menu._create.mode_titles().size() == GameSetup.all_modes().size() and _menu._create.arena_ids().has(&"rail") and not _menu._create._epic.visible, "every mode and arena online (%s)" % str(_menu._create.mode_titles()))
	_menu._create.confirm()
	_check(_menu.current() == &"create" and _menu._create._info.text.contains("位址"), "without an address it says so (%s)" % _menu._create._info.text)
	SaveManager.set_setting(NetRoomService.ADDRESS_KEY, "127.0.0.1:%d" % PORT)
	_server("server1", 0)
	await _wait(2.5)
	_menu._create.confirm()
	await _until(func() -> bool: return _menu.current() == &"lobby", 8.0)
	_check(service.is_online() and service.seat == 1 and service.room.host() == 1 and PartyRoom.clean_code(service.room.code) != "", "the room is on the server (%s)" % service.room.code)
	_check(_menu._lobby._start.disabled and _menu._lobby.note_text().contains("兩位玩家"), "it cannot start alone")
	service.send({"do": "bot", "team": 1, "step": 1})
	service.send({"do": "title", "title": "週末大戰"})
	service.send({"do": "rules", "rules": {"length": 3}})
	service.send({"do": "bot", "team": 2, "step": 1})
	service.send({"do": "bot", "team": 2, "step": -1})
	service.step_character(1, 1)
	await _wait(0.5)
	_check(service.room.bot_total() == 1 and service.room.title == "週末大戰" and int(service.room.rules["length"]) == 3 and service.room.games().size() >= (8 if NetProtocol.argument("arena").is_empty() else 1), "the host's changes come back from the server")
	_check(InputHub.device_of(1) == &"kb:keyboard_main", "the keyboard plays")
	await _pad(JOY_BUTTON_B)
	_check(InputHub.device_of(1) == &"pad:0" and _menu.current() == &"lobby" and service.is_online(), "a pad picked up in the room takes over, its B does not leave")
	_menu._lobby.open_invite()
	await _shot("invite")
	_menu._lobby.close_popup()
	_write(_folder + "code1", service.room.code)
	_probe("friend1", ["--code-file=" + _folder + "code1", "--seconds=9"])
	await _until(func() -> bool: return service.room.members.size() == 2, 12.0)
	_check(service.room.members.size() == 2 and not service.local.has(2) and not _menu._lobby._start.disabled and service.needs_server(), "a friend came in, now it can start")
	await _wait(0.3)
	await _shot("room")
	_menu._lobby.start()
	await _until(func() -> bool: return is_instance_valid(_menu.online_match) and _menu.online_match._puppets.size() >= 3, 12.0)
	var view: NetClient = _menu.online_match
	_check(is_instance_valid(view) and view._puppets.size() == 3 and not _menu._layer.visible, "the match shows, with the computer player")
	if is_instance_valid(view):
		await _until(func() -> bool: return view._music.current_track() != &"", 6.0)   # it starts with the round
		_check(view._mirror.teams.looks.size() == 2 and view._mirror.active_rule().team_mode and view._music.current_track() != &"", "teams, and music (%s, %s, '%s')" % [str(view._mirror.teams.looks), view._mirror.active_rule().team_mode, view._music.current_track()])
		await _wait(3.0)
		await _shot("match")
		# Where the camera settles: on the own character (T-737). Whoever is far from it may be out of the picture.
		view._camera.snap()
		var unseen: PackedStringArray = []
		for person: Node3D in view._camera.live_targets():
			if person != view._own_puppet() or person.global_position.y < -5.0:   # just fell off the map
				continue
			if not Rect2(Vector2.ZERO, get_viewport().get_visible_rect().size).has_point(view._camera.unproject_position(person.global_position)):
				unseen.append(str(person.global_position))
		_check(unseen.is_empty(), "the own character is in the picture %s" % str(unseen))
		await _pad(JOY_BUTTON_B)
		_check(not is_instance_valid(view._pause), "the pad's B throws a bomb and opens no menu")
		await _pad(JOY_BUTTON_START)
		_check(is_instance_valid(view._pause), "its Start does")
		await _pad(JOY_BUTTON_B)
		await _wait(0.1)
		_check(not is_instance_valid(view._pause), "and B is back in there")
		var key: InputEventKey = InputEventKey.new()
		key.keycode = KEY_J
		key.physical_keycode = KEY_J
		key.pressed = true
		var presses: int = view._command.presses[NetProtocol.BUTTONS.find(ControlSource.PUNCH)]
		Input.parse_input_event(key)
		await _wait(0.1)
		_check(InputHub.device_of(1) == &"kb:keyboard_main" and view._command.presses[NetProtocol.BUTTONS.find(ControlSource.PUNCH)] == presses + 1, "back to the keyboard in the middle of it, the first press counts")
		var escape: InputEventKey = InputEventKey.new()
		escape.keycode = KEY_ESCAPE
		escape.physical_keycode = KEY_ESCAPE
		escape.pressed = true
		Input.parse_input_event(escape)
		await _wait(0.2)
		_check(not get_tree().paused and is_instance_valid(view._pause) and is_instance_valid(_menu.online_match), "the menu does not stop the match")
		await _shot("pause")
		if is_instance_valid(view._pause):
			view._pause.resumed.emit()
	await _until(func() -> bool: return service.room.members.size() == 1, 15.0)
	await _wait(0.5)
	view = _menu.online_match
	# Someone may just have been knocked out and is not back yet.
	await _until(func() -> bool: return not is_instance_valid(view) or view._puppets.size() == 3, 8.0)
	_check(is_instance_valid(view) and service.room.phase == PartyRoom.Phase.PLAY and service.is_host() and view._puppets.size() == 3 and view._mirror.is_playing(),
		"the friend left: the match goes on (phase %d, host %s, %d characters)" % [service.room.phase, service.is_host(), view._puppets.size() if is_instance_valid(view) else -1])
	if is_instance_valid(view):
		var friend: TeamManager.Member = view._mirror.teams.member(2)
		_check(friend.is_bot() and view._banner.text.contains("由電腦接手"), "a computer player has the place, and we are told (%s)" % view._banner.text)
		var walked: float = 0.0
		var at: Vector3 = Vector3.INF
		for i: int in 40:
			await _wait(0.1)
			if friend.actor() != null:
				var here: Vector3 = friend.actor().global_position
				walked += here.distance_to(at) if at != Vector3.INF and here.distance_to(at) < 2.0 else 0.0
				at = here
		_check(walked > 1.0, "and moves it (%.1f m)" % walked)
		await _shot("taken_over")
	_menu._leave_room()
	await _wait(0.5)
	_check(_menu.current() == &"entry" and not service.is_online() and service.link == null and service.room.members.is_empty(), "out of the room")
	OS.kill(_running[0])


func _guest() -> void:
	var service: NetRoomService = _menu.service
	_menu.show_screen(&"entry")
	SaveManager.set_setting(NetRoomService.ADDRESS_KEY, "127.0.0.1:%d" % PORT)
	_menu._entry.join.emit("ABC234")
	await _until(func() -> bool: return not service.is_online(), 20.0)
	_check(_menu.current() == &"entry" and _menu._entry._note.text.contains("連不到"), "no server: said after a while (%s)" % _menu._entry._note.text)
	_server("server2", 8)
	await _wait(2.5)
	_probe("friend2", ["--code-file=" + _folder + "code2", "--make", "--arena=rampage", "--still", "--length=3", "--seconds=80"])
	await _until(func() -> bool: return FileAccess.file_exists(_folder + "code2") and FileAccess.get_file_as_string(_folder + "code2").length() == 6, 12.0)
	_menu._entry.join.emit("ABC234")
	await _until(func() -> bool: return not service.is_online(), 8.0)
	_check(_menu._entry._note.text.contains("找不到"), "a wrong code is refused (%s)" % _menu._entry._note.text)
	await _shot("entry")
	_menu._entry.join.emit(FileAccess.get_file_as_string(_folder + "code2") + "@127.0.0.1:%d" % PORT)
	await _until(func() -> bool: return _menu.current() == &"lobby", 8.0)
	_check(service.seat == 2 and not service.is_host() and not service.send({"do": "start", "seat": 2}) and not service.send({"do": "bot", "team": 1, "step": 1}) and _menu._lobby._start.disabled, "a guest cannot start or change the rules")
	await _until(func() -> bool: return is_instance_valid(_menu.online_match) and _menu.online_match._puppets.size() >= 2, 15.0)
	# Off the edge with a real key, so the other side scores and wins.
	var key: InputEvent = InputMap.action_get_events("p1_move_down")[0].duplicate()
	key.set("pressed", true)
	Input.parse_input_event(key)
	var from: Vector3 = _my_place()
	var most: float = 0.0
	var end: int = Time.get_ticks_msec() + 30000
	while Time.get_ticks_msec() < end and is_instance_valid(_menu.online_match) and not is_instance_valid(_menu.online_match._places):
		if _my_place() != Vector3.INF and from != Vector3.INF:
			most = maxf(most, _my_place().distance_to(from))
		await _wait(0.1)
	print("  walked %.1f m; %s" % [most, str(_menu.online_match._mirror.scores()) if is_instance_valid(_menu.online_match) else "-"])
	_check(most > 2.0, "the keyboard moves the own character on the server")
	var view: NetClient = _menu.online_match
	_check(is_instance_valid(view) and is_instance_valid(view._places) and view._places.listed() == 2 and not view._places._continue.visible, "everyone's place; only the host goes on")
	if is_instance_valid(view) and is_instance_valid(view._places):
		print("  result: %s" % view._places._title.text)
		var scores: Dictionary = view._mirror.scores()
		_check(view._places._title.text == "第 1 場　紅隊 獲勝" and int(scores.get(2, 0)) > 0 and int(scores.get(1, 0)) == 0, "falling gave the other side the game (%s)" % str(scores))
		await _wait(0.6)
		await _shot("places")
	# Best of three: the other side wins the second game too, then the series.
	var seen: Array[String] = [""]
	await _until(func() -> bool:
		if is_instance_valid(_menu.online_match) and is_instance_valid(_menu.online_match._places):
			seen[0] = _menu.online_match._places._title.text
		return service.room.phase == PartyRoom.Phase.LOBBY, 40.0)
	key = key.duplicate()
	key.set("pressed", false)
	Input.parse_input_event(key)
	print("  series: %s" % seen[0])
	_check(seen[0] == "紅隊 獲勝！", "and the series")
	await _wait(0.1)
	_check(service.is_online() and service.room.members.size() == 2, "after the series both are still in the room")
	OS.kill(_running[-2])
	await _until(func() -> bool: return not service.is_online(), 75.0)
	await _wait(0.2)
	_check(_menu.current() == &"entry" and not is_instance_valid(_menu.online_match) and _menu._entry._note.text.contains("中斷"), "a server that dies sends everyone back to the menu (%s)" % _menu._entry._note.text)


func _pad(button: JoyButton) -> void:
	for down: bool in [true, false]:
		var event: InputEventJoypadButton = InputEventJoypadButton.new()
		event.device = 0
		event.button_index = button
		event.pressed = down
		Input.parse_input_event(event)
		await _wait(0.1)


func _my_place() -> Vector3:
	var view: NetClient = _menu.online_match
	if not is_instance_valid(view) or view._mirror == null:
		return Vector3.INF
	for member: TeamManager.Member in view._mirror.teams.members:
		if member.seat == view.seat and member.actor() != null:
			return member.actor().global_position
	return Vector3.INF


func _server(log_name: String, limit: int) -> void:
	_run("res://scenes/net/net_server.tscn", ["--time-limit=%d" % limit], log_name)


func _probe(log_name: String, args: PackedStringArray) -> void:
	args.append("--report=" + _folder + log_name + ".json")
	_run("res://tests/net_probe.tscn", args, log_name)


func _run(scene: String, args: PackedStringArray, log_name: String) -> void:
	var all: PackedStringArray = ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--log-file", _folder + log_name + ".log", scene, "--", "--port=%d" % PORT]
	all.append_array(args)
	_running.append(OS.create_process(OS.get_executable_path(), all))


func _write(path: String, text: String) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _shot(shot_name: String) -> void:
	var folder: String = NetProtocol.argument("shots")
	if folder.is_empty() or DisplayServer.get_name() == "headless":
		return
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(folder + "/" + shot_name + ".png")


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _until(done: Callable, seconds: float) -> void:
	var end: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end:
		await get_tree().process_frame


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL: " + what)
