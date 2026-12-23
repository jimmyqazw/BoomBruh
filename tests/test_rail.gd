extends Node3D
## T-527: the railway station's trains (scripts/arenas/rail_line.gd, scripts/components/rail_train.gd).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_rail.tscn

const RAIL: PackedScene = preload("res://scenes/arenas/arena_rail.tscn")
const BODY: PackedScene = preload("res://scenes/characters/player_graybox.tscn")

var _checks: int = 0
var _failures: int = 0
var _arena: Node3D
var _line: RailLine


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_arena = RAIL.instantiate() as Node3D
	add_child(_arena)
	_line = _arena.get_node("Railway") as RailLine
	_line.enabled = false
	await _frames(30)
	_layout()
	await _warning_then_train()
	await _bots_step_aside()
	await _extremes()
	await _cycles()
	print("T-527 RAIL %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


## Spawns, item drops and flag stands are off the tracks; the scene's tracks are the script's.
func _layout() -> void:
	_check(ArenaRegistry.MAPS.has(&"rail"), "rail arena registered")
	var clear: bool = true
	for folder: String in ["SpawnPoints", "ItemPoints", "WavePoints", "FlagPoints"]:
		for marker: Node in _arena.get_node(folder).get_children():
			var at: Vector3 = (marker as Node3D).position
			for z: float in RailLine.TRACKS:
				if absf(at.z - z) < RailLine.DANGER_HALF_WIDTH + 0.3:
					clear = false
	_check(clear, "no spawn, drop or flag point on a track")
	_check(_arena.get_node("SpawnPoints").get_child_count() == 8, "eight spawn points")
	for i: int in RailLine.TRACKS.size():
		var track: CollisionShape3D = _arena.get_node("Ground/Track%d" % (i + 1)) as CollisionShape3D
		_check(is_equal_approx(track.position.z, RailLine.TRACKS[i]) and is_equal_approx((track.shape as BoxShape3D).size.z, 2.0 * RailLine.DANGER_HALF_WIDTH), "track %d where the script expects it, as wide as the danger" % (i + 1))
	_check(_line.trains.size() == 3 and _line.trains.all(func(t: RailTrain) -> bool: return not t.visible and t.collision_layer == 0), "three trains, parked out of the world while idle")
	var body: BoxShape3D = _line.trains[0].get_node("Collision").shape as BoxShape3D
	_check(is_equal_approx(body.size.z, RailTrain.LENGTH) and RailTrain.LENGTH > 22.0 and is_equal_approx(body.size.x, RailTrain.WIDTH) and RailTrain.WIDTH >= 1.6, "an engine and six wagons, 1.6 m wide")
	_check(_line.trains[0].find_children("Wagon*", "Node3D", false, false).size() == 6, "six wagons")
	var zone: BoxShape3D = _line.trains[0].get_node("KillZone/Collision").shape as BoxShape3D
	_check(is_equal_approx(zone.size.x / 2.0 + 0.3, RailLine.DANGER_HALF_WIDTH), "danger = kill zone + a character's ball")
	var wall: CollisionShape3D = _arena.get_node("Ground/North") as CollisionShape3D
	var top: float = wall.position.y + (wall.shape as BoxShape3D).size.y / 2.0
	_check(is_equal_approx(top, 1.2), "platforms 1.2 m above the pit (%.2f)" % top)
	# Between two tracks there is still somewhere to stand, but less of it than a train is wide.
	var gap: float = RailLine.TRACKS[2] - RailLine.TRACKS[1] - 2.0 * RailLine.DANGER_HALF_WIDTH
	_check(gap > 0.4 and gap < RailTrain.WIDTH, "safe strip between tracks %.2f m" % gap)


## A warning (lamps, glow), then a train that kills who stands on the track and nobody else.
func _warning_then_train() -> void:
	var on_track: SpazBody = _body(Vector3(1.0, 0.7, RailLine.TRACKS[1]))
	var beside: SpazBody = _body(Vector3(1.0, 0.7, RailLine.TRACKS[1] + 1.6))
	var other_track: SpazBody = _body(Vector3(-2.0, 0.7, RailLine.TRACKS[0]))
	await _frames(30)
	var deaths: Array[Node3D] = []
	var on_death := func(who: Node3D, _killer: Node3D) -> void: deaths.append(who)
	EventBus.character_died.connect(on_death)
	_check(_line.warn(1, 1.0), "warning starts")
	_check(not _line.warn(1, -1.0), "one train per track")
	await _seconds(_line.warning_seconds * 0.6)
	_check(_lit_tracks() == [1], "lamps of that track only (%s)" % [_lit_tracks()])
	_check(_line.find_children("*", "MeshInstance3D", false, false).all(func(m: Node) -> bool: return (m as MeshInstance3D).position.y > 0.5), "no marks laid on the tracks")
	_check(_line.state == RailLine.State.WARNING and not _line.trains.any(func(t: RailTrain) -> bool: return t.running), "no train during the warning")
	_check(_line.in_danger(on_track.global_position) and not _line.in_danger(beside.global_position), "danger is the track's width")
	await _seconds(_line.warning_seconds * 0.4 + 0.1)
	var train: RailTrain = _line.trains[0]
	_check(_line.state == RailLine.State.RUNNING and train.running and train.visible, "train runs after the warning")
	_check(train.global_position.x < -RailLine.PORTAL, "train comes out of the west tunnel when running +x")
	await _seconds(3.4)
	_check(_line.state == RailLine.State.IDLE and not train.visible, "train gone into the other tunnel, line idle again")
	_check(deaths.has(on_track), "character on the track killed")
	_check(not deaths.has(beside) and not deaths.has(other_track), "characters off its track live")
	_check(train.victims == 1 and _line.trains_run == 1, "one victim, one train")
	_check(on_track.torso().global_position.distance_to(Vector3(1.0, 0.7, RailLine.TRACKS[1])) > 1.5, "the victim is thrown off")
	_check(_finite_all(), "all bodies finite")
	EventBus.character_died.disconnect(on_death)
	for body: SpazBody in [on_track, beside, other_track]:
		body.queue_free()
	await _frames(2)
	await _three_at_once()


## Three trains on three tracks: all three tracks warned, three trains run (a little apart), each kills on its own track.
func _three_at_once() -> void:
	var standing: Array[SpazBody] = []
	for t: int in [0, 2, 3]:
		standing.append(_body(Vector3(-3.0 + t, 0.7, RailLine.TRACKS[t])))
	var safe: SpazBody = _body(Vector3(0.0, 0.7, RailLine.TRACKS[1]))
	await _frames(30)
	var deaths: Array[Node3D] = []
	var on_death := func(who: Node3D, _killer: Node3D) -> void: deaths.append(who)
	EventBus.character_died.connect(on_death)
	var before: int = _line.trains_run
	_check(_line.warn(0, 1.0) and _line.warn(2, -1.0) and _line.warn(3, 1.0), "three tracks join one warning")
	_check(not _line.warn(1, 1.0), "no fourth train: three is the most")
	await _seconds(_line.warning_seconds * 0.6)
	_check(_lit_tracks() == [0, 2, 3], "lamps of the three coming tracks (%s)" % [_lit_tracks()])
	_check(_line.escape(Vector3(0, 0.7, RailLine.TRACKS[2] - 0.3)) == Vector2(0, -1), "a bot on a coming track flees to the free side")
	_check(_line.blocks(Vector3(0, 0.7, RailLine.TRACKS[1]), Vector3(0, 0.7, RailLine.TRACKS[3] + 1.0)), "walking across a coming track is blocked")
	await _seconds(_line.warning_seconds * 0.4 + _line.stagger + 0.2)
	var running: int = _line.trains.filter(func(t: RailTrain) -> bool: return t.running).size()
	_check(running == 3 and _line.trains_run - before == 3, "three trains run (%d)" % running)
	var xs: Array[float] = []
	for t: RailTrain in _line.trains:
		xs.append(absf(t.global_position.x))
	await _seconds(3.6)
	_check(_line.state == RailLine.State.IDLE, "line idle after the three")
	_check(standing.all(func(b: SpazBody) -> bool: return deaths.has(b)) and not deaths.has(safe), "each train kills on its own track only")
	EventBus.character_died.disconnect(on_death)
	for body: SpazBody in standing + [safe]:
		body.queue_free()
	await _frames(2)
	# The line's own draw: over many groups, ones, twos and threes all come.
	var sizes: Dictionary[int, int] = {}
	for i: int in 300:
		_line._coming.clear()
		_line.state = RailLine.State.IDLE
		_line._start_group()
		var n: int = _line.active_tracks().size()
		sizes[n] = sizes.get(n, 0) + 1
		var distinct: Dictionary[int, bool] = {}
		for t: int in _line.active_tracks():
			distinct[t] = true
		if distinct.size() != n:
			sizes[-1] = 1
	_line._finish()
	_check(sizes.has(1) and sizes.has(2) and sizes.has(3) and not sizes.has(-1) and not sizes.has(4), "groups of one, two and three trains on different tracks (%s)" % sizes)


## A bot standing on a track walks off it before the train comes.
func _bots_step_aside() -> void:
	var bot: SpazBody = AIBrain.spawn(_arena, Vector3(3.0, 0.7, RailLine.TRACKS[0] + 0.2), null)
	await _frames(40)
	_line.warn(0, -1.0)
	_line.warn(1, 1.0)
	await _seconds(_line.warning_seconds)
	var health: HealthComponent = bot.get_node("Health") as HealthComponent
	_check(not _line.in_danger(bot.global_position), "bot off the track when the trains come (z %.2f)" % bot.global_position.z)
	await _seconds(4.0)
	_check(not health.is_dead, "bot lives")
	_check(_line.trains.all(func(t: RailTrain) -> bool: return t.global_position.y < -10.0), "trains parked again")
	bot.queue_free()
	await _frames(2)


func _extremes() -> void:
	_check(not _line.warn(-1, 1.0) and not _line.warn(9, 1.0) and not _line.warn(0, 0.0) and not _line.warn(0, NAN), "bad warnings refused")
	_check(not _line.trains[0].run(NAN, 1.0, 10.0) and not _line.trains[0].run(0.0, 1.0, -1.0), "bad runs refused")
	_check(_line.escape(Vector3(NAN, 0, 0)) == Vector2.ZERO and not _line.blocks(Vector3.INF, Vector3.ZERO), "bad points are safe")
	for value: float in [0.0, -500.0, 999999.0]:
		_line.speed = value
		_line.warn(1, -1.0)
		_line._left = 0.0
		await _frames(4)
		_check(_line.trains.all(func(t: RailTrain) -> bool: return t.global_position.is_finite()), "speed %s keeps the trains finite" % value)
		_line.speed = 16.0
		for t: RailTrain in _line.trains:
			t.speed = 16.0
		await _seconds(3.4)
	_check(_line.state == RailLine.State.IDLE, "line idle after the extreme runs")
	# A character dropped inside a moving train: dies once, no NaN.
	_line.warn(0, 1.0)
	_line._left = 0.0
	await _frames(3)
	var inside: SpazBody = _body(_line.trains[0].global_position + Vector3(8.0, 0.7, 0.0))
	await _seconds(3.4)
	_check(_finite_all(), "body inside a moving train stays finite")
	inside.queue_free()
	await _frames(2)


## 20 quick trains with the timer on: nothing piles up.
func _cycles() -> void:
	var before: int = _arena.get_child_count()
	var nodes: int = _line.get_child_count()
	_line.warning_seconds = 0.3
	_line.gap_min = 0.2
	_line.gap_max = 0.3
	_line.stagger = 0.2
	_line.speed = 60.0
	_line._left = 0.0
	_line.enabled = true
	var start: int = _line.trains_run
	var waited: float = 0.0
	while _line.trains_run - start < 20 and waited < 40.0:
		await _seconds(0.25)
		waited += 0.25
	_line.enabled = false
	await _seconds(1.5)
	_check(_line.trains_run - start >= 20, "20 trains ran (%d)" % (_line.trains_run - start))
	_check(_arena.get_child_count() == before and _line.get_child_count() == nodes, "no nodes left behind")


func _lit_tracks() -> Array[int]:
	var out: Array[int] = []
	for i: int in _line._lamps.size():
		if _line._lamps[i].material_override == _line._lamp_on and not (i / 4) in out:
			out.append(i / 4)
	out.sort()
	return out


func _body(at: Vector3) -> SpazBody:
	var body: SpazBody = BODY.instantiate() as SpazBody
	body.position = at
	_arena.add_child(body)
	return body


func _finite_all() -> bool:
	for body: Node in _arena.find_children("*", "RigidBody3D", true, false):
		var rigid: RigidBody3D = body as RigidBody3D
		if not rigid.global_position.is_finite() or not rigid.linear_velocity.is_finite():
			return false
	return true


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL ", what)


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _seconds(s: float) -> void:
	await _frames(int(ceil(s * float(Engine.physics_ticks_per_second))))
