class_name NetRecorder
extends RefCounted
## Writes down how a room's matches went (T-741): what the server sees of every player's line, who hit whom, how the
## machine keeps up, and what the players' machines send about their own picture (NetReport). NetServer tells it what
## happens; it never changes anything. Without --metrics=<folder> it does nothing.

const LINE_SECONDS: float = 10.0
const HEALTH_SECONDS: float = 10.0
## Steps between two looks at how far back a player sees.
const LOOK_EVERY: int = 12
const MOST_ROWS: int = 400
## How often a player's line goes on the tape (steps), and what one machine may add to it: pieces a second, bytes a game.
const TAPE_LINE_EVERY: int = 12
const MOST_PIECES: int = 20
const MOST_TRACE: int = 30 << 20


## One player's line, by seat.
class Line extends RefCounted:
	var epoch: int = 0
	var rows: int = 0
	## The hole it is in: its id, when it began, and when something last came; "" while there is none.
	var outage: String = ""
	var lost_us: int = 0
	var last_rx_us: int = 0
	var rejoin_us: int = 0
	var resent: int = 0
	## In this window: how far back it saw (ms), steps looked at, and those beyond the limit.
	var sees: PackedFloat32Array = []
	var steps: int = 0
	var over: int = 0
	var bytes: int = 0
	var silent: int = 0
	var merged: int = 0
	var all_sees: PackedFloat32Array = []
	## The newest client_match of the running game: [origin, values].
	var unfinished: Array = []


class Score extends RefCounted:
	var seat: int = 0
	var punches: int = 0
	var hits: int = 0
	var grabs: int = 0
	var rewound: int = 0
	var rewound_on: int = 0
	var left: String = "no"
	## Which of its lines the player left on.
	var epoch: int = 0
	var sees: PackedFloat32Array = []


var log: NetLog = NetLog.new()
var tape: NetTape = NetTape.new()
var _took: PackedByteArray = []
var _took_from: int = 0
## By seat: pieces in this second, and bytes in this game.
var _pieces: Dictionary[int, Vector2i] = {}
var _server: NetServer
var _lines: Dictionary[int, Line] = {}
var _scores: Dictionary[int, Score] = {}
var _ready_seats: Dictionary[int, bool] = {}
## The last game's server_player rows until it is known who goes on: [seat, values, epoch].
var _waiting: Array[Array] = []
var _state: int = -1
var _open: bool = false
var _tick_from: int = 0
var _line_left: float = LINE_SECONDS
var _window: NetLog.Span
var _health_left: float = HEALTH_SECONDS
var _began: int = 0
var _steps: int = 0
var _window_steps: int = 0
var _worst: float = 0.0
var _late_steps: int = 0


func _init(server: NetServer) -> void:
	_server = server
	if not log.open(NetProtocol.argument("metrics"), "room"):
		return
	log.context = {"run_id": "", "room_uid": NetProtocol.argument("room-uid", NetLog.uid()), "round_uid": ""}
	_window = NetLog.Span.new()
	_say_config({})
	EventBus.punch_thrown.connect(_on_punch)


func close() -> void:
	if not log.is_on():
		return
	if EventBus.punch_thrown.is_connected(_on_punch):
		EventBus.punch_thrown.disconnect(_on_punch)
	ended("everyone_left")
	_let_go("last")
	_health()
	tape.close()
	log = NetLog.new()


func _say_config(game: Dictionary) -> void:
	var out: Dictionary = NetLog.about("room")
	var hz: float = Engine.physics_ticks_per_second
	out.merge({"variant": NetProtocol.argument("variant", "baseline"), "host_id": NetProtocol.argument("host-id"), "region": NetProtocol.argument("region"),
		"machine_type": NetProtocol.argument("machine"), "tick_hz": hz, "snapshot_hz": hz / NetProtocol.STATE_EVERY,
		"buffer_limit_ms": _ms(NetControlSource.BUFFER_MOST), "back_limit_ms": _ms(NetServer.BACK_STEPS), "bomb_limit_ms": _ms(NetServer.AHEAD_STEPS), "trace_mode": "tape"})
	out.merge(game)
	log.row("run_config", out)


static func _ms(steps: float) -> float:
	return snappedf(steps * 1000.0 / Engine.physics_ticks_per_second, 0.1)


func _line(seat: int) -> Line:
	if not _lines.has(seat):
		_lines[seat] = Line.new()
	return _lines[seat]


# ---- the match ---------------------------------------------------------------------------------------------

func series_started() -> void:
	log.context["run_id"] = NetLog.uid()


func prepared(what: MatchDirector, mode: String, arena: String) -> void:
	if not log.is_on():
		return
	_let_go("yes")
	log.context["round_uid"] = NetLog.uid()
	_ready_seats.clear()
	_scores.clear()
	_tick_from = _server._tick
	_state = -1
	_open = true
	for line: Line in _lines.values():
		line.all_sees.clear()
		line.unfinished.clear()
	for member: TeamManager.Member in what.teams.members:
		_scores[member.id] = Score.new()
		_scores[member.id].seat = member.seat
	_say_config({"map_id": arena, "mode_id": mode.get_file().get_basename()})
	tape.close()
	_took = []
	_pieces.clear()
	tape.open(NetProtocol.argument("metrics"), log.context["round_uid"])
	_round("prepared", {"taped": int(tape.is_on())})


## `roster` and `rule` as the players get them, without the names.
func tape_game(what: MatchDirector, roster: Array[Dictionary], rule: Dictionary) -> void:
	if not tape.is_on():
		return
	var chance: int = randi()
	seed(chance)
	var people: Array = roster.map(func(who: Dictionary) -> Dictionary:
		var out: Dictionary = who.duplicate()
		out.erase("name")
		var profile: BotProfile = _server.playlist.players[int(who["member"]) - 1]["profile"] as BotProfile
		out["profile"] = profile.resource_path if profile != null else ""
		return out)
	var game: Dictionary = _server.playlist.current.duplicate(true)
	game["rule"] = rule
	game["team_mode"] = what.rule.team_mode
	tape.put_words(NetTape.Kind.SETUP, {"build": NetLog.build_id(), "config": NetLog.config_id(), "protocol": NetProtocol.VERSION, "hz": Engine.physics_ticks_per_second, "state_every": NetProtocol.STATE_EVERY,
		"wall_utc": Time.get_datetime_string_from_system(true) + "Z", "run_id": log.context["run_id"], "round_uid": log.context["round_uid"], "tick_from": _server._tick, "seed": chance,
		"game": game, "roster": people, "looks": Array(_server.playlist.team_looks), "series": String(_server.playlist.series), "line_words": NetTape.LINE_WORDS})


func input(guest: NetServer.Guest, data: PackedByteArray) -> void:
	if tape.is_on():
		tape.put_packet(_server._tick, data, guest.seat)


func state(head: PackedByteArray, bodies: Dictionary[int, PackedByteArray], things: PackedByteArray) -> void:
	if tape.is_on():
		var all: Array[PackedByteArray] = []
		all.assign(bodies.values())
		tape.put(NetTape.Kind.STATE, NetProtocol.join_state(head, all, [], things))


func event(data: PackedByteArray) -> void:
	tape.put(NetTape.Kind.EVENT, data)


func _tape_note(what: Dictionary, seat: int = 0) -> void:
	if tape.is_on():
		what["tick"] = _server._tick
		tape.put_words(NetTape.Kind.NOTE, what, seat)


## A piece of NetTrace. It is not opened here, only kept: whoever reads the tape has to beware.
func trace(guest: NetServer.Guest, data: PackedByteArray) -> void:
	if not tape.is_on() or data.size() > NetProtocol.TRACE_BYTES:
		return
	var had: Vector2i = _pieces.get(guest.seat, Vector2i.ZERO)
	if had.x >= MOST_PIECES or had.y + data.size() > MOST_TRACE:
		return
	_pieces[guest.seat] = had + Vector2i(1, data.size())
	tape.put(NetTape.Kind.CLIENT, data, guest.seat)


func _tape_lines() -> void:
	for guest: NetServer.Guest in _server._seated():
		var control: NetControlSource = guest.control
		if control.last < 0:
			continue
		var line: ENetPacketPeer = _server.line_of(guest)
		var values: PackedFloat32Array = [_server._tick, control.cursor, control.offset, control.buffered(), control.sees_back(_server._tick), control.quiet_for(_server._tick),
			line.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) if line != null else 0.0, line.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME_VARIANCE) if line != null else 0.0,
			line.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS) / 65536.0 if line != null else 0.0, guest.lost]
		tape.put(NetTape.Kind.LINE, values.to_byte_array(), guest.seat)


func _tape_steps() -> void:
	if _took.is_empty():
		return
	var out: PackedByteArray = []
	out.resize(4)
	out.encode_u32(0, _took_from)
	out.append_array(_took)
	tape.put(NetTape.Kind.STEPS, out)
	_took = []


func spawned(member: TeamManager.Member, actor: SpazBody) -> void:
	if log.is_on() and _scores.has(member.id):
		actor.set_meta(&"scored_as", member.id)
		actor.judged = _on_judged.bind(member.id)


func _round(phase: String, more: Dictionary = {}) -> void:
	var people: int = _server._cast.filter(func(who: Dictionary) -> bool: return bool(who["person"])).size()
	var out: Dictionary = {"tick": _server._tick - _tick_from, "phase": phase, "ready_count": _ready_seats.size(), "people": people, "bots": _server._cast.size() - people}
	out.merge(more)
	log.row("server_round", out)


## The player's machine shows the arena.
func loaded(seat: int) -> void:
	_ready_seats[seat] = true
	_tape_note({"what": "loaded"}, seat)


func finished(result: Dictionary) -> void:
	if not log.is_on() or not _open:
		return
	_open = false
	_round("finish", {"end_reason": "finished"})
	_tape_end("finished", result)
	_players(result)
	_finish_lines()


## It is over without a result, or has been for a while.
func ended(why: String) -> void:
	if not log.is_on() or not _open:
		return
	_open = false
	_round("abort", {"end_reason": why})
	_tape_end(why, {})
	_players({})
	_finish_lines()


## The tape stays open until the next game: the last pieces from the players' machines are still on their way.
func _tape_end(why: String, result: Dictionary) -> void:
	if not tape.is_on():
		return
	_tape_steps()
	var records: Array = (result.get("players", []) as Array).map(func(record: Dictionary) -> Dictionary:
		return {"member": record["id"], "team": record["team"], "score": record["score"], "kills": record["kills"], "deaths": record.get("deaths", 0)})
	tape.put_words(NetTape.Kind.END, {"why": why, "tick": _server._tick, "winners": Array(result.get("winners", [])), "players": records})


func back_to_room() -> void:
	if log.is_on():
		_let_go("last")
		_round("return")


func _finish_lines() -> void:
	# What a player's machine says at the end comes a little later; until then the last one from during the game counts.
	for seat: int in _lines:
		_lines[seat].all_sees.clear()


func _players(result: Dictionary) -> void:
	var records: Array = result.get("players", []) as Array
	var winners: Array = result.get("winners", []) as Array
	var worth: Callable = func(record: Dictionary) -> Array: return [int(winners.has(int(record["team"]))), int(record["kills"]), int(record["score"])]
	for id: int in _scores:
		var score: Score = _scores[id]
		var out: Dictionary = {"is_person": int(score.seat > 0 and score.left == "no"), "punches": score.punches, "hits": score.hits, "grabs": score.grabs,
			"hits_rewound": score.rewound, "hit_by_rewound": score.rewound_on}
		if score.seat > 0:
			out["left_early"] = score.left
		var sees: PackedFloat32Array = score.sees if score.left != "no" else (_line(score.seat).all_sees if score.seat > 0 else PackedFloat32Array())
		if not sees.is_empty():
			out["sees_back_p50_ms"] = NetLog.share_of(sees, 0.5)
		for record: Dictionary in records:
			if int(record["id"]) == id:
				out["place"] = 1 + records.filter(func(other: Dictionary) -> bool: return worth.call(other) > worth.call(record)).size()
				out["won"] = worth.call(record)[0]
				out["knockouts"] = int(record["kills"])
		_waiting.append([score.seat, out, score.epoch if score.left != "no" or score.seat <= 0 else _line(score.seat).epoch])
	_scores.clear()


## `next`: yes, no or last, for all still waiting or for one seat.
func _let_go(next: String, seat: int = 0) -> void:
	for item: Array in _waiting.duplicate():
		if seat > 0 and int(item[0]) != seat:
			continue
		_waiting.erase(item)
		var out: Dictionary = item[1]
		if int(item[0]) > 0:
			out["next_match"] = next if out["left_early"] == "no" else "no"
		log.row("server_player", out, item[0], item[2])
	for each: int in _lines:
		if seat == 0 or each == seat:
			_write_unfinished(each)


func _on_punch(who: Node3D) -> void:
	if is_instance_valid(who) and _scores.has(int(who.get_meta(&"scored_as", 0))):
		_scores[int(who.get_meta(&"scored_as"))].punches += 1


## `kind` is punch or grab. `only_then`: the other one was in reach where the player saw them, but no longer here.
func _on_judged(kind: StringName, victim: SpazBody, only_then: bool, by: int) -> void:
	if not _scores.has(by):
		return
	if kind == &"grab":
		_scores[by].grabs += 1
	else:
		_scores[by].hits += 1
	_scores[by].rewound += int(only_then)
	_tape_note({"what": String(kind), "by": by, "on": int(victim.get_meta(&"scored_as", 0)), "only_rewound": only_then})
	var other: int = int(victim.get_meta(&"scored_as", 0))
	if only_then and _scores.has(other):
		_scores[other].rewound_on += 1


# ---- every step --------------------------------------------------------------------------------------------

## At the start of each physics step.
func step(delta: float) -> void:
	if not log.is_on():
		return
	if _steps == 0:
		_began = Time.get_ticks_usec()
	_steps += 1
	var now: MatchDirector = _server.director()
	if now != null and _open and int(now.state) != _state:
		_state = now.state
		if _state == MatchDirector.State.COUNTDOWN:
			_round("countdown")
		elif _state == MatchDirector.State.PLAYING:
			_round("start")
	var playing: bool = now != null and now.state == MatchDirector.State.PLAYING
	if playing:
		for guest: NetServer.Guest in _server._seated():
			_look(guest)
	if tape.is_on() and _open:
		if _server._tick % TAPE_LINE_EVERY == 0:
			_tape_lines()
		if _server._tick % Engine.physics_ticks_per_second == 0:
			_tape_steps()
			for seat: int in _pieces:
				_pieces[seat].x = 0
	_line_left -= delta
	if _line_left <= 0.0:
		_line_left = LINE_SECONDS
		if playing:
			for guest: NetServer.Guest in _server._seated():
				_say_line(guest)
	_health_left -= delta
	if _health_left <= 0.0:
		_health_left = HEALTH_SECONDS
		_health()


## When the steps of this turn have been worked out.
func worked() -> void:
	if _steps == 0 or not log.is_on():
		return
	var each: float = (Time.get_ticks_usec() - _began) / 1000.0 / _steps
	_window_steps += _steps
	_worst = maxf(_worst, each)
	if each > 1000.0 / Engine.physics_ticks_per_second:
		_late_steps += _steps
	if tape.is_on() and _open:
		if _took.is_empty():
			_took_from = _server._tick - _steps + 1
		for i: int in _steps:
			_took.append_array([0, 0])
			_took.encode_u16(_took.size() - 2, clampi(roundi(each * 100.0), 0, 65535))
	_steps = 0


func _look(guest: NetServer.Guest) -> void:
	var line: Line = _line(guest.seat)
	var control: NetControlSource = guest.control
	if control.last < 0:
		return
	line.steps += 1
	var sees: int = control.sees_back(_server._tick)
	line.over += int(sees > NetServer.BACK_STEPS)
	if sees > 0 and _server._tick % LOOK_EVERY == 0:
		line.sees.append(_ms(sees))
		line.all_sees.append(_ms(sees))
	var quiet: int = control.quiet_for(_server._tick)
	if quiet > NetControlSource.SILENT_STEPS and line.outage.is_empty():
		_hole(guest, "silence", Time.get_ticks_usec() - quiet * 1000000 / Engine.physics_ticks_per_second)
	elif quiet <= NetControlSource.SILENT_STEPS and not line.outage.is_empty():
		_hole_over(guest, "restored")


func _say_line(guest: NetServer.Guest) -> void:
	var line: Line = _line(guest.seat)
	var control: NetControlSource = guest.control
	var out: Dictionary = {"loss_up_pct": snappedf(guest.lost * 100.0, 0.01), "buffer_ms": _ms(control.buffered()), "sees_back_over_pct": snappedf(line.over * 100.0 / maxi(line.steps, 1), 0.1),
		"silent_steps": control.silent - line.silent, "merged_presses": control.merged - line.merged, "tx_bytes": guest.sent - line.bytes}
	if not line.sees.is_empty():
		out["sees_back_ms"] = NetLog.share_of(line.sees, 0.5)
	var peer: ENetPacketPeer = _server.line_of(guest)
	if peer != null:
		out["rtt_ms"] = peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME)
		out["rtt_var_ms"] = peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME_VARIANCE)
	log.row("server_link", out, guest.seat, line.epoch)
	line.sees.clear()
	line.steps = 0
	line.over = 0
	line.silent = control.silent
	line.merged = control.merged
	line.bytes = guest.sent


func _health() -> void:
	if _window == null:
		return
	var out: Dictionary = _window.close(_server._peer.host if _server._peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED else null, false)
	if _server.room.members.is_empty() and _window_steps > 0:   # nobody here yet
		_window_steps = 0
		_worst = 0.0
		_late_steps = 0
		return
	out.merge({"steps_per_s": snappedf(_window_steps * 1000000.0 / int(out["window_us"]), 0.1), "worst_step_ms": snappedf(_worst, 0.01), "over_budget_steps": _late_steps, "log_dropped": log.dropped})
	log.dropped = 0
	_window_steps = 0
	_worst = 0.0
	_late_steps = 0
	log.row("server_health", out)


# ---- holes, and people who leave ---------------------------------------------------------------------------

func _hole(guest: NetServer.Guest, reason: String, since: int) -> void:
	var line: Line = _line(guest.seat)
	line.outage = NetLog.uid()
	line.lost_us = Time.get_ticks_usec()
	line.last_rx_us = since
	line.rejoin_us = 0
	log.row("server_seat", {"outage_id": line.outage, "last_rx_us": since, "lost_us": line.lost_us, "reason": reason}, guest.seat, line.epoch)


func _hole_over(guest: NetServer.Guest, reason: String, more: Dictionary = {}) -> void:
	var line: Line = _line(guest.seat)
	var out: Dictionary = {"outage_id": line.outage, "last_rx_us": line.last_rx_us, "lost_us": line.lost_us, "reason": reason}
	if line.rejoin_us > 0:
		out["rejoin_rx_us"] = line.rejoin_us
		out["resent_events"] = line.resent
	out.merge(more)
	log.row("server_seat", out, guest.seat, line.epoch)
	line.outage = ""


## On another line in the same place, with `resent` messages it had missed.
func came_back(guest: NetServer.Guest, resent: int) -> void:
	if not log.is_on():
		return
	var line: Line = _line(guest.seat)
	line.epoch += 1
	if line.outage.is_empty():
		_hole(guest, "silence", Time.get_ticks_usec())
	line.rejoin_us = Time.get_ticks_usec()
	line.resent = resent
	_tape_note({"what": "back", "resent": resent}, guest.seat)
	# In a game it is over when the buttons come again (_look).
	var now: MatchDirector = _server.director()
	if now == null or now.state != MatchDirector.State.PLAYING:
		_hole_over(guest, "restored")


## Somebody wanted a place back and did not get it.
func turned_away(reason: String) -> void:
	log.row("server_seat", {"outage_id": NetLog.uid(), "rejoin_rx_us": Time.get_ticks_usec(), "reason": reason})


func left(guest: NetServer.Guest, timed_out: bool, taken_over: bool) -> void:
	if not log.is_on():
		return
	_tape_note({"what": "left", "timed_out": timed_out, "taken_over": taken_over}, guest.seat)
	var line: Line = _line(guest.seat)
	if line.outage.is_empty():
		line.outage = NetLog.uid()
		line.lost_us = Time.get_ticks_usec()
		line.last_rx_us = line.lost_us
		line.rejoin_us = 0
	_hole_over(guest, "timeout" if timed_out else "leave", {"ai_takeover_us": Time.get_ticks_usec()} if taken_over else {})
	for score: Score in _scores.values():
		if score.seat == guest.seat:
			score.left = "lost" if timed_out else "quit"
			score.sees = line.all_sees.duplicate()
			score.epoch = line.epoch
	_let_go("no", guest.seat)
	_write_unfinished(guest.seat)
	_lines.erase(guest.seat)


# ---- what the players' machines say --------------------------------------------------------------------------

func take(guest: NetServer.Guest, asked: Dictionary) -> void:
	if not log.is_on():
		return
	var line: Line = _line(guest.seat)
	line.rows += 1
	var said: Array = NetReport.clean(asked)
	if line.rows > MOST_ROWS or said.is_empty():
		return
	var table: String = said[0]
	if table == "client_match":
		line.unfinished = [said[1], said[2]]
		if int((said[2] as Dictionary).get("complete", 0)) == 1:
			_write_unfinished(guest.seat)
		return
	log.pass_on(table, said[1], said[2], guest.seat, line.epoch)


func _write_unfinished(seat: int) -> void:
	var line: Line = _line(seat)
	if not line.unfinished.is_empty():
		log.pass_on("client_match", line.unfinished[0], line.unfinished[1], seat, line.epoch)
		line.unfinished.clear()
