extends Node
## T-724: a real lobby with room for two: two rooms play at once and know nothing of each other, a third is turned away,
## a wrong code is refused, someone leaving does not end a match, an empty room makes place for a new one, and nothing
## is left running.
##   godot --headless --path . res://tests/test_net_rooms.tscn [-- --server-pack=/path/server.pck]

const PORT: int = 43400

var _checks: int = 0
var _failures: int = 0
var _folder: String = ProjectSettings.globalize_path("user://net_rooms_test/")
var _running: Array[int] = []


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(_folder)
	for file: String in DirAccess.get_files_at(_folder):
		DirAccess.remove_absolute(_folder + file)
	SaveManager.load_save("user://net_rooms_test/save.json")
	SaveManager.set_setting(NetRoomService.ADDRESS_KEY, "127.0.0.1:%d" % PORT)
	_check(NetLobby.rooms_for(8, 32000) == 16 and NetLobby.rooms_for(2, 1000) == 4 and NetLobby.rooms_for(1, 300) == 1 and NetLobby.rooms_for(4, -1) == 8 and NetLobby.rooms_for(96, 400000) == NetLobby.MOST_ROOMS, "the number of rooms goes by the machine")
	var busy: NetLobby = NetLobby.new()
	var slow: NetLobby.Room = NetLobby.Room.new()
	busy._rooms.append(slow)
	busy._hear(slow, {})
	var free: bool = not busy.overloaded()
	busy._hear(slow, {"slow": true})
	_check(free and busy.overloaded(), "a room that runs too slowly keeps new ones out")
	busy.free()
	var pack: String = NetProtocol.argument("server-pack")
	var lobby: int = _run("res://scenes/net/net_lobby.tscn", ["--rooms=2", "--pack=" + pack] if not pack.is_empty() else ["--rooms=2"], "lobby")
	await _wait(1.0)
	# Asked for before the first room has started: they wait for it.
	_probe("a1", ["--make", "--mode=" + "搶旗".uri_encode(), "--arena=football", "--bots=2", "--seconds=22"], "a")
	_probe("a2", ["--seconds=8"], "a")
	# Over an imitated slow line too: the lobby sends them on and hangs up at once.
	_probe("b1", ["--make", "--arena=rail", "--seconds=14", "--lag=200"], "b")
	_probe("b2", ["--seconds=14", "--lag=100", "--hole=4:5"], "b")   # and gone for a while
	await _until(func() -> bool: return _code("a").length() == 6 and _code("b").length() == 6, 25.0)
	_check(_code("a").length() == 6 and _code("b").length() == 6 and _code("a") != _code("b"), "two rooms with codes of their own (%s, %s)" % [_code("a"), _code("b")])
	await _wait(1.5)
	_check((await _ask("create")).contains("都有人"), "a third room is turned away")
	_check((await _ask("join", "ABC234")).contains("找不到"), "a wrong code finds nothing")
	_check((await _ask("join", _code("a"))).contains("比賽進行中"), "a code leads to its room")
	for name: String in ["a1", "a2", "b1", "b2"]:
		await _until(func() -> bool: return FileAccess.file_exists(_folder + name + ".json"), 30.0)
	await _wait(1.0)   # until they are written to the end
	var a1: Dictionary = _report("a1")
	var a2: Dictionary = _report("a2")
	var b1: Dictionary = _report("b1")
	var b2: Dictionary = _report("b2")
	if a1.is_empty() or a2.is_empty() or b1.is_empty() or b2.is_empty():
		_check(false, "all four wrote a report")
	else:
		_check((a1["kinds"] as Dictionary).has("flag") and not (b1["kinds"] as Dictionary).has("flag") and int(b1["trains"]) > 0 and int(a1["trains"]) == 0, "each room plays its own game")
		_check(_same(a1, a2) > 100 and _same(b1, b2) > 100 and _same(a1, b1) == 0, "everyone is shown their own room (%d, %d, %d)" % [_same(a1, a2), _same(b1, b2), _same(a1, b1)])
		_check(int(a1["taken_over"]) == 1 and (a1["states"] as Dictionary).size() > (a2["states"] as Dictionary).size() + 200 and int(a1["phase"]) == MatchDirector.State.PLAYING, "one left, the other plays on (%d states to %d)" % [(a1["states"] as Dictionary).size(), (a2["states"] as Dictionary).size()])
	_check(not b2.is_empty() and int(b2["came_back"]) == 1 and int(b1["taken_over"]) == 0 and int(b2["phase"]) == MatchDirector.State.PLAYING, "back in the match after a hole in the line")
	# Everyone has left: there is place again.
	await _wait(3.0)
	_check((await _ask("join", _code("a"))).contains("找不到"), "an empty room is gone")
	_check((await _ask("create")).is_empty(), "and a new one can be opened")
	await _wait(1.5)
	_check(await _join_at_once(), "a friend can follow the moment the room is there")
	_check(OS.is_process_running(lobby), "the lobby lives")
	OS.kill(lobby)
	# Killed outright it cannot stop its rooms: they notice by themselves.
	await _until(func() -> bool: return _rooms_left() == 0, 20.0)
	_check(_rooms_left() == 0, "no room outlives the lobby (%d)" % _rooms_left())
	for process: int in _running:
		if OS.is_process_running(process):
			OS.kill(process)
	for file: String in DirAccess.get_files_at(_folder):
		if file.ends_with(".log"):
			_check(not FileAccess.get_file_as_string(_folder + file).contains("SCRIPT ERROR"), "%s without script errors" % file)
	print("T-724 ROOMS %d/%d checks passed" % [_checks - _failures, _checks])
	SaveManager.load_save("user://save.json")
	get_tree().quit(1 if _failures > 0 else 0)


## Goes there as a player would; why it was turned away, empty when it got in (and has left again).
func _ask(want: String, code: String = "") -> String:
	var service: NetRoomService = NetRoomService.new()
	add_child(service)
	var said: Array[String] = ["nothing"]
	service.join_failed.connect(func(why: String) -> void: said[0] = why)
	service.entered.connect(func() -> void: said[0] = "")
	if want == "create":
		service.create_online({"picks": {"modes": ["死鬥"], "arenas": ["football"]}, "length": 1}, JoinLobby.default_device())
	else:
		service.join_room(code, JoinLobby.default_device())
	await _until(func() -> bool: return said[0] != "nothing", 20.0)
	service.leave_all()
	service.queue_free()
	print("  %s %s: %s" % [want, code, said[0]])
	return said[0]


## Joins in the very frame the room's maker learns its code.
func _join_at_once() -> bool:
	var maker: NetRoomService = NetRoomService.new()
	var friend: NetRoomService = NetRoomService.new()
	add_child(maker)
	add_child(friend)
	var said: Array[String] = ["nothing"]
	friend.join_failed.connect(func(why: String) -> void: said[0] = why)
	friend.entered.connect(func() -> void: said[0] = "")
	maker.entered.connect(func() -> void: friend.join_room(maker.room.code, JoinLobby.default_device()))
	maker.create_online({"picks": {"modes": ["死鬥"], "arenas": ["football"]}, "length": 1}, JoinLobby.default_device())
	await _until(func() -> bool: return said[0] != "nothing", 20.0)
	print("  at once: %s" % said[0])
	for service: NetRoomService in [friend, maker]:
		service.leave_all()
		service.queue_free()
	return said[0].is_empty()


## Room programs of this test's lobby still running.
func _rooms_left() -> int:
	var out: Array = []
	OS.execute("pgrep", ["-f", "lobby=%d" % PORT], out)
	return (out[0] as String).split("\n", false).size()


func _same(a: Dictionary, b: Dictionary) -> int:
	var out: int = 0
	for tick: String in a["states"]:
		out += int((b["states"] as Dictionary).get(tick) == a["states"][tick])
	return out


func _code(room: String) -> String:
	return FileAccess.get_file_as_string(_folder + "code_" + room) if FileAccess.file_exists(_folder + "code_" + room) else ""


func _probe(log_name: String, args: PackedStringArray, room: String) -> void:
	args.append("--code-file=" + _folder + "code_" + room)
	args.append("--report=" + _folder + log_name + ".json")
	_run("res://tests/net_probe.tscn", args, log_name)


func _run(scene: String, args: PackedStringArray, log_name: String) -> int:
	var pack: String = NetProtocol.argument("server-pack") if scene.contains("net_lobby") else ""
	var all: PackedStringArray = ["--headless"]
	all.append_array(["--path", ProjectSettings.globalize_path("res://")] if pack.is_empty() else ["--main-pack", pack])
	all.append_array(["--log-file", _folder + log_name + ".log", scene, "--", "--port=%d" % PORT])
	all.append_array(args)
	_running.append(OS.create_process(OS.get_executable_path(), all))
	return _running[-1]


func _report(log_name: String) -> Dictionary:
	var path: String = _folder + log_name + ".json"
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return data if data is Dictionary else {}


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
