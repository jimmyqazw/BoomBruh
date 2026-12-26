extends Node
## T-741: a real lobby and a real match with two players, one of whom shares how it went over a poor line with a hole in
## it and one who does not; what was written down is complete and says nothing of the one who keeps it to themselves.
## The recording of the match (T-743) is read, exported and played again.
## Then what a server takes from a player's machine, the switch, and a recording that was cut off.
##   godot --headless --path . res://tests/test_net_metrics.tscn

const PORT: int = 43440
const ROWS: Array[String] = ["run_config", "server_round", "server_player", "server_seat", "server_link", "server_health", "server_room", "client_session", "client_match"]

var _checks: int = 0
var _failures: int = 0
var _folder: String = ProjectSettings.globalize_path("user://net_metrics_test/")
var _log: String = _folder + "log/"
var _running: Array[int] = []


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(_log)
	for folder: String in [_folder, _log]:
		for file: String in DirAccess.get_files_at(folder):
			DirAccess.remove_absolute(folder + file)
	SaveManager.load_save(_folder + "save.json")
	_switch()
	_clean()
	_tape_file()
	await _match()
	print("T-741 METRICS %d/%d checks passed" % [_checks - _failures, _checks])
	SaveManager.load_save("user://save.json")
	get_tree().quit(1 if _failures > 0 else 0)


func _switch() -> void:
	_check(not GameSettings.share_data(), "nothing is shared until the player says so")
	NetReport.row("client_session", {"phase": "dial"})
	_check(NetReport._waiting.is_empty(), "and nothing is kept meanwhile")
	GameSettings.set_share_data(true)
	var player: String = str(SaveManager.get_setting(NetReport.PLAYER_KEY, ""))
	NetReport.phase("dial", NetLog.uid())
	NetReport.keep()
	_check(player.length() == 16 and (SaveManager.get_setting(NetReport.UNSENT_KEY, []) as Array).size() == 1, "switched on: a random number, and what could not be sent waits")
	GameSettings.set_share_data(false)
	_check(SaveManager.get_setting(NetReport.PLAYER_KEY) == null and SaveManager.get_setting(NetReport.UNSENT_KEY) == null, "switched off: both are gone")


func _clean() -> void:
	var good: Dictionary = {"table": "client_region", "process_uid": "ab12", "player_uid": "cd34", "row_seq": 3.0, "mono_us": 5.0,
		"values": {"region": "asia\n-east1", "probe_ms": 12.5, "more": "x"}}
	var said: Array = NetReport.clean(good)
	_check(said.size() == 3 and said[2] == {"region": "asia-east1", "probe_ms": 12.5} and said[1]["row_seq"] == 3, "only known columns, no line breaks")
	var bad: Array[Dictionary] = [{}, {"table": "server_player", "process_uid": "ab", "values": {}}, {"table": "client_region", "process_uid": "../x", "values": {}},
		{"table": "client_region", "process_uid": "ab", "values": []}, {"table": 5.0, "values": null}]
	_check(bad.all(func(asked: Dictionary) -> bool: return NetReport.clean(asked).is_empty()), "nothing else is written down")
	good["values"] = {"region": "x".repeat(5000), "probe_ms": "12", "seat_id": 9.0}
	good["row_seq"] = INF
	said = NetReport.clean(good)
	_check((said[2]["region"] as String).length() == NetReport.LONGEST_WORDS and (said[2] as Dictionary).size() == 1 and said[1]["row_seq"] == 0, "too long, wrong or somebody else's values are cut")


func _tape_file() -> void:
	var tape: NetTape = NetTape.new()
	_check(not tape.open(_log, "full", 1 << 60) and DirAccess.get_files_at(_log).is_empty(), "no recording without room on the disk")
	_check(tape.open(_log, "a", 0), "a recording begins")
	var path: String = _log + DirAccess.get_files_at(_log)[0]
	for i: int in 3000:
		tape.put(NetTape.Kind.STEPS, PackedByteArray([i & 0xff, i >> 8]).duplicate() + "x".repeat(40).to_ascii_buffer())
	tape.close()
	var all: Array[Array] = NetTape.read(path)
	_check(all.size() == 3000 and all[2999][3][0] == 2999 & 0xff and all[2999][3][1] == 2999 >> 8, "all of it can be read (%d)" % all.size())
	var data: PackedByteArray = FileAccess.get_file_as_bytes(path)
	FileAccess.open(path, FileAccess.WRITE).store_buffer(data.slice(0, data.size() - 5))
	_check(NetTape.read(path).size() < 3000 and NetTape.read(path).size() > 1000, "cut off, the whole blocks still can")
	DirAccess.remove_absolute(path)


func _match() -> void:
	var lobby: int = _run("res://scenes/net/net_lobby.tscn", ["--rooms=2", "--metrics=" + _log, "--region=test", "--machine=here", "--time-limit=10"], "lobby")
	await _wait(1.5)
	_run("res://tests/net_probe.tscn", ["--make", "--share", "--bots=2", "--length=2", "--seconds=26", "--lag=100", "--jitter=20", "--loss=3", "--hole=6:4", "--code-file=" + _folder + "code", "--report=" + _folder + "a.json"], "a")
	_run("res://tests/net_probe.tscn", ["--seconds=22", "--code-file=" + _folder + "code", "--report=" + _folder + "b.json"], "b")
	for name: String in ["a", "b"]:
		await _until(func() -> bool: return FileAccess.file_exists(_folder + name + ".json"), 45.0)
	await _wait(3.0)
	_check(OS.is_process_running(lobby), "the lobby lives")
	for process: int in _running:
		if OS.is_process_running(process):
			OS.kill(process)
	var rows: Dictionary[String, Array] = {}
	for table: String in ROWS:
		rows[table] = []
	for file: String in DirAccess.get_files_at(_log):
		if file.ends_with(NetTape.ENDING):
			continue
		for line: String in FileAccess.get_file_as_string(_log + file).split("\n", false):
			var row: Variant = JSON.parse_string(line)
			if row is Dictionary and rows.has(str((row as Dictionary).get("table"))):
				rows[row["table"]].append(row)
			else:
				_check(false, "a line of %s cannot be read" % file)
	for table: String in ROWS:
		_check(not rows[table].is_empty(), "%s: %d rows" % [table, rows[table].size()])
	var phases: Callable = func(table: String, key: String) -> Array: return rows[table].map(func(row: Dictionary) -> String: return str(row.get(key, "")))
	_check(["prepared", "countdown", "start", "finish"].all(func(phase: String) -> bool: return phases.call("server_round", "phase").has(phase))
		and (phases.call("server_round", "phase").has("return") or phases.call("server_round", "phase").count("prepared") > 1), "a match from beginning to end")
	_check(["spawn", "ready", "request", "assign", "used", "closed"].all(func(phase: String) -> bool: return phases.call("server_room", "phase").has(phase)) and not phases.call("server_room", "phase").has("crash"), "a room from beginning to end")
	_check(["dial", "moved", "seated", "loading", "ready", "control", "lost", "back", "result"].all(func(phase: String) -> bool: return phases.call("client_session", "phase").has(phase)), "a player from beginning to end")
	_check(["silence", "restored", "leave"].all(func(reason: String) -> bool: return phases.call("server_seat", "reason").has(reason)), "the hole in the line and the way back")
	var shared: Array = rows["client_match"]
	var seat: int = int(shared[0]["seat_id"]) if not shared.is_empty() else 0
	_check(shared.size() == 1 and int(shared[0]["complete"]) == 1 and int(shared[0]["gaps_500"]) >= 1 and float(shared[0]["rtt_p50_ms"]) > 90.0 and float(shared[0]["played_s"]) > 1.0, "one row for the game that was shared")
	_check((rows["client_session"] as Array).all(func(row: Dictionary) -> bool: return int(row["seat_id"]) == seat), "and none of the player who does not share")
	# After a draw there is another game, which nobody plays to its end.
	var ended: Array = rows["server_round"].filter(func(row: Dictionary) -> bool: return row["phase"] == "finish").map(func(row: Dictionary) -> String: return row["round_uid"])
	var players: Array = rows["server_player"].filter(func(row: Dictionary) -> bool: return not ended.is_empty() and row["round_uid"] == ended[0])
	_check(players.size() == 4 and players.filter(func(row: Dictionary) -> bool: return int(row["is_person"]) == 1).size() == 2, "a row for everybody who played")
	var requests: Array = rows["server_room"].filter(func(row: Dictionary) -> bool: return row["phase"] == "assign").map(func(row: Dictionary) -> String: return row["request_id"])
	_check(requests.has(rows["client_session"][0]["request_id"]) if not rows["client_session"].is_empty() else false, "lobby and player speak of the same try")
	await _tapes(ended[0] if not ended.is_empty() else "none", seat)
	for file: String in DirAccess.get_files_at(_folder):
		if file.ends_with(".log"):
			_check(not FileAccess.get_file_as_string(_folder + file).contains("SCRIPT ERROR"), "%s without script errors" % file)


func _tapes(round_uid: String, sharer: int) -> void:
	var found: Array = Array(DirAccess.get_files_at(_log)).filter(func(file: String) -> bool: return file.ends_with(round_uid + NetTape.ENDING))
	_check(found.size() == 1, "one recording of the game")
	if found.is_empty():
		return
	var path: String = _log + found[0]
	var kinds: Dictionary[int, int] = {}
	var traces: Dictionary[int, int] = {}
	var told: Dictionary[int, bool] = {}
	var everything: String = ""
	for entry: Array in NetTape.read(path):
		kinds[entry[0]] = kinds.get(entry[0], 0) + 1
		if entry[0] == NetTape.Kind.CLIENT:
			traces[entry[1]] = traces.get(entry[1], 0) + 1
			for part: Array in NetTrace.read(entry[3]):
				told[part[0]] = true
		elif [NetTape.Kind.SETUP, NetTape.Kind.NOTE, NetTape.Kind.END].has(entry[0]):
			everything += (entry[3] as PackedByteArray).get_string_from_utf8()
	_check(NetTape.Kind.values().all(func(kind: int) -> bool: return kinds.has(kind)), "every kind of entry (%s)" % str(kinds))
	_check(traces.keys() == [sharer], "pictures only from the one who shares (%s)" % str(traces))
	_check([NetTrace.Kind.DEVICE, NetTrace.Kind.PICTURE, NetTrace.Kind.STATE, NetTrace.Kind.PRESS, NetTrace.Kind.EVENT, NetTrace.Kind.ERROR, NetTrace.Kind.HEALTH].all(func(kind: int) -> bool: return told.has(kind)), "everything a player's machine tells (%s)" % str(told.keys()))
	_check(not everything.contains("玩家") and not everything.contains(FileAccess.get_file_as_string(_folder + "code")) and not everything.contains("\"name\""), "no names, no code")
	print("錄影 %d KB" % (FileAccess.get_size(path) >> 10))
	var first: int = _run("res://tests/net_replay.tscn", ["--tape=" + path, "--export=" + _folder + "csv"], "export")
	var second: int = _run("res://tests/net_replay.tscn", ["--tape=" + path, "--report=" + _folder + "again.json"], "again", PORT + 9, ["--fixed-fps", "120"])
	await _until(func() -> bool: return not OS.is_process_running(first) and not OS.is_process_running(second), 60.0)
	_check(["inputs", "states", "events", "server_lines", "server_steps", "client_pictures", "client_states", "client_health"].all(func(name: String) -> bool:
		return FileAccess.file_exists(_folder + "csv/%s.csv" % name) and FileAccess.get_file_as_string(_folder + "csv/%s.csv" % name).count("\n") > 5), "as tables")
	var line: Variant = JSON.parse_string(FileAccess.get_file_as_string(_folder + "csv/line_%d.json" % sharer))
	_check(line is Dictionary and line["from_player"] == true and (line["down"] as Array).size() > 20, "and the player's line, to be used again")
	var again: Variant = JSON.parse_string(FileAccess.get_file_as_string(_folder + "again.json"))
	_check(again is Dictionary and int(again["packets"]) > 300 and int(again["hits"]) > 0, "played again with the same buttons (%s)" % str(again))


func _run(scene: String, args: Array, log_name: String, port: int = PORT, engine: Array = []) -> int:
	var all: PackedStringArray = ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--log-file", _folder + log_name + ".log"]
	all.append_array(PackedStringArray(engine))
	all.append_array([scene, "--", "--port=%d" % port])
	all.append_array(PackedStringArray(args))
	_running.append(OS.create_process(OS.get_executable_path(), all))
	return _running[-1]


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _until(done: Callable, seconds: float) -> void:
	var end: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while not done.call() and Time.get_ticks_msec() < end:
		await _wait(0.2)


func _check(good: bool, what: String) -> void:
	_checks += 1
	_failures += int(not good)
	print("%s %s" % ["PASS" if good else "FAIL", what])
