class_name NetServer
extends Node3D
## The match server (T-905; rooms since T-723): the only place where physics and rules run, so no player has an
## advantage and no client can claim a hit. It has no player of its own. It keeps one room (PartyRoom): the first to
## come makes it, others join by its code, its host starts, and PlaylistManager plays the series. Every request is
## checked here (NetRules). When someone leaves in the middle, a computer player goes on in their place (T-724).
##   godot --headless --path . res://scenes/net/net_server.tscn -- [--port=43310] [--time-limit=<seconds of a game>]
## For several rooms at once NetLobby starts one of these for each, with --lobby, --key and --code: it then tells the
## lobby how it stands and ends when everyone has left, or when the lobby is gone.

## Messages a second one client may send (60 are normal): more are dropped, far more end the connection.
const MAX_COMMANDS: int = 150
const FLOOD: int = 1000
const HELLO_SECONDS: float = 5.0
## A punch or grab is judged where the player saw the others, but no more than this many steps back (150 ms), so nobody
## is hit long after getting away. Thrown bombs make up for the player's way to the server, 12 steps (100 ms) at most
## (T-736, PO 2026-12-24).
const BACK_STEPS: int = 18
const AHEAD_STEPS: int = 12
## Farther than this (m) in that time: it came back to life elsewhere.
const BACK_METRES: float = 3.0
## How long a message is kept for a player who may have missed it: longer than anyone is waited for.
const KEEP_SECONDS: float = NetProtocol.GONE_LINE / 1000.0
## How often a running match says in the log whether this machine keeps up.
const PACE_SECONDS: float = 30.0
## Before each game, so everyone has loaded its arena.
const COUNTDOWN: float = 3.0
## How long the places are shown between two games, and after the last; the host may go on earlier.
const BETWEEN_SECONDS: float = 10.0
const LAST_SECONDS: float = 20.0


class Guest extends RefCounted:
	var peer: int = 0
	## The place in the room, 0 before that.
	var seat: int = 0
	var joined: float = 0.0
	var control: NetControlSource = NetControlSource.new()
	## Its character in the running match.
	var actor: SpazBody
	var commands: int = 0
	## The share of its commands that never came.
	var lost: float = 0.0
	var refused: bool = false
	## Gives the place back to the player on another line (T-733).
	var key: String = ""
	## When something last came from it, by _clock.
	var heard: float = 0.0
	## Reliable messages of the last KEEP_SECONDS, [when, data], and how many older ones were let go.
	var told: Array[Array] = []
	var let_go: int = 0
	## Bytes put on its line, and whether it was given up because it had gone silent.
	var sent: int = 0
	var timed_out: bool = false


var room: PartyRoom = PartyRoom.new()
var playlist: PlaylistManager
var _setup: GameSetup
var _peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
var _guests: Dictionary[int, Guest] = {}
var _registry: ArenaRegistry
## Who plays, in PlaylistManager's order: {name, character, person}. Those who left stay in it as computer players.
var _cast: Array[Dictionary] = []
## Enemies already described to the players, and how each thing was described (net ids).
var _told: Dictionary[int, bool] = {}
var _told_as: Dictionary[int, Dictionary] = {}
var _badges: Dictionary[int, String] = {}
var _line: String = ""
var _targets: Array = []
## A co-op level's enemies: the kind of enemy -> its character.
var _enemies: Dictionary[String, String] = {}
var _lobby: NetLink
## Seconds until the finished series gives way to the room; below 0 while there is none.
var _over_left: float = -1.0
var _tick: int = 0
var _state_number: int = 0
## Where each character's trunk was after the last BACK_STEPS and a few steps: the body's instance id -> {step: place}.
var _trail: Dictionary[int, Dictionary] = {}
## A state is to be sent as soon as this step has been worked out.
var _state_due: bool = false
var _next_id: int = 0
var _clock: float = 0.0
var _second: float = 0.0
## Measured for the report: the longest physics step of each second of play (what Godot reports), and bytes sent.
var _work: PackedFloat32Array = []
var _sent: int = 0
var _report_path: String = ""
## Shorter games than the modes ask for; 0 leaves them.
var _time_limit: float = 0.0
var _pace_from: int = 0
var _pace_steps: int = 0
var _pace_worst: float = 0.0
var _recorder: NetRecorder


func _ready() -> void:
	NetThings.rehearse(self)
	_recorder = NetRecorder.new(self)
	# Before the characters, so a command that has arrived moves its character in this very step.
	process_physics_priority = -100
	process_priority = -100
	Engine.max_fps = 240
	_report_path = NetProtocol.argument("report")
	_time_limit = clampf(NetProtocol.argument("time-limit", "0").to_float(), 0.0, 3600.0)
	var port: int = NetProtocol.argument("port", str(NetProtocol.PORT)).to_int()
	var failed: Error = _peer.create_server(port, 2 * (PartyRoom.MAX_MEMBERS + PartyRoom.WATCHERS))   # someone coming back has two lines for a moment
	if failed != OK:
		printerr("連線伺服器：無法使用連接埠 %d（%s）" % [port, error_string(failed)])
		get_tree().quit(1)
		return
	_peer.peer_disconnected.connect(_on_left)
	_peer.peer_connected.connect(_on_connected)
	for pair: Array in _events():
		(pair[0] as Signal).connect(pair[1])
	_registry = ArenaRegistry.new()
	add_child(_registry)
	if not NetProtocol.argument("lobby").is_empty():
		_report_to(NetProtocol.argument("lobby").to_int())
		return
	var places: PackedStringArray = []
	for address: String in IP.get_local_addresses():
		if address.count(".") == 3 and not address.begins_with("127.") and not address.begins_with("169.254."):
			places.append(address)
	print("連線伺服器已啟動：連接埠 %d，等待玩家開房間。本機位址：%s" % [port, "、".join(places)])


func _exit_tree() -> void:
	for pair: Array in _events():
		if (pair[0] as Signal).is_connected(pair[1]):
			(pair[0] as Signal).disconnect(pair[1])
	_write_report()
	if _recorder != null:
		_recorder.close()
		_recorder = null
	_peer.close()


func _events() -> Array[Array]:
	return [[EventBus.explosion_occurred, _on_explosion], [EventBus.entity_damaged, _on_damaged],
		[EventBus.punch_thrown, _on_punch], [EventBus.character_jumped, _on_jump], [EventBus.character_landed, _on_land],
		[EventBus.body_thrown, _on_throw], [EventBus.character_died, _on_died], [EventBus.round_started, _on_round],
		[EventBus.round_ended, _on_round_end], [EventBus.powerup_picked_up, _on_pickup], [EventBus.entity_frozen, _on_frozen],
		[EventBus.entity_shattered, _on_shattered], [EventBus.goal_entered, _on_goal], [EventBus.entity_fell_out, _on_fell]]


# ---- one of several rooms ------------------------------------------------------------------------------------

func _report_to(port: int) -> void:
	_lobby = NetLink.new()
	_lobby.name = "Lobby"
	_lobby.opened.connect(_tell_lobby.bind(false))
	_lobby.closed.connect(func() -> void:
		_say("找不到大廳，房間關閉")
		_recorder.ended("lobby_lost")
		get_tree().quit(NetLobby.ROOM_DONE))
	add_child(_lobby)
	_lobby.start("127.0.0.1", port, true)


func _tell_lobby(slow: bool = false) -> void:
	if _lobby != null and _lobby.is_open():
		_lobby.send(NetProtocol.pack_text(NetProtocol.Kind.HELLO, {"key": NetProtocol.argument("key"), "people": room.members.size(), "slow": slow}), true)


## In the log, with the room it is about.
func _say(text: String) -> void:
	print("[%s] %s" % [room.code, text] if not room.code.is_empty() else text)


## The game being played, null between games and in the room.
func director() -> MatchDirector:
	return playlist.director if is_instance_valid(playlist) and is_instance_valid(playlist.director) else null


func _physics_process(delta: float) -> void:
	# Catching up, several steps run before _process: none of their states is left out.
	_recorder.step(delta)
	_send_due()
	_note_places()
	_tick += 1
	_clock += delta
	_second += delta
	if _second >= 1.0:
		_second = 0.0
		for guest: Guest in _guests.values():
			guest.commands = 0
			guest.lost = guest.control.loss.share()
			if guest.seat > 0:
				_mind(guest)
			if guest.seat == 0 and not guest.refused and _clock - guest.joined > HELLO_SECONDS:
				_refuse(guest, "沒有收到加入要求")
	_take_in()
	for guest: Guest in _guests.values():
		guest.control.advance(_tick)
	if _over_left > 0.0:
		_over_left -= delta
		if _over_left <= 0.0:
			_go_on("next")
	_state_due = _state_due or (director() != null and _tick % NetProtocol.STATE_EVERY == 0)
	_watch_pace()
	if not _report_path.is_empty() and director() != null and _tick % 120 == 0:
		_work.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))


func _take_in() -> void:
	_peer.poll()
	while _peer.get_available_packet_count() > 0:
		var from: int = _peer.get_packet_peer()
		_read(from, _peer.get_packet())


## The line of someone here, null when it is gone.
func line_of(guest: Guest) -> ENetPacketPeer:
	return _peer.get_peer(guest.peer)


## Right after the physics step, not at the start of the next one: the state then already shows what a command that
## came just before the step did, 8 ms earlier (T-729).
func _process(_delta: float) -> void:
	_send_due()
	_recorder.worked()


func _send_due() -> void:
	if _state_due and director() != null:
		_send_state()
	_state_due = false


## A machine that is too slow runs the match in slow motion for everyone; the log says so (T-722).
func _watch_pace() -> void:
	if director() == null:
		_pace_from = 0
		return
	if _pace_from == 0:
		_pace_from = Time.get_ticks_usec()
		_pace_steps = 0
		_pace_worst = 0.0
	_pace_steps += 1
	_pace_worst = maxf(_pace_worst, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
	var passed: float = (Time.get_ticks_usec() - _pace_from) / 1000000.0
	if passed < PACE_SECONDS:
		return
	var wanted: int = Engine.physics_ticks_per_second
	var rate: float = (_pace_steps - 1) / passed
	_say("%s：每秒 %.0f 步（應為 %d），最慢一步 %.1f 毫秒" % ["運算正常" if rate > wanted * 0.97 else "主機太慢，請換更快的機型", rate, wanted, _pace_worst * 1000.0])
	if rate < wanted * 0.9:
		_tell_lobby(true)
	_pace_from = 0


# ---- the room ----------------------------------------------------------------------------------------------

func _on_connected(peer: int) -> void:
	var guest: Guest = Guest.new()
	guest.peer = peer
	guest.joined = _clock
	var line: ENetPacketPeer = _peer.get_peer(peer)
	if line != null:
		line.set_timeout(32, NetProtocol.NEAR_GONE_FROM, NetProtocol.NEAR_GONE_AT_LAST)   # until it has a place
		# ENet throws unreliable packets away itself, both ways, once the round trip varies: never slow down (T-739).
		line.throttle_configure(5000, 2, 0)
	_guests[peer] = guest


func _read(from: int, data: PackedByteArray) -> void:
	var guest: Guest = _guests.get(from)
	if guest == null or guest.refused or data.is_empty():
		return
	guest.commands += 1
	guest.heard = _clock
	if guest.commands > FLOOD:
		_refuse(guest, "送出的資料太多")
		return
	if guest.commands > MAX_COMMANDS:
		return
	match data[0]:
		NetProtocol.Kind.INPUT:
			var command: NetProtocol.Command = NetProtocol.read_command(data)
			if command != null and guest.seat > 0:
				_recorder.input(guest, data)
				guest.control.take(command, _tick)
		NetProtocol.Kind.TRACE:
			if guest.seat > 0:
				_recorder.trace(guest, data)
		NetProtocol.Kind.HELLO:
			if guest.seat == 0:
				_welcome(guest, NetProtocol.read_text(data))
		NetProtocol.Kind.COMMAND:
			if guest.seat > 0:
				var asked: Dictionary = NetProtocol.read_text(data)
				match str(asked.get("do", "")):
					"loaded":
						_recorder.loaded(guest.seat)
					"metrics":
						_recorder.take(guest, asked)
					_:
						_obey(guest, asked)


func _welcome(guest: Guest, hello: Dictionary) -> void:
	if str(hello.get("version")).to_float() != NetProtocol.VERSION:
		_refuse(guest, "遊戲版本不同，請更新後再加入")
		return
	if str(hello.get("want", "")) == "resume":
		_take_back(guest, str(hello.get("key", "")), str(hello.get("got", "0")).to_int())
		return
	var opens: bool = str(hello.get("want", "")) == "create"
	var rules: Dictionary = NetRules.clean_rules(hello.get("rules")) if opens else {}
	if opens and not room.members.is_empty():
		_refuse(guest, "伺服器上已經有一個房間，請用代碼加入")
		return
	if opens and not rules.has("games"):
		_refuse(guest, "選的模式不能線上玩")
		return
	if not opens:
		if room.members.is_empty() or PartyRoom.clean_code(str(hello.get("code", ""))) != room.code:
			_refuse(guest, "找不到這個房間，請確認代碼")
			return
		if room.locked:
			_refuse(guest, "房間已上鎖")
			return
		if room.phase != PartyRoom.Phase.LOBBY:
			_refuse(guest, "比賽進行中，等這一輪結束再加入")
			return
	if opens:
		room = PartyRoom.new()
		room.code = PartyRoom.clean_code(NetProtocol.argument("code"))
		if room.code.is_empty():
			room.code = PartyRoom.new_code()
		room.apply({"do": "rules", "rules": rules})
	var seat: int = 1
	while room.members.has(seat):
		seat += 1
	var name: String = NetProtocol.clean_name(hello.get("name", "") if hello.get("name") is String else "")
	if not room.apply({"do": "join", "seat": seat, "name": name if not name.is_empty() else "玩家 %d" % seat, "character": _character_id(hello.get("character"), seat)}):
		_refuse(guest, "房間已經滿了")
		return
	guest.seat = seat
	guest.key = Crypto.new().generate_random_bytes(16).hex_encode()
	_wait_long(guest)
	_send(guest.peer, NetProtocol.pack(NetProtocol.Kind.WELCOME, {"seat": seat, "key": guest.key, "room": room.state()}))
	_say("%s %s" % [_name_of(seat), "開了房間" if opens else "加入房間"])
	_tell_room()


func _wait_long(guest: Guest) -> void:
	var line: ENetPacketPeer = _peer.get_peer(guest.peer)
	if line != null:
		line.set_timeout(32, NetProtocol.GONE_LINE, NetProtocol.GONE_LINE)


## Once a second: tells the player that the server is there, and gives up one who has been silent for too long.
func _mind(guest: Guest) -> void:
	if _clock - guest.heard > NetProtocol.GONE_AT_LAST / 1000.0:
		var peer: int = guest.peer
		guest.timed_out = true
		_on_left(peer)
		_peer.disconnect_peer(peer, true)
		return
	while not guest.told.is_empty() and _clock - float(guest.told[0][0]) > KEEP_SECONDS:
		guest.told.pop_front()
		guest.let_go += 1
	_peer.set_target_peer(guest.peer)
	_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	_peer.transfer_channel = 1
	_peer.put_packet(PackedByteArray([NetProtocol.Kind.ALIVE]))


## A player is back on another line, after a hole in the old one: the same place, and what was said since the `got`th
## message (T-733).
func _take_back(caller: Guest, key: String, got: int) -> void:
	for guest: Guest in _guests.values():
		if key.is_empty() or guest.key != key or got < guest.let_go or got > guest.let_go + guest.told.size():
			continue
		var before: int = guest.peer
		_guests.erase(before)
		guest.peer = caller.peer
		guest.heard = _clock
		_guests[guest.peer] = guest
		_peer.disconnect_peer(before, true)
		_wait_long(guest)
		_recorder.came_back(guest, guest.told.size() - (got - guest.let_go))
		for said: Array in guest.told.slice(got - guest.let_go):
			_put(guest.peer, said[1])
		# What they changed meanwhile may not have arrived: this settles it.
		_send(guest.peer, NetProtocol.pack(NetProtocol.Kind.ROOM, room.state()))
		_say("%s 重新連上" % _name_of(guest.seat))
		return
	_recorder.turned_away("bad_key" if key.length() != 32 else "too_late")
	_refuse(caller, "離開太久，已不在房間裡")


func _character_id(asked: Variant, seat: int) -> String:
	var entry: CharacterEntry = ContentCatalog.character(StringName(str(asked).left(64)))
	var all: Array[CharacterEntry] = ContentCatalog.characters()
	return String(entry.character_id if entry != null else all[(seat - 1) % all.size()].character_id)


func _name_of(seat: int) -> String:
	return str(room.members.get(seat, {}).get("name", "?"))


## A request from someone in the room. Only the fields each one needs are passed on.
func _obey(guest: Guest, asked: Dictionary) -> void:
	if not NetRules.may(asked, guest.seat, room.host()):
		return
	var what: String = str(asked["do"])
	var command: Dictionary = {"do": what, "seat": guest.seat}
	match what:
		"next", "again", "back":
			_go_on(what)
			return
		"start":
			if not NetRules.why_not(room).is_empty():
				return
		"rules":
			command["rules"] = NetRules.clean_rules(asked.get("rules"))
			if (command["rules"] as Dictionary).is_empty():
				return
		"character":
			command["character"] = _character_id(asked.get("character"), guest.seat)
			var name: String = NetProtocol.clean_name(asked["name"]) if asked.get("name") is String else ""
			if not name.is_empty():
				command["name"] = name
		"title":
			command["title"] = NetProtocol.clean_name(asked.get("title", "")) if asked.get("title") is String else ""
		_:
			for key: String in ["team", "step", "on"]:
				if asked.get(key) is float or asked.get(key) is bool:
					command[key] = asked[key]
	var starts: bool = what == "start"
	if room.apply(command):
		_tell_room()
		if starts:
			_start()
	else:
		# Their screen showed it already: put it right.
		_send(guest.peer, NetProtocol.pack(NetProtocol.Kind.ROOM, room.state()))


func _tell_room() -> void:
	_tell_lobby()
	_tell_all(NetProtocol.pack(NetProtocol.Kind.ROOM, room.state()))


## Says why and ends the connection once that has arrived.
func _refuse(guest: Guest, reason: String) -> void:
	guest.refused = true
	_send(guest.peer, NetProtocol.pack(NetProtocol.Kind.REFUSED, {"reason": reason}))
	var line: ENetPacketPeer = _peer.get_peer(guest.peer)
	if line != null:
		line.peer_disconnect_later()


func _seated() -> Array[Guest]:
	var out: Array[Guest] = []
	for guest: Guest in _guests.values():
		if guest.seat > 0:
			out.append(guest)
	out.sort_custom(func(a: Guest, b: Guest) -> bool: return a.seat < b.seat)
	return out


## The match goes on: a computer player takes the place of someone who was playing. The next one is host if need be.
func _on_left(peer: int) -> void:
	var guest: Guest = _guests.get(peer)
	_guests.erase(peer)
	if guest == null or guest.seat == 0:
		return
	var name: String = _name_of(guest.seat)
	var played: bool = room.phase == PartyRoom.Phase.PLAY and int(room.members[guest.seat]["team"]) != PartyRoom.WATCH
	_say("%s 離開" % name)
	_recorder.left(guest, guest.timed_out, played and is_instance_valid(playlist))
	room.apply({"do": "leave", "seat": guest.seat, "stand_in": played})
	if room.members.is_empty():
		_end_match()
		_say("房間空了，已關閉")
		room = PartyRoom.new()
		if _lobby != null:
			get_tree().quit(NetLobby.ROOM_DONE)
		return
	if is_instance_valid(guest.actor):
		guest.actor.punch_hand = 0
		guest.actor.hindsight = Callable()
	if played:
		_hand_over(guest.seat)
	_tell_all(NetProtocol.pack(NetProtocol.Kind.NOTICE, {"text": "%s 離開了%s" % [name, "，由電腦接手" if played else ""]}))
	_tell_room()


## In this game and in the rest of the series a computer player goes on for `seat`, under the same name.
func _hand_over(seat: int) -> void:
	if not is_instance_valid(playlist):
		return
	var profiles: Array[Resource] = ContentCatalog.bots()
	var profile: BotProfile = profiles[seat % profiles.size()] as BotProfile if not profiles.is_empty() else null
	for index: int in playlist.players.size():
		if int(playlist.players[index]["seat"]) != seat:
			continue
		playlist.players[index]["seat"] = 0
		playlist.players[index]["profile"] = profile
		_cast[index]["name"] = "%s（電腦）" % _cast[index]["name"]
		_cast[index]["person"] = false
		if director() != null:
			director().take_over(director().teams.member(index + 1), profile)
			_event(NetProtocol.Event.TAKEN_OVER, [index + 1])


# ---- the match ---------------------------------------------------------------------------------------------

func _start() -> void:
	_setup = GameSetup.from_room(room)
	_over_left = -1.0
	_cast.clear()
	for guest: Guest in _seated():
		guest.control = NetControlSource.new()  # each match view counts its commands from the start
	_recorder.series_started()
	playlist = PlaylistManager.new()
	playlist.name = "Playlist"
	playlist.registry = _registry
	playlist.series = _setup.series
	playlist.shuffle = _setup.shuffle
	playlist.team_looks = _setup.looks.duplicate()
	playlist.pause_seconds = BETWEEN_SECONDS
	playlist.scores_path = ""   # the best co-op scores belong to each player's own machine
	playlist.auto_advance = _setup.series != GameSetup.COOP
	if _setup.length > 0:
		playlist.series_length = _setup.length
	playlist.games.assign(_setup.games)
	playlist.game_prepared.connect(_on_prepared)
	playlist.game_finished.connect(_on_game_finished)
	playlist.series_finished.connect(_on_series_finished)
	add_child(playlist)
	for player: Dictionary in _setup.players:
		playlist.add_player(int(player["seat"]), int(player["team"]))
		_cast.append({"name": _name_of(int(player["seat"])), "character": str(player["character"]), "person": true})
	var profiles: Array[Resource] = ContentCatalog.bots()
	for i: int in _setup.bots:
		playlist.add_bot(profiles[i % profiles.size()] as BotProfile if not profiles.is_empty() else null, _setup.bot_sides[i])
		_cast.append({"name": "電腦 %d" % (_cast.size() + 1), "character": _free_character(_cast.size()), "person": false})
	_say("比賽開始：%d 名玩家、%d 名電腦" % [_setup.players.size(), _setup.bots])
	if not playlist.start():
		_back_to_room()


## Told before anyone spawns, so the players know who is who when the first state comes.
func _on_prepared(what: MatchDirector) -> void:
	what.rule.start_countdown_seconds = COUNTDOWN
	if _time_limit > 0.0:
		what.rule.time_limit_seconds = _time_limit
	_recorder.prepared(what, str(playlist.current["mode"]), str(playlist.current["arena"]))
	what.member_spawned.connect(_on_spawned)
	_told.clear()
	_told_as.clear()
	_badges.clear()
	_enemies.clear()
	_line = ""
	_targets = []
	for zone: Node in get_tree().get_nodes_in_group(&"ai_avoid"):
		if zone is RailLine:
			(zone as RailLine).clear()
			if not (zone as RailLine).coming.is_connected(_on_train):
				(zone as RailLine).coming.connect(_on_train)
	var roster: Array[Dictionary] = []
	for member: TeamManager.Member in what.teams.members:
		roster.append({"member": member.id, "seat": member.seat, "team": member.team, "name": _cast[member.id - 1]["name"], "character": _cast[member.id - 1]["character"]})
	var game: Dictionary = playlist.current
	var fields: Dictionary = (game.get("rule", {}) as Dictionary).duplicate()
	fields["time_limit_seconds"] = what.rule.time_limit_seconds
	_recorder.tape_game(what, roster, fields)
	_tell_all(NetProtocol.pack(NetProtocol.Kind.START, {"game": {"mode": game["mode"], "arena": game["arena"], "team_mode": what.rule.team_mode, "rule": fields},
		"looks": Array(_setup.looks), "roster": roster}))


## Computer players and enemies take the characters no person wears, in turn.
func _free_character(number: int) -> String:
	var worn: Array = room.members.values().map(func(member: Dictionary) -> String: return str(member["character"]))
	var all: Array[CharacterEntry] = ContentCatalog.characters()
	var free: Array[CharacterEntry] = all.filter(func(entry: CharacterEntry) -> bool: return not worn.has(String(entry.character_id)))
	if free.is_empty():
		free = all
	return String(free[number % free.size()].character_id)


## Between two games: who won, and everyone's place so far. PlaylistManager goes on by itself.
func _on_game_finished(result: Dictionary) -> void:
	_recorder.finished(result)
	_tell_places.call_deferred(result)


func _on_series_finished(_result: Dictionary) -> void:
	playlist.auto_advance = false
	_over_left = LAST_SECONDS


func _tell_places(result: Dictionary) -> void:
	if not is_instance_valid(playlist):
		return
	var out: Dictionary = {"next": "下一場", "back": true}
	if _setup.series == GameSetup.COOP:
		_over_left = LAST_SECONDS
		var mode: CoopWavesMode = director().mode as CoopWavesMode if director() != null else null
		out["title"] = "過關！" if (result.get("winners", []) as Array).has(1) else "失敗"
		out["note"] = "%s共 %d 分" % ["撐到第 %d 波，" % maxi(mode.wave_number, 1) if mode != null else "", int((result.get("scores", {}) as Dictionary).get(1, 0))]
		out["places"] = _places(result.get("players", []), {}, 0)
		out["again"] = true
		if not _setup.has_next:
			out["next"] = "回到房間"
			out["back"] = false
	else:
		var last: bool = result.has("series")
		var winners: Array = [int(result["series"]["winner"])] if last else result.get("winners", []) as Array
		var won: PackedStringArray = []
		for team: Variant in winners:
			won.append(HudInGame.TEAM_WORDS[clampi(_setup.look_of(int(team)) - 1, 0, HudInGame.TEAM_WORDS.size() - 1)])
		var what: String = "平手" if won.is_empty() else "%s 獲勝" % "、".join(won)
		out["title"] = what + "！" if last else "第 %d 場　%s" % [int(result["game"]), what]
		out["note"] = "" if last or _setup.mixed else "先贏 %d 場的隊伍拿下勝利" % AwardCalc.team_series_target(playlist.series_length)
		out["places"] = _places(result["series"]["players"] if last else playlist.series_records(), result.get("totals", {}), winners[0] if last else 0)
		if last and not _setup.has_next:
			out["next"] = "回到房間"
			out["back"] = false
	out["seconds"] = LAST_SECONDS if _over_left > 0.0 else BETWEEN_SECONDS
	_tell_all(NetProtocol.pack(NetProtocol.Kind.RESULT, out))


## As GameSession._ranking(): the winners, then games won, then knock-outs; in co-op by points.
func _places(records: Array, totals: Dictionary, winner: int) -> Array[Dictionary]:
	var coop: bool = _setup.series == GameSetup.COOP
	var worth: Callable = func(record: Dictionary) -> Array:
		return [1 if int(record["team"]) == winner else 0, int(totals.get(int(record["team"]), 0)), int(record["score" if coop else "kills"])]
	var order: Array = records.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return worth.call(a) > worth.call(b) if worth.call(a) != worth.call(b) else int(a["id"]) < int(b["id"]))
	var out: Array[Dictionary] = []
	var place: int = 0
	for i: int in order.size():
		var record: Dictionary = order[i]
		if i == 0 or worth.call(record) != worth.call(order[i - 1]):
			place = i + 1
		var who: Dictionary = _cast[int(record["id"]) - 1]
		out.append({"name": who["name"], "character": who["character"], "person": who["person"], "place": place, "team": 0 if coop else _setup.look_of(int(record["team"])),
			"line": "%d 分" % int(record["score"]) if coop else "%d 勝・%d 擊倒" % [int(totals.get(int(record["team"]), 0)), int(record["kills"])]})
	return out


## After a game, by the clock or because the host does not want to wait: "next", "again" (the same co-op level) or
## "back" (to the room).
func _go_on(what: String) -> void:
	if director() == null or director().state != MatchDirector.State.RESULTS:
		return
	if what == "next" and _over_left < 0.0 and playlist.auto_advance:
		playlist.next_game()
	elif what == "back" or (what == "next" and not _setup.has_next) or (what == "again" and _setup.series != GameSetup.COOP):
		_back_to_room()
	else:
		_end_match()
		room.apply({"do": "finished", "again": true, "next": what == "next"})
		_tell_room()
		if room.phase == PartyRoom.Phase.PLAY:
			_start()


func _back_to_room() -> void:
	_end_match()
	_recorder.back_to_room()
	room.apply({"do": "finished", "again": false})
	_tell_room()


func _end_match() -> void:
	_over_left = -1.0
	if _recorder != null:
		_recorder.ended("everyone_left")
	_write_report()
	if is_instance_valid(playlist):
		playlist.stop()
		playlist.queue_free()
	playlist = null


## A person's character listens to the network, never to this machine's own keyboard. What the mode forbids stays
## forbidden (MatchDirector._restrict has wrapped the control already).
func _on_spawned(member: TeamManager.Member, actor: SpazBody) -> void:
	_recorder.spawned(member, actor)
	for guest: Guest in _guests.values():
		if guest.seat == member.seat and member.seat > 0:
			guest.actor = actor
			guest.control.actor = actor
			actor.hindsight = _seen_by.bind(guest)
			var movement: MovementComponent = actor.get_node(^"Movement") as MovementComponent
			var limits: MatchDirector.FilteredControl = movement.control as MatchDirector.FilteredControl
			movement.control = MatchDirector.FilteredControl.new(guest.control, limits.blocked) if limits != null else guest.control


func _id_of(node: Node) -> int:
	if not is_instance_valid(node):
		return 0
	if not node.has_meta(&"net_id"):
		_next_id = _next_id % 65535 + 1
		node.set_meta(&"net_id", _next_id)
	return int(node.get_meta(&"net_id"))


func state() -> NetProtocol.State:
	var out: NetProtocol.State = NetProtocol.State.new()
	out.tick = _tick
	var now: MatchDirector = director()
	out.phase = now.state
	out.phase_left = now.state_time_left()
	out.time_left = now.time_left()
	out.scores = now.scores()
	var here: Dictionary[int, bool] = {}
	for node: Node in _field(now):
		if node.is_queued_for_deletion():
			continue
		if node is SpazBody:
			if (node as SpazBody).parts.size() == NetProtocol.PARTS:
				out.characters[_id_of(node)] = _character(node as SpazBody)
			continue
		var spec: Dictionary = NetThings.describe(node)
		if spec.is_empty():
			continue
		var id: int = _id_of(node)
		here[id] = true
		if _told_as.get(id, {}) != spec:
			_told_as[id] = spec
			_event(NetProtocol.Event.THING, [id, spec])
		if NetThings.moves(spec):
			var thing: NetProtocol.Thing = NetProtocol.Thing.new()
			thing.id = id
			NetThings.read(node as Node3D, thing)
			out.things[id] = thing
	for id: int in _told_as.keys():
		if not here.has(id):
			if not NetThings.moves(_told_as[id]):
				_event(NetProtocol.Event.GONE, [id])
			_told_as.erase(id)
	_read_mode(now, out)
	return out


## Where characters and things stand in the tree: the match's own, the mode's and the powerup boxes.
func _field(now: MatchDirector) -> Array[Node]:
	var out: Array[Node] = now.actors_root().get_children()
	if is_instance_valid(now.mode):
		out.append_array(now.mode.get_children())
	var boxes: Node = now.get_node_or_null(^"Powerups")
	if boxes != null:
		out.append_array(boxes.get_children())
	return out


## The mode's line, what its arrows point at, and the seconds a held Keep Away flag still needs.
func _read_mode(now: MatchDirector, into: NetProtocol.State) -> void:
	if not is_instance_valid(now.mode):
		return
	if now.mode.hud_text() != _line:
		_line = now.mode.hud_text()
		_event(NetProtocol.Event.LINE, [_line])
	var marks: Array = []
	var targets: Dictionary[Node3D, Color] = now.mode.hud_targets()
	for node: Node3D in targets:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			marks.append([_id_of(node), targets[node]])
	if marks != _targets:
		_targets = marks
		_event(NetProtocol.Event.TARGETS, marks)
	var keep: KeepAwayMode = now.mode as KeepAwayMode
	if keep != null and is_instance_valid(keep.flag) and keep.holding_team != 0 and into.things.has(_id_of(keep.flag)):
		into.things[_id_of(keep.flag)].value = maxi(keep.rule.target_score - now.score(keep.holding_team), 0)
		into.things[_id_of(keep.flag)].mark = true


## An enemy of a co-op level belongs to nobody in the roster: its looks are told when it comes. Each kind of enemy
## keeps one character.
func _tell_enemy(body: SpazBody) -> void:
	var id: int = _id_of(body)
	if _told.has(id):
		return
	_told[id] = true
	var kind: String = String(body.name).get_slice("_", 0)
	if not _enemies.has(kind):
		_enemies[kind] = _free_character(_enemies.size())
	_event(NetProtocol.Event.THING, [id, {"kind": "enemy", "character": _enemies[kind], "color": body.body_color}])


func _character(body: SpazBody) -> NetProtocol.Character:
	var out: NetProtocol.Character = NetProtocol.Character.new()
	out.id = _id_of(body)
	if not body.has_meta(&"net_member"):
		var member: TeamManager.Member = director().teams.member_of(body)
		body.set_meta(&"net_member", member.id if member != null else 0)
	out.member = int(body.get_meta(&"net_member"))
	if out.member == 0:
		_tell_enemy(body)
	var ragdoll: RagdollComponent = body.get_node_or_null(^"Ragdoll") as RagdollComponent
	out.flags = (NetProtocol.DEAD if body.dead else 0) | (NetProtocol.FROZEN if body.frozen else 0) \
		| (NetProtocol.OUT if body.is_limp() or (ragdoll != null and ragdoll.is_out()) else 0) | (NetProtocol.FOOTING if body.is_on_floor() else 0)
	out.dead_age = body.dead_age
	var health: HealthComponent = body.get_node_or_null(^"Health") as HealthComponent
	if health != null and health.max_health() > 0.0:
		out.health = 0.0 if health.is_dead else health.current_health / health.max_health()
	var carry: CarryComponent = body.get_node_or_null(^"Carry") as CarryComponent
	var held: RigidBody3D = carry.held_body() if carry != null else null
	var other: SpazBody = SpazBody.of(held) if held != null else null
	if held != null:
		out.holds = _id_of(other if other != null else held)
		out.holds_part = maxi(other.parts.find(held), 0) if other != null else 0
	var status: StatusComponent = body.get_node_or_null(^"Status") as StatusComponent
	if status != null and health != null and health.max_health() > 0.0:
		out.shield = status.shield_points() / health.max_health()
		out.curse = status.curse_time_left()
		out.flags |= (NetProtocol.GLOVES if status.wears_gloves() else 0) | (NetProtocol.GLOVES_ENDING if status.gloves_ending() else 0) \
			| (NetProtocol.FAST if status.speed_multiplier() > 1.0 else 0)
	var badge: RaceBadge = body.get_node_or_null(^"RaceBadge") as RaceBadge
	if badge != null and badge.text != _badges.get(out.id, ""):
		_badges[out.id] = badge.text
		_event(NetProtocol.Event.BADGE, [out.id, badge.text])
	for part: RigidBody3D in body.parts:
		out.poses.append(NetThings.place(part))
	return out


func _hand(guest: Guest) -> int:
	var carry: CarryComponent = guest.actor.get_node_or_null(^"Carry") as CarryComponent if is_instance_valid(guest.actor) else null
	return NetProtocol.hand_of(carry.bombs_left(), maxi(NetThings.BOMBS.find(carry.next_bomb().resource_path), 0)) if carry != null else 0


func _send_state() -> void:
	var now: NetProtocol.State = state()
	_state_number += 1
	var head: PackedByteArray = NetProtocol.pack_head(now)
	var things: PackedByteArray = NetProtocol.pack_things(now)
	var bodies: Dictionary[int, PackedByteArray] = {}
	for id: int in now.characters:
		bodies[id] = NetProtocol.pack_character(now.characters[id])
	_recorder.state(head, bodies, things)
	for guest: Guest in _seated():
		var own: NetProtocol.Character = now.characters.get(_id_of(guest.actor)) if is_instance_valid(guest.actor) else null
		var due: Array[PackedByteArray] = []
		var skipped: PackedInt32Array = []
		for id: int in now.characters:
			if NetProtocol.is_due(now.characters[id], own, _state_number):
				due.append(bodies[id])
			else:
				skipped.append(id)
		var packed: PackedByteArray = NetProtocol.join_state(head, due, skipped, things)
		_peer.set_target_peer(guest.peer)
		# Not ordered: one that comes late still fills its place in the picture (T-739).
		_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
		_peer.transfer_channel = 1
		_peer.put_packet(NetProtocol.address(packed, maxi(guest.control.cursor, 0) & 0xffff, _hand(guest), guest.lost))
		_sent += packed.size()
		guest.sent += packed.size()


# ---- a fair chance on a long line (T-736) ----------------------------------------------------------------------

func _note_places() -> void:
	if director() == null:
		_trail.clear()
		return
	for id: int in _trail.keys():
		if not is_instance_id_valid(id):
			_trail.erase(id)
	for node: Node in director().actors_root().get_children():
		var body: SpazBody = node as SpazBody
		if body == null or body.parts.is_empty():
			continue
		var places: Dictionary = _trail.get_or_add(body.get_instance_id(), {})
		places[_tick] = NetThings.place(body.torso()).origin
		places.erase(_tick - BACK_STEPS - 2)


## Who `guest` saw elsewhere than they are, and how far from here (SpazBody.hindsight).
func _seen_by(guest: Guest) -> Dictionary:
	var out: Dictionary = {}
	var steps: int = mini(guest.control.sees_back(_tick), BACK_STEPS)
	if steps <= 0 or not is_instance_valid(guest.actor):
		return out
	for id: int in _trail:
		var body: SpazBody = instance_from_id(id) as SpazBody
		if body == null or body == guest.actor or not body.is_inside_tree() or _hold_each_other(body, guest.actor):
			continue
		var places: Dictionary = _trail[id]
		if not places.has(_tick - 1) or not places.has(_tick - 1 - steps):
			continue
		var off: Vector3 = places[_tick - 1 - steps] - places[_tick - 1]
		if off.is_finite() and off.length() > 0.02 and off.length() < BACK_METRES:
			out[body] = off
	return out


static func _hold_each_other(a: SpazBody, b: SpazBody) -> bool:
	for pair: Array in [[a, b], [b, a]]:
		var carry: CarryComponent = (pair[0] as SpazBody).get_node_or_null(^"Carry") as CarryComponent
		if carry != null and carry.held_body() != null and SpazBody.of(carry.held_body()) == pair[1]:
			return true
	return false


## A bomb just thrown flies `steps` physics steps at once, up to the first thing in its way. Returns how many it did.
static func send_ahead(bomb: BombBase, steps: int, thrower: SpazBody) -> int:
	var node: CollisionShape3D = bomb.get_node_or_null(^"Collision") as CollisionShape3D
	if steps <= 0 or node == null or node.shape == null or bomb.freeze:
		return 0
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = node.shape
	query.collision_mask = bomb.collision_mask
	var out: Array[RID] = thrower.rids()
	out.append(bomb.get_rid())
	query.exclude = out
	var at: Transform3D = NetThings.place(bomb)
	var speed: Vector3 = bomb.linear_velocity
	var pull: Vector3 = bomb.get_gravity()
	if pull == Vector3.ZERO:
		pull = Vector3.DOWN * float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)) * bomb.gravity_scale
	if not at.is_finite() or not speed.is_finite() or not pull.is_finite():
		return 0
	var done: int = 0
	while done < steps:
		var some: int = mini(3, steps - done)
		var way: Vector3 = Vector3.ZERO
		var then: Vector3 = speed
		for i: int in some:
			then += pull / 120.0
			way += then / 120.0
		query.transform = at
		query.motion = way
		var free: PackedFloat32Array = bomb.get_world_3d().direct_space_state.cast_motion(query)
		if free.is_empty() or free[0] < 1.0:
			break
		at.origin += way
		speed = then
		done += some
	if done > 0:
		bomb.global_transform = at
		PhysicsServer3D.body_set_state(bomb.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, at)
		bomb.linear_velocity = speed
	return done


func _send(peer: int, data: PackedByteArray) -> void:
	var guest: Guest = _guests.get(peer)
	if guest != null and guest.seat > 0:
		guest.told.append([_clock, data])
	_put(peer, data)


func _put(peer: int, data: PackedByteArray) -> void:
	_peer.set_target_peer(peer)
	_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	_peer.transfer_channel = 0
	_peer.put_packet(data)
	_sent += data.size()
	if _guests.has(peer):
		_guests[peer].sent += data.size()


func _tell_all(data: PackedByteArray) -> void:
	for guest: Guest in _seated():
		_send(guest.peer, data)


# ---- what happened (for sound, effects and the camera) -------------------------------------------------------

func _event(kind: NetProtocol.Event, values: Array) -> void:
	if director() != null:
		var data: PackedByteArray = NetProtocol.pack(NetProtocol.Kind.EVENT, [_tick, kind, values])
		_recorder.event(data)
		_tell_all(data)


func _on_explosion(at: Vector3, radius: float) -> void:
	_event(NetProtocol.Event.EXPLOSION, [at, radius, String(EventBus.explosion_effect)])


func _on_damaged(entity: Node3D, damage: float, stun: float, source: Node3D, weapon: StringName) -> void:
	if entity is SpazBody:
		_event(NetProtocol.Event.DAMAGE, [_id_of(entity), damage, stun, _id_of(source) if source is SpazBody else 0, String(weapon)])


func _on_punch(who: Node3D) -> void:
	_event(NetProtocol.Event.PUNCH, [_id_of(who), who is SpazBody and (who as SpazBody).punches_right()])


func _on_jump(who: Node3D) -> void:
	_event(NetProtocol.Event.JUMP, [_id_of(who)])


func _on_land(who: Node3D, speed: float) -> void:
	_event(NetProtocol.Event.LAND, [_id_of(who), speed])


func _on_throw(who: Node3D, body: Node3D, velocity: Vector3) -> void:
	var thrown: Node3D = SpazBody.of(body) if SpazBody.of(body) != null else body
	var values: Array = [_id_of(who), _id_of(thrown), velocity]
	for guest: Guest in _guests.values():
		if is_instance_valid(guest.actor) and guest.actor == who and body is BombBase:
			var from: Vector3 = NetThings.place(body).origin
			@warning_ignore("integer_division")
			var steps: int = send_ahead(body as BombBase, mini(guest.control.ago(_tick) / 2, AHEAD_STEPS), guest.actor)
			if steps > 0:
				values.append_array([steps, NetThings.place(body).origin - from])
	_event(NetProtocol.Event.THROW, values)


func _on_died(who: Node3D, killer: Node3D) -> void:
	_event(NetProtocol.Event.DIED, [_id_of(who), _id_of(killer)])


func _on_round(number: int) -> void:
	_event(NetProtocol.Event.ROUND_START, [number])


func _on_round_end(winners: Array[int]) -> void:
	_event(NetProtocol.Event.ROUND_END, [Array(winners)])


func _on_pickup(who: Node3D, powerup: StringName) -> void:
	_event(NetProtocol.Event.PICKUP, [_id_of(who), String(powerup)])


func _on_frozen(who: Node3D, seconds: float) -> void:
	_event(NetProtocol.Event.FROZEN, [_id_of(who), seconds])


func _on_shattered(who: Node3D) -> void:
	_event(NetProtocol.Event.SHATTERED, [_id_of(who)])


func _on_goal(team: int, ball: Node3D) -> void:
	_event(NetProtocol.Event.GOAL, [team, _id_of(ball)])


func _on_fell(who: Node3D) -> void:
	if who is SpazBody:
		_event(NetProtocol.Event.FELL, [_id_of(who)])


func _on_train(track: int, way: float, delay: float) -> void:
	_event(NetProtocol.Event.TRAIN, [track, way, delay])


## For the test: how long a physics step takes and how much was sent.
func _write_report() -> void:
	if _report_path.is_empty() or _work.is_empty():
		return
	var sorted: PackedFloat32Array = _work.duplicate()
	sorted.sort()
	var file: FileAccess = FileAccess.open(_report_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"seconds": _clock, "bytes": _sent, "step_ms_middle": sorted[sorted.size() / 2] * 1000.0,
			"step_ms": Array(_work).map(func(s: float) -> float: return snappedf(s * 1000.0, 0.1))}))
