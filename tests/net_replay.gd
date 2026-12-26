extends NetServer
## Looks into a recorded match (NetTape, T-743) and plays it again.
##   godot --headless --path . res://tests/net_replay.tscn -- --tape=<file> --export=<folder>
##       everything in it as CSV files, and each player's line as line_<seat>.json, for NetLink's --line=
##   godot --headless --fixed-fps 120 --path . res://tests/net_replay.tscn -- --tape=<file> --port=43990 --report=<json> [--metrics=<folder>]
##       the same game in this version of the server, with the buttons people pressed coming in at the same steps, as fast
##       as the machine can; says how far everybody is from where they were, and with --metrics records a tape of its own
## The physics do not come out the same to the last bit, least of all on another kind of processor, and computer players
## decide anew. So the first seconds compare closely, and after that only the whole: hits, speed, how it feels to play.

const LINE_WINDOW: float = 0.1
## The recorded packets go on past the end of the game for so long.
const TAIL_STEPS: int = 240

var _entries: Array[Array] = []
var _tape_setup: Dictionary = {}
var _packets: Array[Array] = []
var _leavers: Array[Array] = []
var _was: Dictionary[int, NetProtocol.State] = {}
var _shift: int = 0
var _on_tape: bool = false
var _next: int = 0
var _off: Dictionary[int, PackedFloat32Array] = {}
var _ended: Dictionary = {}
var _then: Dictionary = {}
var _hits: int = 0
var _hits_then: int = 0
var _began: int = 0


func _ready() -> void:
	_entries = NetTape.read(NetProtocol.argument("tape"))
	for entry: Array in _entries:
		if entry[0] == NetTape.Kind.SETUP:
			_tape_setup = NetTape.words(entry[3])
	if _tape_setup.is_empty():
		printerr("讀不到錄影檔 ", NetProtocol.argument("tape"))
		get_tree().quit(1)
		set_physics_process(false)
		set_process(false)
		return
	if not NetProtocol.argument("export").is_empty():
		set_physics_process(false)
		set_process(false)
		_export(NetProtocol.argument("export"))
		get_tree().quit(0)
		return
	super()
	_play_again.call_deferred()


# ---- as tables ---------------------------------------------------------------------------------------------

func _export(folder: String) -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	var tables: Dictionary[String, Array] = {
		"inputs": [["seat", "time_s", "rx_tick", "number", "step", "newest", "behind", "age", "move_x", "move_y", "run", "held", "presses_jump", "presses_punch", "presses_grab", "presses_bomb"]],
		"states": [["time_s", "tick", "member", "x", "y", "z", "facing_deg", "health", "flags", "shield", "holds"]],
		"things": [["tick", "id", "x", "y", "z", "value"]],
		"events": [["time_s", "tick", "kind", "values"]],
		"server_lines": [["seat", "time_s"] + Array(NetTape.LINE_WORDS)],
		"server_steps": [["tick", "ms"]],
		"notes": [["seat", "time_s", "what"]],
		"client_pictures": [["seat", "time_s"] + Array(NetTrace.PICTURE_WORDS)],
		"client_states": [["seat", "time_s", "tick", "bytes"]],
		"client_presses": [["seat", "time_s", "button", "step", "shown_at_once", "delay_ms"]],
		"client_events": [["seat", "time_s", "kind", "tick", "late_ms"]],
		"client_errors": [["seat", "time_s", "off_m"]],
		"client_health": [["seat", "time_s"] + Array(NetTrace.HEALTH_WORDS)],
		"client_line": [["seat", "time_s", "back"]],
	}
	var devices: Dictionary = {}
	var ups: Dictionary[int, Array] = {}
	var downs: Dictionary[int, Array] = {}
	var trips: Dictionary[int, PackedFloat32Array] = {}
	var pieces: Dictionary[int, int] = {}
	for entry: Array in _entries:
		var seat: int = entry[1]
		var time: float = entry[2]
		var data: PackedByteArray = entry[3]
		match int(entry[0]):
			NetTape.Kind.INPUT:
				var command: NetProtocol.Command = NetProtocol.read_command(data.slice(4))
				if command == null:
					continue
				var tick: int = data.decode_u32(0)
				_many(ups, seat).append([time, tick, command.number, command.step])
				var now: NetProtocol.Moment = command.moments[-1]
				tables["inputs"].append([seat, time, tick, command.number, command.step, command.newest, command.behind, now.age, snappedf(now.move.x, 0.001), snappedf(now.move.y, 0.001), snappedf(now.run, 0.001), now.held] + Array(now.presses))
			NetTape.Kind.STATE:
				var state: NetProtocol.State = NetProtocol.read_state(data)
				if state == null:
					continue
				for who: NetProtocol.Character in state.characters.values():
					var trunk: Transform3D = who.poses[NetProtocol.TORSO]
					tables["states"].append([time, state.tick, who.member if who.member > 0 else -who.id, snappedf(trunk.origin.x, 0.002), snappedf(trunk.origin.y, 0.002), snappedf(trunk.origin.z, 0.002),
						snappedf(rad_to_deg(atan2(trunk.basis.z.x, trunk.basis.z.z)), 0.1), snappedf(who.health, 0.004), who.flags, snappedf(who.shield, 0.004), who.holds])
				for thing: NetProtocol.Thing in state.things.values():
					tables["things"].append([state.tick, thing.id, snappedf(thing.pose.origin.x, 0.002), snappedf(thing.pose.origin.y, 0.002), snappedf(thing.pose.origin.z, 0.002), thing.value])
			NetTape.Kind.EVENT:
				var body: Array = NetProtocol.unpack(data)
				tables["events"].append([time, body[0], NetProtocol.Event.find_key(body[1]), str(body[2])])
			NetTape.Kind.LINE:
				tables["server_lines"].append([seat, time] + Array(data.to_float32_array()))
				_numbers(trips, seat).append(data.to_float32_array()[6])
			NetTape.Kind.STEPS:
				for i: int in (data.size() - 4) / 2:
					tables["server_steps"].append([data.decode_u32(0) + i, data.decode_u16(4 + 2 * i) / 100.0])
			NetTape.Kind.NOTE, NetTape.Kind.END:
				tables["notes"].append([seat, time, data.get_string_from_utf8()])
			NetTape.Kind.CLIENT:
				pieces[seat] = pieces.get(seat, 0) + 1
				for part: Array in NetTrace.read(data):
					_export_client(tables, devices, downs, seat, part)
	for name: String in tables:
		var file: FileAccess = FileAccess.open(folder.path_join(name + ".csv"), FileAccess.WRITE)
		for row: Array in tables[name]:
			file.store_csv_line(PackedStringArray(row.map(func(value: Variant) -> String: return str(value))))
	_store(folder.path_join("setup.json"), {"setup": _tape_setup, "devices": devices, "pieces": pieces})
	for seat: int in ups:
		var trip: PackedFloat32Array = _numbers(trips, seat)
		var up: Array = _line_up(ups[seat])
		var half: float = float(NetLog.share_of(trip, 0.5)) / 2.0 if not trip.is_empty() else 0.0
		var down: Array = _line_down(downs[seat]) if downs.has(seat) else up
		_store(folder.path_join("line_%d.json" % seat), {"every": LINE_WINDOW, "from_player": downs.has(seat), "up": _later(up, half), "down": _later(down, half)})
	print("REPLAY 匯出 %s：%s" % [folder, ", ".join(tables.keys().map(func(name: String) -> String: return "%s %d" % [name, tables[name].size() - 1]))])


func _export_client(tables: Dictionary[String, Array], devices: Dictionary, downs: Dictionary[int, Array], seat: int, part: Array) -> void:
	var time: float = part[2]
	var data: PackedByteArray = part[3]
	match int(part[0]):
		NetTrace.Kind.DEVICE:
			devices[seat] = NetTape.words(data)
		NetTrace.Kind.PICTURE:
			tables["client_pictures"].append([seat, time] + NetTrace.read_picture(data))
		NetTrace.Kind.STATE:
			_many(downs, seat).append([time, data.decode_u32(0)])
			tables["client_states"].append([seat, time, data.decode_u32(0), data.decode_u16(4)])
		NetTrace.Kind.PRESS:
			tables["client_presses"].append([seat, time, NetProtocol.BUTTONS[clampi(data[0], 0, 3)], data.decode_u32(1), data[5], data.decode_u16(6)])
		NetTrace.Kind.EVENT:
			tables["client_events"].append([seat, time, NetProtocol.Event.find_key(int(data[0])), data.decode_u32(1), data.decode_s16(5)])
		NetTrace.Kind.ERROR:
			tables["client_errors"].append([seat, time, data.decode_u16(0) / 1000.0])
		NetTrace.Kind.HEALTH:
			tables["client_health"].append([seat, time] + Array(data.to_float32_array()))
		NetTrace.Kind.LINE:
			tables["client_line"].append([seat, time, data[0]])


static func _many(of: Dictionary[int, Array], seat: int) -> Array:
	return of.get_or_add(seat, [])


static func _numbers(of: Dictionary[int, PackedFloat32Array], seat: int) -> PackedFloat32Array:
	if not of.has(seat):
		of[seat] = PackedFloat32Array()
	return of[seat]


func _store(path: String, what: Dictionary) -> void:
	FileAccess.open(path, FileAccess.WRITE).store_string(JSON.stringify(what, "\t"))


## How much later than the quickest each window's packets came, and the share of numbers that never did.
static func _line_up(all: Array) -> Array:
	var out: Array = []
	var number: int = int(all[0][2])
	var step: int = int(all[0][3])
	for item: Array in all:
		number += NetProtocol.apart(int(item[2]), number)
		step += NetProtocol.apart(int(item[3]), step)
		out.append([item[0], float(item[0]) - step / 120.0, number])
	return _windows(out)


static func _line_down(all: Array) -> Array:
	@warning_ignore("integer_division")
	return _windows(all.map(func(item: Array) -> Array: return [item[0], float(item[0]) - int(item[1]) / 120.0, int(item[1]) / NetProtocol.STATE_EVERY]))


## `all`: [when, lateness, number].
static func _windows(all: Array) -> Array:
	var quickest: float = all.map(func(item: Array) -> float: return item[1]).min()
	var out: Array = []
	var at: int = 0
	var end: float = float(all[0][0])
	var top: int = int(all[0][2]) - 1
	while at < all.size():
		end += LINE_WINDOW
		var least: float = INF
		var most: float = 0.0
		var came: int = 0
		var before: int = top
		while at < all.size() and float(all[at][0]) < end:
			least = minf(least, float(all[at][1]) - quickest)
			most = maxf(most, float(all[at][1]) - quickest)
			top = maxi(top, int(all[at][2]))
			came += 1
			at += 1
		var sent: int = top - before
		if came == 0:   # nothing at all: what comes next says how late it was
			out.append(out[-1].duplicate() if not out.is_empty() else [0.0, 0.0, 0.0])
		else:
			out.append([snappedf(least * 1000.0, 0.1), snappedf(most * 1000.0, 0.1), snappedf(clampf(1.0 - float(came) / maxi(sent, 1), 0.0, 1.0), 0.001)])
	return out


static func _later(windows: Array, by: float) -> Array:
	return windows.map(func(item: Array) -> Array: return [item[0] + by, item[1] + by, item[2]])


# ---- once more ---------------------------------------------------------------------------------------------

func _play_again() -> void:
	for entry: Array in _entries:
		match int(entry[0]):
			NetTape.Kind.INPUT:
				_packets.append([(entry[3] as PackedByteArray).decode_u32(0), entry[1], (entry[3] as PackedByteArray).slice(4)])
			NetTape.Kind.STATE:
				var state: NetProtocol.State = NetProtocol.read_state(entry[3])
				if state != null:
					_was[state.tick] = state
			NetTape.Kind.EVENT:
				_hits_then += int(NetProtocol.unpack(entry[3])[1] == NetProtocol.Event.DAMAGE)
			NetTape.Kind.NOTE:
				var said: Dictionary = NetTape.words(entry[3])
				if said.get("what") == "left" and said.get("taken_over") == true:
					_leavers.append([int(said["tick"]), entry[1]])
			NetTape.Kind.END:
				_then = NetTape.words(entry[3])
	EventBus.entity_damaged.connect(func(who: Node3D, _d: float, _s: float, _c: Node3D, _w: StringName) -> void: _hits += int(who is SpazBody))
	var game: Dictionary = _tape_setup["game"]
	_setup = GameSetup.new()
	_setup.series = StringName(str(_tape_setup["series"]))
	_setup.looks.assign((_tape_setup["looks"] as Array).map(func(look: float) -> int: return int(look)))
	playlist = PlaylistManager.new()
	playlist.registry = _registry
	playlist.series = _setup.series
	playlist.team_looks = _setup.looks.duplicate()
	playlist.scores_path = ""
	playlist.auto_advance = false
	playlist.games.assign([game])
	playlist.game_prepared.connect(_on_prepared)
	playlist.game_finished.connect(_on_game_finished)
	add_child(playlist)
	_recorder.series_started()
	for who: Dictionary in _tape_setup["roster"]:
		var seat: int = int(who["seat"])
		if seat > 0:
			var guest: Guest = Guest.new()
			guest.seat = seat
			guest.peer = 1000 + seat
			_guests[guest.peer] = guest
			playlist.add_player(seat, int(who["team"]))
		else:
			playlist.add_bot(load(str(who["profile"])) as BotProfile if not str(who["profile"]).is_empty() else null, int(who["team"]))
		_cast.append({"name": "玩家 %d" % int(who["member"]), "character": str(who["character"]), "person": seat > 0})
	_began = Time.get_ticks_msec()
	if not playlist.start():
		printerr("這場比賽不能在這個版本重跑")
		get_tree().quit(1)


func _on_prepared(what: MatchDirector) -> void:
	super(what)
	seed(int(_tape_setup["seed"]))
	_shift = _tick - int(_tape_setup["tick_from"])
	_on_tape = true


func _on_game_finished(result: Dictionary) -> void:
	_recorder.finished(result)
	_ended = result


## Instead of the network: what came at this step then.
func _take_in() -> void:
	if not _on_tape:
		return
	while _next < _packets.size() and int(_packets[_next][0]) + _shift <= _tick:
		var item: Array = _packets[_next]
		_next += 1
		for guest: Guest in _guests.values():
			if guest.seat != int(item[1]):
				continue
			var data: PackedByteArray = item[2]
			if data.size() > 8 and data[7] & 0x80 != 0:   # the newest state it had is numbered anew too
				data.encode_u16(5, (data.decode_u16(5) + _shift) & 0xffff)
			var command: NetProtocol.Command = NetProtocol.read_command(data)
			if command != null:
				_recorder.input(guest, data)
				guest.control.take(command, _tick)
	while not _leavers.is_empty() and int(_leavers[0][0]) + _shift <= _tick:
		var seat: int = int(_leavers.pop_front()[1])
		for peer: int in _guests.keys():
			if _guests[peer].seat == seat:
				if is_instance_valid(_guests[peer].actor):
					_guests[peer].actor.punch_hand = 0
					_guests[peer].actor.hindsight = Callable()
				_guests.erase(peer)
				_hand_over(seat)
	var last: int = int(_was.keys()[-1]) if not _was.is_empty() else int(_packets[-1][0])
	if _tick > last + _shift or (not _ended.is_empty() and _next >= _packets.size()):
		_say_how()


func _send_state() -> void:
	var now: NetProtocol.State = state()
	_state_number += 1
	var bodies: Dictionary[int, PackedByteArray] = {}
	for id: int in now.characters:
		bodies[id] = NetProtocol.pack_character(now.characters[id])
	_recorder.state(NetProtocol.pack_head(now), bodies, NetProtocol.pack_things(now))
	# The steps of the states need not fall together: the nearest one.
	var was: NetProtocol.State = _was.get(now.tick - _shift, _was.get(now.tick - _shift - 1, _was.get(now.tick - _shift + 1)))
	if was == null or now.phase != MatchDirector.State.PLAYING:
		return
	var second: int = int((now.tick - _shift - int(_tape_setup["tick_from"])) / 120.0)
	for who: NetProtocol.Character in now.characters.values():
		for other: NetProtocol.Character in was.characters.values():
			if who.member > 0 and who.member == other.member and (who.flags | other.flags) & NetProtocol.DEAD == 0:
				_numbers(_off, second)
				_off[second].append(who.poses[NetProtocol.TORSO].origin.distance_to(other.poses[NetProtocol.TORSO].origin))


func _say_how() -> void:
	_on_tape = false
	set_physics_process(false)
	var off: Dictionary = {}
	for second: int in _off:
		off[second] = snappedf(float(NetLog.share_of(_off[second], 0.5, 0.001)), 0.001)
	var records: Array = _ended.get("players", [])
	var out: Dictionary = {"seconds": _was.size() * NetProtocol.STATE_EVERY / 120.0, "took_s": (Time.get_ticks_msec() - _began) / 1000.0, "packets": _next, "off_m_by_second": off,
		"hits": _hits, "hits_then": _hits_then, "winners": Array(_ended.get("winners", [])), "winners_then": _then.get("winners", []),
		"kills": records.map(func(record: Dictionary) -> int: return int(record["kills"])), "kills_then": (_then.get("players", []) as Array).map(func(record: Dictionary) -> int: return int(record["kills"]))}
	if not _report_path.is_empty():
		_store(_report_path, out)
		_report_path = ""
	print("REPLAY ", JSON.stringify(out))
	_recorder.close()
	get_tree().quit(0)


# Nobody is there to be told.
func _mind(_guest: Guest) -> void:
	pass


func _put(_peer_id: int, _data: PackedByteArray) -> void:
	pass


func line_of(_guest: Guest) -> ENetPacketPeer:
	return null
