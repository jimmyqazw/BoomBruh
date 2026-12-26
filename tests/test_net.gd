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
	await _toss()
	await _far_line()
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
	command.newest = 65000
	command.behind = 7
	var back: NetProtocol.Command = NetProtocol.read_command(NetProtocol.pack_command(command))
	_check(back != null and back.move.length() <= 1.001 and back.run <= 1.0 and back.held == 8 and back.presses == command.presses and back.newest == 65000 and back.behind == 7, "a command comes back, never stronger than full tilt")
	var raw: PackedByteArray = NetProtocol.pack_command(command)
	raw.encode_s8(NetProtocol.INPUT_HEAD + 1, -128)
	raw.encode_s8(NetProtocol.INPUT_HEAD + 2, -128)
	_check(NetProtocol.read_command(raw).move.length() <= 1.001, "a forged stick is not faster")
	_check(NetProtocol.read_command(raw.slice(0, 9)) == null and NetProtocol.read_command([]) == null, "a cut command is dropped")
	_check(NetProtocol.read_text(NetProtocol.pack_text(NetProtocol.Kind.HELLO, {"name": "小明 +"})).get("name", "") == "小明 +" and NetProtocol.read_text([1, 123, 255, 0]).is_empty(), "a hello is read, rubbish is not")
	_check(NetProtocol.newer(1, 65535) and not NetProtocol.newer(65535, 1) and not NetProtocol.newer(5, 5), "numbers go on after 65535")
	var control: NetControlSource = NetControlSource.new()
	var pressed: Array[StringName] = []
	control.action_pressed.connect(func(action: StringName) -> void: pressed.append(action))
	command.number = 1
	command.step = 100
	control.take(command, 300)
	control.advance(300)
	var next: NetProtocol.Command = NetProtocol.Command.new()
	next.number = 4
	next.step = 106
	next.move = Vector2.RIGHT
	next.presses = [255, 9, 2, 3]
	var is_new: bool = control.take(next, 306)
	control.advance(306)
	_check(is_new and pressed == [ControlSource.PUNCH], "a press in a lost packet arrives with the next, once however far the count jumps")
	var third: NetProtocol.Command = NetProtocol.Command.new()
	third.number = 5
	third.step = 108
	third.presses = next.presses
	third.newest = 65530
	third.behind = 5
	control.take(third, 308)
	control.advance(308)
	_check(control.ago(65536 + 10) == 16 and control.sees_back(65536 + 10) == 21 and control.ago(65520) == 0, "how long ago the player's newest state was, across 65535")
	var nothing: NetProtocol.Command = NetProtocol.Command.new()
	nothing.number = 6
	nothing.step = 110
	nothing.move = Vector2.RIGHT
	nothing.presses = next.presses
	control.take(nothing, 310)
	control.advance(310)
	_check(control.ago(100) == -1 and control.sees_back(100) == 0 and control.move_vector() == Vector2.RIGHT, "nothing is taken back for one who has no state yet")
	_check(not control.take(command, 311) and not control.take(next, 311) and pressed.size() == 1, "an old or repeated command does nothing")
	for tick: int in range(311, 311 + 62):
		control.advance(tick)
	_check(control.move_vector() == Vector2.ZERO, "a silent player stops")
	_rhythm()
	_losses()


## A player who turns every 20 steps over a line that holds each packet up for 0 to 6 steps and loses every eighth: the
## server turns in the same rhythm, and says in which step of the player it is.
func _rhythm() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 3
	var control: NetControlSource = NetControlSource.new()
	var on_way: Array[Array] = []
	var changes: Array[Array] = []
	var turns: PackedInt32Array = []
	var number: int = 0
	var before: Vector2 = Vector2.INF
	var first: int = 65400   # across 65535
	for step: int in range(first, first + 2400):
		if step % 20 == 0:
			var moment: NetProtocol.Moment = NetProtocol.Moment.new()
			@warning_ignore("integer_division")
			moment.move = Vector2.RIGHT if step / 20 % 2 == 0 else Vector2.LEFT
			changes.append([step, moment])
			if changes.size() > NetProtocol.MOMENTS:
				changes.pop_front()
		if step % NetProtocol.INPUT_EVERY == 0:
			number += 1
			if rng.randf() > 0.125:
				var command: NetProtocol.Command = NetProtocol.Command.new()
				command.number = number
				command.step = step & 0xffff
				for change: Array in changes:
					var moment: NetProtocol.Moment = (change[1] as NetProtocol.Moment).copy()
					moment.age = mini(step - int(change[0]), 255)
					command.moments.append(moment)
				on_way.append([step + 9 + rng.randi_range(0, 6), NetProtocol.pack_command(command)])
		for one: Array in on_way.duplicate():
			if int(one[0]) <= step:
				on_way.erase(one)
				control.take(NetProtocol.read_command(one[1]), step)
		control.advance(step)
		if step > first + 600:
			if before != Vector2.INF and control.move_vector() != before:
				turns.append(step)
			before = control.move_vector()
	var uneven: int = 0
	for i: int in range(1, turns.size()):
		uneven += int(absi(turns[i] - turns[i - 1] - 20) > 1)
	_check(turns.size() > 80 and uneven <= turns.size() / 10, "an uneven line does not change how long a stick is held (%d of %d turns off)" % [uneven, turns.size()])
	_check(control.offset >= 9 and control.offset <= 9 + NetControlSource.BUFFER_MOST, "and costs no more than its unevenness (%d steps)" % control.offset)


func _losses() -> void:
	var loss: NetLoss = NetLoss.new(400)
	for i: int in 20:
		loss.note(i)
	_check(loss.share() == 0.0, "nothing is said about loss after a few packets")
	var order: Array[int] = []
	for i: int in range(65000, 66000):
		if i % 10 != 0:
			order.append(i)
	for i: int in range(0, order.size() - 5, 5):   # late, but there
		var late: int = order[i]
		order[i] = order[i + 4]
		order[i + 4] = late
	loss = NetLoss.new(400)
	for number: int in order:
		loss.note(number & 0xffff)
	_check(absf(loss.share() - 0.1) < 0.006, "one in ten lost is ten percent, late ones are not lost (%.3f)" % loss.share())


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
			if part != NetProtocol.BALL:
				turned = maxf(turned, a.basis.get_rotation_quaternion().angle_to(b.basis.get_rotation_quaternion()))
	_check(back.tick == 123456 and back.answered == 77 and back.scores == state.scores and back.things[40].pose.origin.distance_to(bomb.pose.origin) < 0.002 and back.things[40].value == 2500 and back.things[40].mark
		and absf(back.characters[3].shield - 0.5) < 0.01 and absf(back.characters[3].curse - 4.0) < 0.1, "a state comes back")
	_check(off < 0.004 and turned < 0.01, "poses are kept within four millimetres and half a degree (%f m, %f rad)" % [off, turned])
	state.characters[2].poses[0].origin = state.characters[2].poses[NetProtocol.TORSO].origin + Vector3(-6.0, 3.0, 90.0)
	state.characters[2].flags = NetProtocol.DEAD | NetProtocol.OUT
	var apart: NetProtocol.State = NetProtocol.read_state(NetProtocol.pack_state(state))
	var flown: Vector3 = apart.characters[2].poses[0].origin - apart.characters[2].poses[NetProtocol.TORSO].origin
	_check(absf(flown.x + 6.0) < 0.003 and absf(flown.y - 3.0) < 0.003 and absf(flown.z - 8.19) < 0.6 and apart.characters[2].flags == state.characters[2].flags, "a body blown apart comes back, up to 8 m wide (%s)" % flown)
	var safe: bool = true
	for cut: int in range(0, packed.size(), 7):
		safe = safe and NetProtocol.read_state(packed.slice(0, cut)) == null
	_check(safe, "a cut state is dropped")
	_joined()
	var rest: Array[Transform3D] = SpazBody._rest_pose()
	for id: int in state.characters:
		var at: Transform3D = Transform3D(Basis(Vector3.UP, id * 0.7), Vector3(id * 3.0, 1.0, 0.0))
		for part: int in NetProtocol.PARTS:
			state.characters[id].poses[part] = at * rest[part]
			state.characters[id].poses[part].origin += Vector3(rng.randf_range(-0.03, 0.03), 0.0, rng.randf_range(-0.03, 0.03)) if part % 3 == 0 else Vector3.ZERO
	packed = NetProtocol.pack_state(state)
	_check(packed.size() <= NetProtocol.PACKET_BYTES, "eight players fit into one packet of the network (%d bytes)" % packed.size())
	var near: NetProtocol.Character = state.characters[1]
	var far: NetProtocol.Character = state.characters[6]
	_check(NetProtocol.is_due(state.characters[3], near, 0) and NetProtocol.is_due(state.characters[3], near, 1) and NetProtocol.is_due(far, near, 0) != NetProtocol.is_due(far, near, 1)
		and NetProtocol.is_due(far, null, 0) and NetProtocol.is_due(far, null, 1), "far characters come in every other state, all of them for one who watches")
	far.holds = near.id
	_check(NetProtocol.is_due(far, near, 0) and NetProtocol.is_due(far, near, 1), "the one who holds the player always comes")
	far.holds = 0
	var some: NetProtocol.State = NetProtocol.read_state(NetProtocol.join_state(NetProtocol.pack_head(state), [NetProtocol.pack_character(near)], [6, 300], NetProtocol.pack_things(state)))
	_check(some.characters.keys() == [1] and some.skipped == PackedInt32Array([6, 300]) and some.things.has(40), "characters left out are named")
	_check(NetProtocol.read_state(NetProtocol.address(packed, 9, NetProtocol.hand_of(3, 4))).hand == 3 | 4 << 3, "the player's own hand comes along")
	var player: Node = MatchDirector.DEFAULT_PLAYER.instantiate()
	_check((player.get_node(^"Carry") as Node3D).position.is_equal_approx(NetGhost.HANDS_AT), "the ghost's hands are where the character's are")
	player.free()
	print("  8 characters: %d bytes a state, %.0f KB/s a player" % [packed.size(), packed.size() * 120.0 / NetProtocol.STATE_EVERY / 1024.0])


## A body whose joints give nothing is told by its turns alone, and comes back whole.
func _joined() -> void:
	var who: NetProtocol.Character = NetProtocol.Character.new()
	who.id = 1
	var at: Transform3D = Transform3D(Basis(Vector3(1, 2, 3).normalized(), 1.1), Vector3(4.0, 2.0, -7.0))
	for pose: Transform3D in SpazBody._rest_pose():
		who.poses.append(at * pose)
	var state: NetProtocol.State = NetProtocol.State.new()
	state.characters[1] = who
	var size: int = NetProtocol.pack_character(who).size()
	var back: NetProtocol.State = NetProtocol.read_state(NetProtocol.pack_state(state))
	var off: float = 0.0
	for part: int in NetProtocol.PARTS:
		off = maxf(off, who.poses[part].origin.distance_to(back.characters[1].poses[part].origin))
	_check(off < 0.021 and size <= 64, "limbs are put together from the joints (%.1f mm off, %d bytes)" % [off * 1000.0, size])


## A punch is judged where the player saw the other, and a bomb makes up for the way (T-736).
func _far_line() -> void:
	var player: PackedScene = MatchDirector.DEFAULT_PLAYER
	var floor_body: StaticBody3D = StaticBody3D.new()
	var slab: CollisionShape3D = CollisionShape3D.new()
	slab.shape = BoxShape3D.new()
	(slab.shape as BoxShape3D).size = Vector3(40.0, 1.0, 40.0)
	floor_body.add_child(slab)
	add_child(floor_body)
	floor_body.global_position = Vector3(0.0, 199.5, 0.0)
	var hits: Array[Node3D] = []
	var note: Callable = func(who: Node3D, _a: float, _s: float, _c: Node3D, _w: StringName) -> void: hits.append(who)
	EventBus.entity_damaged.connect(note)
	for case: Array in [[false, false], [true, true]]:
		var pair: Array[SpazBody] = []
		for i: int in 2:
			var body: SpazBody = player.instantiate() as SpazBody
			body.position = Vector3(3.0 * i, 200.6, 0.0)
			add_child(body)
			pair.append(body)
		for i: int in 60:
			await get_tree().physics_frame
		var ahead: Vector3 = pair[0].facing() * 0.75
		var off: Vector3 = pair[0].torso().global_position + ahead - pair[1].torso().global_position
		if case[0]:
			pair[0].hindsight = func() -> Dictionary: return {pair[1]: off}
		hits.clear()
		(pair[0].get_node(^"Punch") as PunchComponent).try_punch()
		for i: int in 50:
			await get_tree().physics_frame
		_check(hits.has(pair[1]) == case[1], "a punch at where the other was seen %s" % ("hits" if case[1] else "misses without the rewind"))
		for body: SpazBody in pair:
			body.queue_free()
		await get_tree().physics_frame
		await get_tree().physics_frame
	EventBus.entity_damaged.disconnect(note)
	var thrower: SpazBody = player.instantiate() as SpazBody
	thrower.position = Vector3(0.0, 200.6, 0.0)
	add_child(thrower)
	var bombs: Array[BombBase] = []
	for i: int in 3:
		var bomb: BombBase = (load(NetThings.BOMBS[0]) as PackedScene).instantiate() as BombBase
		bomb.position = Vector3(5.0 + 3.0 * i, 203.0, 5.0)
		add_child(bomb)
		bombs.append(bomb)
	var wall: StaticBody3D = StaticBody3D.new()
	var block: CollisionShape3D = CollisionShape3D.new()
	block.shape = BoxShape3D.new()
	wall.add_child(block)
	add_child(wall)
	wall.global_position = Vector3(11.0, 203.0, 6.1)
	await get_tree().physics_frame
	for bomb: BombBase in bombs:
		bomb.freeze = false
		bomb.global_position.y = 203.0
		bomb.linear_velocity = Vector3(0.0, 4.0, 6.0)
	await get_tree().physics_frame
	var done: int = NetServer.send_ahead(bombs[0], 12, thrower)
	_check(NetServer.send_ahead(bombs[2], 12, thrower) < 12 and NetThings.place(bombs[2]).origin.z < 5.6, "it does not fly through a wall")
	for i: int in 12:
		await get_tree().physics_frame
	var early: Vector3 = NetThings.place(bombs[0]).origin - Vector3(5.0, 0.0, 5.0)
	for i: int in 12:
		await get_tree().physics_frame
	var late: Vector3 = NetThings.place(bombs[1]).origin - Vector3(8.0, 0.0, 5.0)
	_check(done == 12 and early.distance_to(late) < 0.03, "a bomb sent 12 steps ahead is where it would be 12 steps later (%.3f m)" % early.distance_to(late))
	for node: Node in [thrower, wall, floor_body] + bombs:
		node.queue_free()
	await get_tree().physics_frame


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


## An own bomb in the air against the server's, which is 30 steps late, starts elsewhere and is thrown a little
## differently: it ends on the server's flight without ever being held back (T-735).
func _toss() -> void:
	var speed: Vector3 = Vector3(6.0, 5.0, 0.0)
	var theirs: NetBomb = NetBomb.create_loose(NetThings.BOMBS[0])
	var mine: NetBomb = NetBomb.create_loose(NetThings.BOMBS[0])
	for bomb: NetBomb in [theirs, mine]:
		bomb.collision_mask = 0
		add_child(bomb)
	mine.global_position = Vector3(0.0, 50.0, 0.0)
	theirs.global_position = Vector3(0.3, 50.0, 0.2)
	await get_tree().physics_frame
	mine.linear_velocity = speed
	theirs.linear_velocity = speed + Vector3(0.6, 0.0, -0.4)
	var toss: NetToss = NetToss.new(mine, 0, INF)
	toss.tossed = true
	toss.start_speed = speed
	var flight: PackedVector3Array = []
	var slowest: float = INF
	var was: float = -INF
	for step: int in 90:
		toss.step()
		flight.append(NetThings.place(theirs).origin)
		if step >= 30 and step % 3 == 0:
			toss.compare(flight[step - 30], step - 30, speed + Vector3(0.6, 0.0, -0.4))
		var x: float = toss.drawn(1.0 / 120.0).origin.x
		if was > -INF:
			slowest = minf(slowest, (x - was) * 120.0)
		was = x
		await get_tree().physics_frame
	var apart: float = NetThings.place(mine).origin.distance_to(NetThings.place(theirs).origin)
	_check(apart < 0.1 and not toss.fades and slowest > 4.0, "an own bomb joins the server's flight without a halt (%.2f m apart, slowest %.1f m/s)" % [apart, slowest])
	for step: int in 6:
		toss.compare(flight[60], 61 + step, speed)
	_check(toss.fades, "and goes over to the server's once that lies still")
	theirs.queue_free()
	mine.queue_free()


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
