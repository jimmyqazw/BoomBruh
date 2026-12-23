extends NetClient
## A player without hands for test_net: walks, punches and throws bombs by itself, and writes down what it was shown.
## The one with --make opens the room, writes its code to --code-file and starts when --people are in; the others wait
## for that file and join.
##   -- --host=<address> --report=<file> --code-file=<file> [--make] [--people=2] [--seconds=14] [--keys] [--cheat]
##      [--mode=<title,title>] [--after=next|again|back] [--bots=<number>] [--length=1] [--still] [--shot=<png>] [--shots=<folder> --every=<s>]

var _pilot: ScriptedControlSource = ScriptedControlSource.new()
var _age: float = 0.0
var _next_press: float = 0.5
var _turn: int = 0
var _seen: Dictionary[String, int] = {}
var _damage: Array = []
var _blasts: int = 0
var _punches: int = 0
var _walked: float = 0.0
var _was: Vector3 = Vector3.ZERO
var _was_body: int = 0
## Fastest its own character moved on the screen, and in the states themselves (m/s).
var _drawn_speed: float = 0.0
var _true_speed: float = 0.0
var _was_shown: float = 0.0
var _before: NetProtocol.State
var _bodies_moving: int = 0
var _last_shown: float = -1.0
var _back: int = 0
## Every kind of thing, event and enemy it was shown.
var _kinds: Dictionary[String, int] = {}
var _lines: Dictionary[String, int] = {}
var _titles: Array[String] = []
var _most_people: int = 0
var _taken_over: int = 0
var _trains: int = 0
var _tags: float = 0.0
var _next_shot: float = 0.0
var _shot_number: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	if NetProtocol.argument("keys") != "true":
		source = _pilot
	service = NetRoomService.new()
	add_child(service)
	SaveManager.load_save("user://net_probe_%d.json" % OS.get_process_id())   # not the player's own
	SaveManager.set_setting(NetRoomService.ADDRESS_KEY, NetProtocol.argument("host", "127.0.0.1") + ":" + NetProtocol.argument("port", str(NetProtocol.PORT)))
	service.join_failed.connect(_failed)
	service.dropped.connect(_failed)
	service.entered.connect(_on_entered)
	service.changed.connect(_on_room)
	var device: StringName = JoinLobby.default_device()
	if NetProtocol.argument("make") == "true":
		service.create_online({"picks": {"modes": NetProtocol.argument("mode", "死鬥").uri_decode().split(","), "arenas": NetProtocol.argument("arena", "football").split(",")}, "length": NetProtocol.argument("length", "1").to_int()}, device)
	else:
		var path: String = NetProtocol.argument("code-file")
		while not FileAccess.file_exists(path) or FileAccess.get_file_as_string(path).length() < PartyRoom.CODE_LENGTH:
			await get_tree().create_timer(0.1).timeout
		service.join_room(FileAccess.get_file_as_string(path), device)
	super()
	EventBus.punch_thrown.connect(func(who: Node3D) -> void: _punches += int(_mirror.teams.member_of(who) != null and _mirror.teams.member_of(who).seat == seat))
	EventBus.explosion_occurred.connect(func(_at: Vector3, _radius: float) -> void: _blasts += 1)
	EventBus.entity_damaged.connect(func(_e: Node3D, amount: float, _s: float, _c: Node3D, weapon: StringName) -> void: _damage.append([snappedf(amount, 0.01), String(weapon)]))


func _on_entered() -> void:
	seat = service.seat
	_age = 0.0
	if not service.link.got.is_connected(_read):   # the lobby sent us on to the room's own port
		service.link.got.connect(_read)
	if NetProtocol.argument("make") == "true":
		var file: FileAccess = FileAccess.open(NetProtocol.argument("code-file"), FileAccess.WRITE)
		file.store_string(service.room.code)
		file.close()


func _on_room() -> void:
	if NetProtocol.argument("make") == "true" and service.room.phase == PartyRoom.Phase.LOBBY and _mirror == null \
			and service.room.players() >= NetProtocol.argument("people", "2").to_int():
		for i: int in NetProtocol.argument("bots", "0").to_int() if service.room.round_number == 0 and service.room.bot_total() == 0 and not service.room.coop_only() else 0:
			service.send({"do": "bot", "team": 1 + i % 2, "step": 1})
		service.send.call_deferred({"do": "start", "seat": seat})


## The one who made the room does not wait for the clock between games.
func _show_places(what: Dictionary) -> void:
	super(what)
	_titles.append(str(what.get("title", "")))
	if NetProtocol.argument("make") == "true":
		get_tree().create_timer(2.0).timeout.connect(func() -> void:
			if service.is_online():
				service.send({"do": NetProtocol.argument("after", "next")}))


func _play(kind: NetProtocol.Event, values: Array) -> void:
	super(kind, values)
	var said: String = str(NetProtocol.Event.find_key(kind))
	_kinds[said] = _kinds.get(said, 0) + 1
	if kind == NetProtocol.Event.THING:
		var what: String = "%s%s" % [values[1]["kind"], values[1].get("look", "")]
		_kinds[what] = _kinds.get(what, 0) + 1
	elif kind == NetProtocol.Event.LINE:
		_lines[str(values[0])] = 1
	elif kind == NetProtocol.Event.TAKEN_OVER:
		_taken_over += 1


func _watch() -> void:
	_most_people = maxi(_most_people, _puppets.size())
	if is_instance_valid(_rail):
		_trains = maxi(_trains, _rail.trains_run)
	for puppet: NetPuppet in _puppets.values():
		if is_instance_valid(puppet):
			_tags = maxf(_tags, (puppet.get_node(^"Status") as StatusComponent).shield_points())
			_kinds["holding a flag"] = _kinds.get("holding a flag", 0) + int(puppet.visual != null and puppet.visual.grip_body is GameFlag)
	var folder: String = NetProtocol.argument("shots")
	if not folder.is_empty() and _mirror != null and _age >= _next_shot:
		_next_shot = _age + NetProtocol.argument("every", "4").to_float()
		_shot_number += 1
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("%s/%s_%02d.png" % [folder, NetProtocol.argument("report").get_file().get_basename(), _shot_number])


func _failed(reason: String) -> void:
	print("PROBE ", reason)
	_finish()


func state_taken(state: NetProtocol.State) -> void:
	_seen[str(state.tick)] = hash(NetProtocol.address(NetProtocol.pack_state(state), 0))
	if _before != null and state.tick > _before.tick:
		for id: int in state.characters:
			if _before.characters.has(id) and state.characters[id].member == seat:
				var moved: float = state.characters[id].poses[NetProtocol.TORSO].origin.distance_to(_before.characters[id].poses[NetProtocol.TORSO].origin)
				_true_speed = maxf(_true_speed, moved / ((state.tick - _before.tick) * TICK))
	_before = state


func _physics_process(delta: float) -> void:
	super(delta)
	_age += delta
	_watch()
	if _shown >= 0.0 and _shown < _last_shown and _last_shown > 0.0:
		_back += 1
	_last_shown = _shown
	if _mirror != null and NetProtocol.argument("still") != "true":
		var mine: Array = _mirror.teams.members.filter(func(m: TeamManager.Member) -> bool: return m.seat == seat)
		var me: TeamManager.Member = mine[0] if not mine.is_empty() else null
		var body: SpazBody = me.actor() if me != null else null
		if body != null and not body.parts.is_empty():
			var at: Vector3 = body.torso().global_position
			if body.get_instance_id() == _was_body and at.distance_to(_was) < 1.0:
				_walked += at.distance_to(_was)
				if _shown > _was_shown:
					_drawn_speed = maxf(_drawn_speed, at.distance_to(_was) / (_shown - _was_shown))
			_was = at
			_was_body = body.get_instance_id()
			_was_shown = _shown
			for part: RigidBody3D in body.parts:
				_bodies_moving += int(not part.freeze or part.collision_layer != 0)
			var other: TeamManager.Member = _mirror.teams.members[me.id % _mirror.teams.members.size()]
			var to: Vector3 = other.actor().global_position - at if other.actor() != null else -at
			_pilot.set_move(Vector2(to.x, to.z).normalized() if Vector2(to.x, to.z).length() > 0.7 else Vector2.ZERO)
			_pilot.set_run(1.0 if fmod(_age, 4.0) < 2.0 else 0.0)
		if _age >= _next_press:
			_next_press = _age + 0.45
			var action: StringName = [ControlSource.PUNCH, ControlSource.BOMB, ControlSource.PUNCH, ControlSource.PUNCH, ControlSource.JUMP][_turn % 5]
			if source == _pilot:
				_pilot.press(action)
			else:
				_strike(action)
			_turn += 1
	if NetProtocol.argument("cheat") == "true" and seat > 0 and _count % 60 == 0:
		_cheat()
	if _age >= NetProtocol.argument("seconds", "14").to_float():
		_finish()


## Real key events, as from the keyboard: walks left and right, and taps `action`.
func _strike(action: StringName) -> void:
	for side: String in ["left", "right"]:
		var walk: InputEvent = InputMap.action_get_events("p1_move_" + side)[0].duplicate()
		walk.set("pressed", (side == "left") == (_turn % 8 < 4))
		Input.parse_input_event(walk)
	var key: InputEvent = InputMap.action_get_events("p1_" + String(action))[0]
	for down: bool in [true, false]:
		var event: InputEvent = key.duplicate()
		event.set("pressed", down)
		Input.parse_input_event(event)


## What a dishonest client could try: rubbish, broken lengths, far too many commands, and server messages.
func _cheat() -> void:
	var rubbish: PackedByteArray = []
	for i: int in _rng.randi_range(0, 40):
		rubbish.append(_rng.randi_range(0, 255))
	for data: PackedByteArray in [rubbish, PackedByteArray([2, 1, 2]), PackedByteArray([1, 255, 255, 255, 255, 9]),
			NetProtocol.pack(NetProtocol.Kind.EVENT, [0, 1, [Vector3.ZERO, 999.0]]), NetProtocol.pack_text(NetProtocol.Kind.HELLO, {"version": "x"}),
			NetProtocol.pack_text(NetProtocol.Kind.COMMAND, {"do": "start", "seat": 1}), NetProtocol.pack_text(NetProtocol.Kind.COMMAND, {"do": "finished"}),
			NetProtocol.pack_text(NetProtocol.Kind.COMMAND, {"do": "leave", "seat": 1}), NetProtocol.pack_text(NetProtocol.Kind.COMMAND, {"do": "team", "seat": 1, "team": 4})]:
		if not data.is_empty():
			service.link.send(data, false)


func _finish() -> void:
	set_physics_process(false)
	var shot: String = NetProtocol.argument("shot")
	if not shot.is_empty():
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shot)
	var trips: PackedFloat32Array = round_trips.duplicate()
	trips.sort()
	DirAccess.remove_absolute(ProjectSettings.globalize_path("user://net_probe_%d.json" % OS.get_process_id()))
	var file: FileAccess = FileAccess.open(NetProtocol.argument("report"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"seat": seat,  "states": _seen, "damage": _damage, "blasts": _blasts, "punches": _punches, "walked": _walked,
		"drawn_speed": _drawn_speed, "true_speed": _true_speed, "loose_bodies": _bodies_moving, "back": _back, "behind": _behind,
		"kinds": _kinds, "lines": _lines.keys(), "titles": _titles, "most_people": _most_people, "taken_over": _taken_over, "trains": _trains, "shield": _tags, "phase": _mirror.state if _mirror != null else -1,
		"trip": trips[trips.size() / 2] if not trips.is_empty() else -1.0}))
	file.close()
	get_tree().quit()
