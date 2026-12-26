class_name NetReport
extends RefCounted
## What this player's machine tells about its connection and picture (T-741). Only after the player has switched it on
## (GameSettings.share_data); rows go to the room's server with the next line there is, never anywhere else. The one
## thing that stays the same between two games is a random number, gone when the switch is turned off.

## The columns a player's machine may fill: "n" a number, "s" a few words.
const TABLES: Dictionary[String, Dictionary] = {
	"run_config": {"role": "s", "build_id": "s", "config_id": "s", "protocol_version": "n", "wall_utc": "s", "device_class": "s", "region": "s", "target_fps": "n",
		"net_type": "s", "prev_exit": "s", "delay_shown": "n", "map_id": "s", "mode_id": "s", "trace_mode": "s"},
	"client_session": {"request_id": "s", "phase": "s", "phase_us": "n", "reason": "s"},
	"client_match": {"complete": "n", "played_s": "n", "felt_delay_p50_ms": "n", "felt_delay_p95_ms": "n", "rtt_p50_ms": "n", "behind_p95_ms": "n", "loss_up_pct": "n", "loss_down_pct": "n",
		"own_jerks_run": "n", "own_jerks_fight": "n", "fight_s": "n", "others_jerks": "n", "hits_taken": "n", "correction_p95_m": "n", "big_corrections": "n", "wrong_guesses": "n", "guesses": "n",
		"events_late_p95_ms": "n", "gaps_500": "n", "fps_avg": "n", "frame_p99_ms": "n", "hitches": "n", "load_s": "n", "late_start_s": "n"},
	"client_region": {"region": "s", "probe_ms": "n"},
}
const MOST_WAITING: int = 60
const LONGEST_WORDS: int = 160
const UNSENT_KEY: String = "net_unsent"
const PLAYER_KEY: String = "net_player_uid"
## The words the server turns someone away with, and what is written down for them.
const REASONS: Dictionary[String, String] = {"版本": "version", "找不到這個房間": "not_found", "都有人": "full", "已經滿": "full", "已經有一個房間": "taken", "上鎖": "locked", "比賽進行中": "playing",
	"很忙": "busy", "忙碌": "busy", "離開太久": "gone_too_long", "連不到": "no_answer", "中斷": "line_lost", "太多": "flood", "沒有收到": "timeout", "不能線上": "bad_mode"}

static var prev_exit: String = "first_run"
static var _process: String = NetLog.uid()
static var _number: int = 0
static var _waiting: Array[Dictionary] = []
static var _link: NetLink
static var _said_config: bool = false


static func is_on() -> bool:
	return GameSettings.share_data()


static func reason_of(words: String) -> String:
	for part: String in REASONS:
		if words.contains(part):
			return REASONS[part]
	return "other" if not words.is_empty() else ""


## Keeps a row until there is a server to tell. `number`: one given out before by next_number().
static func row(table: String, values: Dictionary, number: int = 0) -> void:
	if not is_on():
		return
	_waiting.append({"do": "metrics", "table": table, "process_uid": _process, "row_seq": number if number > 0 else next_number(), "mono_us": Time.get_ticks_usec(),
		"player_uid": str(SaveManager.get_setting(PLAYER_KEY, "")), "values": values})
	while _waiting.size() > MOST_WAITING:
		_waiting.pop_front()
	_send()


static func next_number() -> int:
	_number += 1
	return _number


static func phase(what: String, request: String, reason: String = "") -> void:
	var out: Dictionary = {"request_id": request, "phase": what, "phase_us": Time.get_ticks_usec()}
	if not reason.is_empty():
		out["reason"] = reason
	row("client_session", out)


## In a room: from here on `link` takes the rows, and first those that are waiting.
static func begin(link: NetLink) -> void:
	_link = link
	if not is_on():
		return
	var kept: Variant = SaveManager.get_setting(UNSENT_KEY, [])
	if kept is Array and not (kept as Array).is_empty():
		for item: Variant in kept:
			if item is Dictionary:
				_waiting.push_front(item)
		SaveManager.set_setting(UNSENT_KEY, [])
	if not _said_config:
		_said_config = true
		config({})
	_send()


static func end() -> void:
	_link = null


## Nobody could be reached: kept for the next time, also when the game is closed now.
static func keep() -> void:
	if is_on() and not _waiting.is_empty():
		SaveManager.set_setting(UNSENT_KEY, _waiting.slice(-20))
		_waiting.clear()


## The switch is off: nothing stays.
static func forget() -> void:
	_waiting.clear()
	_said_config = false
	for key: String in [UNSENT_KEY, PLAYER_KEY]:
		if SaveManager.get_setting(key) != null:
			SaveManager.set_setting(key, null)


static func config(game: Dictionary) -> void:
	var out: Dictionary = NetLog.about("client")
	var fps: int = Engine.max_fps
	# The country set on the machine, not where it is. There is no way here to tell Wi-Fi from a cable.
	out.merge({"region": OS.get_locale().get_slice("_", OS.get_locale().get_slice_count("_") - 1), "target_fps": fps if fps > 0 else roundi(DisplayServer.screen_get_refresh_rate()),
		"net_type": "unknown", "prev_exit": prev_exit, "delay_shown": int(GameSettings.show_latency()), "trace_mode": "tape"})
	if int(out["target_fps"]) <= 0:
		out.erase("target_fps")
	out.merge(game)
	row("run_config", out)


static func _send() -> void:
	if not is_instance_valid(_link) or not _link.is_open() or _link.is_lost():
		return
	for item: Dictionary in _waiting:
		_link.send(NetProtocol.pack_text(NetProtocol.Kind.COMMAND, item), true)
	_waiting.clear()


## On the server: [table, {process_uid, row_seq, mono_us, player_uid}, values] of what a client sent, only known columns
## with plain values in them; empty for anything else.
static func clean(asked: Dictionary) -> Array:
	var table: String = str(asked.get("table", ""))
	if not TABLES.has(table) or not asked.get("values") is Dictionary:
		return []
	var origin: Dictionary = {"process_uid": _hex(asked.get("process_uid")), "player_uid": _hex(asked.get("player_uid")), "row_seq": 0, "mono_us": 0}
	for key: String in ["row_seq", "mono_us"]:
		if asked.get(key) is float and is_finite(asked[key]):
			origin[key] = int(clampf(asked[key], 0.0, 1.0e15))
	if (origin["process_uid"] as String).is_empty():
		return []
	var out: Dictionary = {}
	for key: String in TABLES[table]:
		var value: Variant = (asked["values"] as Dictionary).get(key)
		if TABLES[table][key] == "n" and value is float and is_finite(value):
			var number: float = clampf(value, -1.0e15, 1.0e15)
			out[key] = int(number) if number == floorf(number) else number   # JSON knows no whole numbers
		elif TABLES[table][key] == "s" and value is String:
			var words: String = ""
			for letter: String in (value as String).left(LONGEST_WORDS):
				words += letter if letter.unicode_at(0) >= 32 else ""
			out[key] = words
	return [table, origin, out]


static func _hex(value: Variant) -> String:
	return value if value is String and (value as String).length() <= 32 and (value as String).is_valid_hex_number() else ""


# ---- how the last run ended, and how far the data centres are ------------------------------------------------

## Stands in the tree for as long as the game runs (MainMenu).
class Watch extends Node:
	const MARK: String = "user://running.json"
	const PROBED_KEY: String = "net_probed_on"
	const TRIES: int = 5
	const PATIENCE: int = 10000
	## The public test addresses tools/deploy/regions.sh asks as well, in the same cities as Google's data centres.
	const PLACES: Dictionary[String, String] = {"asia-east1": "ap-east-2", "asia-east2": "ap-east-1", "asia-northeast1": "ap-northeast-1", "asia-northeast2": "ap-northeast-3",
		"asia-northeast3": "ap-northeast-2", "asia-southeast1": "ap-southeast-1", "us-west1": "us-west-2"}

	var _thread: Thread
	var _stop: bool = false
	var _owns: bool = false

	func _ready() -> void:
		name = "NetWatch"
		_read_mark()
		probe()

	func _exit_tree() -> void:
		_stop = true
		if _thread != null:
			_thread.wait_to_finish()
		if _owns:
			DirAccess.remove_absolute(MARK)

	func _notification(what: int) -> void:
		# A phone ends a game in the background without a word: that is no crash.
		if what == NOTIFICATION_APPLICATION_PAUSED:
			mark("background")
		elif what == NOTIFICATION_APPLICATION_RESUMED:
			mark("menu")

	func _read_mark() -> void:
		var was: Variant = JSON.parse_string(FileAccess.get_file_as_string(MARK)) if FileAccess.file_exists(MARK) else null
		if was is Dictionary:
			if _runs(int((was as Dictionary).get("pid", 0))):
				NetReport.prev_exit = "unknown"   # another window of the game: the mark is its own
				return
			NetReport.prev_exit = {"match": "crash_match", "background": "closed_in_background"}.get(str((was as Dictionary).get("in", "")), "crash_menu")
		elif FileAccess.file_exists(SaveManager.save_path):
			NetReport.prev_exit = "clean"
		_owns = true
		mark("menu")

	func mark(where: String) -> void:
		if not _owns:
			return
		var file: FileAccess = FileAccess.open(MARK, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify({"pid": OS.get_process_id(), "in": where}))

	## Godot only knows about programs it has started itself.
	static func _runs(pid: int) -> bool:
		var said: Array = []
		if pid <= 0 or pid == OS.get_process_id():
			return false
		match OS.get_name():
			"macOS", "Linux":
				return OS.execute("ps", ["-p", str(pid)], said) == 0
			"Windows":
				OS.execute("tasklist", ["/FI", "PID eq %d" % pid, "/NH"], said)
				return not said.is_empty() and str(said[0]).contains(str(pid))
		return false

	## Once a day, beside the game.
	func probe() -> void:
		var today: String = Time.get_date_string_from_system(true)
		if not NetReport.is_on() or _thread != null or str(SaveManager.get_setting(PROBED_KEY, "")) == today or DisplayServer.get_name() == "headless":
			return
		SaveManager.set_setting(PROBED_KEY, today)
		_thread = Thread.new()
		_thread.start(_ask_all)

	func _ask_all() -> void:
		for region: String in PLACES:
			if _stop:
				return
			var out: Dictionary = {"region": region}
			var time: float = _ask("ec2.%s.amazonaws.com" % PLACES[region])
			if time >= 0.0:
				out["probe_ms"] = snappedf(time, 0.1)
			_tell.call_deferred(out)

	func _tell(out: Dictionary) -> void:
		NetReport.row("client_region", out)

	## The middle of some round trips on one open line, in ms; -1 when nobody answers.
	func _ask(host: String) -> float:
		var client: HTTPClient = HTTPClient.new()
		if client.connect_to_host(host, 443, TLSOptions.client()) != OK or not _until(client, [HTTPClient.STATUS_CONNECTED]):
			return -1.0
		var times: PackedFloat32Array = []
		for i: int in TRIES + 1:
			var from: int = Time.get_ticks_usec()
			if client.request(HTTPClient.METHOD_GET, "/ping", []) != OK or not _until(client, [HTTPClient.STATUS_BODY, HTTPClient.STATUS_CONNECTED]):
				break
			if i > 0:   # the first one also warms the line up
				times.append((Time.get_ticks_usec() - from) / 1000.0)
			while client.get_status() == HTTPClient.STATUS_BODY and not _stop:
				client.poll()
				client.read_response_body_chunk()
		client.close()
		return float(NetLog.share_of(times, 0.5)) if times.size() >= 3 else -1.0

	func _until(client: HTTPClient, wanted: Array) -> bool:
		var end: int = Time.get_ticks_msec() + PATIENCE
		while not _stop and Time.get_ticks_msec() < end:
			client.poll()
			if wanted.has(client.get_status()):
				return true
			if [HTTPClient.STATUS_CANT_RESOLVE, HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_TLS_HANDSHAKE_ERROR].has(client.get_status()):
				return false
			OS.delay_usec(300)
		return false
