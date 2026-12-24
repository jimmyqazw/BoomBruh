extends Node
## T-905: the packing on its own, then a real server and two players as three programs: both must be shown the same
## match, a client must have no say but its buttons, and a poor connection must stay playable.
##   godot --headless --path . res://tests/test_net.tscn [-- --server-pack=/path/server.pck]   (the packed server, T-722)

const PORT: int = 43391
const SECONDS: float = 14.0

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	_commands()
	_states()
	_rules()
	await _match()
	print("T-905 NET %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL: " + what)


func _commands() -> void:
	var command: NetProtocol.Command = NetProtocol.Command.new()
	command.number = 65535
	command.move = Vector2(900.0, 0.0)
	command.run = 50.0
	command.held = 8
	command.presses = [255, 1, 2, 3]
	var back: NetProtocol.Command = NetProtocol.read_command(NetProtocol.pack_command(command))
	_check(back != null and back.move.length() <= 1.001 and back.run <= 1.0 and back.held == 8 and back.presses == command.presses, "a command comes back, never stronger than full tilt")
	var raw: PackedByteArray = NetProtocol.pack_command(command)
	raw.encode_s8(3, -128)
	raw.encode_s8(4, -128)
	_check(NetProtocol.read_command(raw).move.length() <= 1.001, "a forged stick is not faster")
	_check(NetProtocol.read_command(raw.slice(0, 9)) == null and NetProtocol.read_command([]) == null, "a cut command is dropped")
	_check(NetProtocol.read_text(NetProtocol.pack_text(NetProtocol.Kind.HELLO, {"name": "小明 +"})).get("name", "") == "小明 +" and NetProtocol.read_text([1, 123, 255, 0]).is_empty(), "a hello is read, rubbish is not")
	_check(NetProtocol.newer(1, 65535) and not NetProtocol.newer(65535, 1) and not NetProtocol.newer(5, 5), "numbers go on after 65535")
	var control: NetControlSource = NetControlSource.new()
	var pressed: Array[StringName] = []
	control.action_pressed.connect(func(action: StringName) -> void: pressed.append(action))
	command.number = 1
	control.take(command)
	var next: NetProtocol.Command = NetProtocol.Command.new()
	next.number = 4
	next.move = Vector2.RIGHT
	next.presses = [255, 9, 2, 3]
	_check(control.take(next) and pressed == [ControlSource.PUNCH], "a press in a lost packet arrives with the next, once however far the count jumps")
	_check(not control.take(command) and not control.take(next) and pressed.size() == 1, "an old or repeated command does nothing")
	control.wait(0.6)
	_check(control.move_vector() == Vector2.ZERO, "a silent player stops")


func _states() -> void:
	var state: NetProtocol.State = NetProtocol.State.new()
	state.tick = 123456
	state.scores = {1: 3, 2: -2}
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	for id: int in range(1, 9):
		var who: NetProtocol.Character = NetProtocol.Character.new()
		who.id = id
		who.member = id
		var centre: Vector3 = Vector3(rng.randf_range(-30, 30), rng.randf_range(-5, 9), rng.randf_range(-30, 30))
		for part: int in NetProtocol.PARTS:
			var turn: Quaternion = Quaternion(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
			who.poses.append(Transform3D(Basis(turn), centre if part == NetProtocol.TORSO else centre + Vector3(rng.randf(), rng.randf(), rng.randf())))
		state.characters[id] = who
	state.characters[3].shield = 0.5
	state.characters[3].curse = 4.0
	var bomb: NetProtocol.Thing = NetProtocol.Thing.new()
	bomb.id = 40
	bomb.value = 2500
	bomb.mark = true
	bomb.pose = Transform3D(Basis(Vector3.UP, 1.0), Vector3(1, 2, 3))
	state.things[40] = bomb
	var packed: PackedByteArray = NetProtocol.address(NetProtocol.pack_state(state), 77)
	var back: NetProtocol.State = NetProtocol.read_state(packed)
	var off: float = 0.0
	var turned: float = 0.0
	for id: int in state.characters:
		for part: int in NetProtocol.PARTS:
			var a: Transform3D = state.characters[id].poses[part]
			var b: Transform3D = back.characters[id].poses[part]
			off = maxf(off, a.origin.distance_to(b.origin))
			turned = maxf(turned, a.basis.get_rotation_quaternion().angle_to(b.basis.get_rotation_quaternion()))
	_check(back.tick == 123456 and back.answered == 77 and back.scores == state.scores and back.things[40].pose.origin.is_equal_approx(bomb.pose.origin) and back.things[40].value == 2500 and back.things[40].mark
		and absf(back.characters[3].shield - 0.5) < 0.01 and absf(back.characters[3].curse - 4.0) < 0.1, "a state comes back")
	_check(off < 0.001 and turned < 0.002, "poses are kept within a millimetre and a tenth of a degree (%f m, %f rad)" % [off, turned])
	state.characters[2].poses[0].origin = state.characters[2].poses[NetProtocol.TORSO].origin + Vector3(-6.0, 3.0, 90.0)
	state.characters[2].flags = NetProtocol.DEAD | NetProtocol.OUT
	var apart: NetProtocol.State = NetProtocol.read_state(NetProtocol.pack_state(state))
	var flown: Vector3 = apart.characters[2].poses[0].origin - apart.characters[2].poses[NetProtocol.TORSO].origin
	_check(flown.distance_to(Vector3(-6.0, 3.0, 8.191)) < 0.003 and apart.characters[2].flags == state.characters[2].flags, "a body blown apart comes back, up to 8 m wide (%s)" % flown)
	var safe: bool = true
	for cut: int in range(0, packed.size(), 7):
		safe = safe and NetProtocol.read_state(packed.slice(0, cut)) == null
	_check(safe, "a cut state is dropped")
	_check(packed.size() <= NetProtocol.PACKET_BYTES, "eight players fit into one packet of the network (%d bytes)" % packed.size())
	_check(NetProtocol.read_state(NetProtocol.address(packed, 9, NetProtocol.hand_of(3, 4))).hand == 3 | 4 << 3, "the player's own hand comes along")
	var player: Node = MatchDirector.DEFAULT_PLAYER.instantiate()
	_check((player.get_node(^"Carry") as Node3D).position.is_equal_approx(NetGhost.HANDS_AT), "the ghost's hands are where the character's are")
	player.free()
	print("  8 characters: %d bytes a state, %.0f KB/s a player" % [packed.size(), packed.size() * 120.0 / NetProtocol.STATE_EVERY / 1024.0])


func _rules() -> void:
	var evil: Dictionary = NetRules.clean_rules({"games": [{"mode": "res://project.godot"}], "length": 5000.0, "epic": true, "shuffle": "x"})
	_check(evil == {"length": 99}, "games, slow motion and nonsense from a client are not taken (%s)" % str(evil))
	_check(NetRules.clean_rules({"picks": {"modes": ["沒有這個"], "arenas": ["football"]}}).is_empty() and NetRules.clean_rules({"picks": 4}).is_empty() and NetRules.clean_rules(null).is_empty(), "an unknown mode makes no room")
	var every: int = 0
	for mode: Dictionary in GameSetup.all_modes():
		for arena: Dictionary in mode["games"]:
			every += 1
			_check((NetRules.clean_rules({"picks": {"modes": [mode["title"]], "arenas": [str(arena["arena"])]}}).get("games", []) as Array).size() == 1, "%s on %s can be played online" % [mode["title"], arena["arena"]])
	print("  %d games" % every)
	var made: Dictionary = NetRules.clean_rules({"picks": {"modes": ["死鬥", "淘汰賽"], "arenas": ["football", "rail", "rampage"]}})
	_check((made.get("games", []) as Array).size() == 6, "ticks make the games")
	_check(not NetRules.may({"do": "start"}, 2, 1) and NetRules.may({"do": "start"}, 1, 1) and not NetRules.may({"do": "team", "seat": 1}, 2, 1) and not NetRules.may({"do": "clear"}, 1, 1) and not NetRules.may({"do": "finished"}, 1, 1), "only the host starts, everyone moves only themselves")
	_check(NetRoomService.read_address(" 34.80.1.2 ") == ["34.80.1.2", NetProtocol.PORT] and NetRoomService.read_address("a.example.com:5000") == ["a.example.com", 5000] and NetRoomService.read_address("a b").is_empty() and NetRoomService.read_address("x:99999").is_empty() and NetRoomService.read_address("").is_empty(), "addresses")


func _match() -> void:
	var folder: String = ProjectSettings.globalize_path("user://net_test/")
	DirAccess.make_dir_recursive_absolute(folder)
	for file: String in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder + file)
	var server: int = _run("res://scenes/net/net_server.tscn", ["--report=" + folder + "server.json"], folder + "server.log")
	await get_tree().create_timer(3.0).timeout
	var good: int = _run("res://tests/net_probe.tscn", ["--report=" + folder + "good.json", "--seconds=%f" % SECONDS, "--keys", "--make", "--code-file=" + folder + "code"], folder + "good.log")
	var poor: int = _run("res://tests/net_probe.tscn", ["--report=" + folder + "poor.json", "--seconds=%f" % SECONDS, "--lag=80", "--jitter=15", "--loss=3", "--cheat", "--code-file=" + folder + "code"], folder + "poor.log")
	await _stranger()
	var left: float = SECONDS + 15.0
	while left > 0.0 and (OS.is_process_running(good) or OS.is_process_running(poor)):
		await get_tree().create_timer(0.25).timeout
		left -= 0.25
	await get_tree().create_timer(1.0).timeout
	_check(OS.is_process_running(server), "the server lives through rubbish and players leaving")
	for process: int in [good, poor, server]:
		if OS.is_process_running(process):
			OS.kill(process)
	var a: Dictionary = _report(folder + "good.json")
	var b: Dictionary = _report(folder + "poor.json")
	var s: Dictionary = _report(folder + "server.json")
	if a.is_empty() or b.is_empty() or s.is_empty():
		_check(false, "all three wrote a report")
		return
	var same: int = 0
	var different: int = 0
	for tick: String in a["states"]:
		if (b["states"] as Dictionary).has(tick):
			if a["states"][tick] == b["states"][tick]:
				same += 1
			else:
				different += 1
	_check(same > 200 and different == 0, "both are shown the same match (%d the same, %d different)" % [same, different])
	_check(int(a["seat"]) != int(b["seat"]) and int(a["seat"]) > 0 and int(b["seat"]) > 0, "each has a seat")
	_check(float(a["walked"]) > 1.0 and float(b["walked"]) > 1.0, "both can walk (%.1f m, %.1f m)" % [a["walked"], b["walked"]])
	_check(int(a["punches"]) > 2 and int(b["punches"]) > 2, "real key taps and pushed presses both reach the server (%d, %d punches)" % [a["punches"], b["punches"]])
	_check(absi(int(a["swings_seen"]) - int(a["punches"])) <= 1 and absi(int(b["swings_seen"]) - int(b["punches"])) <= 2, "a punch shown at the press is not shown again (%d of %d, %d of %d)" % [a["swings_seen"], a["punches"], b["swings_seen"], b["punches"]])
	_check(int(a["loose_bodies"]) == 0 and int(b["loose_bodies"]) == 0, "no physics runs in a client's characters")
	_check(int(a["blasts"]) > 0 and int(b["blasts"]) > 0 and not (a["damage"] as Array).is_empty(), "bombs and hits reach both (%d, %d blasts, %d hits)" % [a["blasts"], b["blasts"], (a["damage"] as Array).size()])
	_check(int(a["back"]) == 0 and int(b["back"]) == 0, "the shown time never runs back")
	_check([a, b].all(func(r: Dictionary) -> bool: return float(r["drawn_speed"]) <= float(r["true_speed"]) * 1.1 + 0.5), "no jumps: never drawn faster than it was (%.0f of %.0f, %.0f of %.0f m/s)" % [a["drawn_speed"], a["true_speed"], b["drawn_speed"], b["true_speed"]])
	_check(float(a["trip"]) > 0.0 and float(a["trip"]) < 0.06, "a button is answered fast on a good line (%.0f ms)" % (float(a["trip"]) * 1000.0))
	_check(float(b["trip"]) > 0.08 and float(b["trip"]) < 0.17, "the poor line adds only itself (%.0f ms)" % (float(b["trip"]) * 1000.0))
	for r: Dictionary in [a, b]:
		print("  own character ahead %.0f %% of the time, off by %.2f m in the middle, %.2f m at the 95th percentile, taken back %d times" % [r["led"] * 100.0, r["error"], r["error_high"], r["losses"]])
		_check(float(r["led"]) > 0.3 and float(r["error"]) >= 0.0 and float(r["error"]) < 0.25, "the own character goes ahead and stays with the server's")
	for r: Dictionary in [a, b]:
		print("  own bombs: %d pulled out at once, %d the server did not let, %d left over" % [r["pulled"], r["refused"], r["stuck"]])
		_check(int(r["pulled"]) > 0 and int(r["refused"]) <= 1 and int(r["stuck"]) == 0, "the own bombs are there at once and become the server's")
	print("  largest state %d bytes, two players" % maxi(int(a["largest"]), int(b["largest"])))
	print("  round trip %.0f / %.0f ms, shown %.0f / %.0f ms behind; server's longest step a second %.2f ms %s; %.0f KB/s for two" % [a["trip"] * 1000.0, b["trip"] * 1000.0,
		a["behind"] * 1000.0, b["behind"] * 1000.0, s["step_ms_middle"], s["step_ms"], float(s["bytes"]) / SECONDS / 1024.0])
	for log_name: String in ["server", "good", "poor"]:
		var text: String = FileAccess.get_file_as_string(folder + log_name + ".log")
		_check(not text.contains("SCRIPT ERROR") and not text.contains("Parse Error"), "%s ran without script errors" % log_name)


## Someone who never says hello and pours in rubbish.
func _stranger() -> void:
	var line: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
	line.create_client("127.0.0.1", PORT)
	var rubbish: PackedByteArray = [NetProtocol.Kind.HELLO]
	for i: int in 60:
		rubbish.append(randi_range(0, 255))
	var met: bool = false
	for frame: int in 300:
		await get_tree().process_frame
		line.poll()
		if line.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			met = true
			for i: int in 20:
				line.set_target_peer(1)
				line.put_packet(rubbish)
		elif met:
			break
	_check(met and line.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED, "a stranger pouring in rubbish is cut off")
	line.close()


func _run(scene: String, args: PackedStringArray, log_path: String) -> int:
	var pack: String = NetProtocol.argument("server-pack") if scene.contains("net_server") else ""
	var from: PackedStringArray = ["--path", ProjectSettings.globalize_path("res://")] if pack.is_empty() else ["--main-pack", pack]
	var all: PackedStringArray = ["--headless"]
	all.append_array(from)
	all.append_array(["--log-file", log_path, scene, "--", "--port=%d" % PORT])
	all.append_array(args)
	return OS.create_process(OS.get_executable_path(), all)


func _report(path: String) -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	return data if data is Dictionary else {}
