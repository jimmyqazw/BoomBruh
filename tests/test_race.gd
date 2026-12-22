extends Node3D
## T-523: the ice race track and the race mode: start signals, sectors, laps, shortcuts, respawns, finish, ends and hazards,
## and a whole race run by bots.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_race.tscn [-- --part=rules|bots]

const BOT: String = "res://config/bots/tier1_brawler.tres"
const RACE_SECONDS: float = 110.0

var _checks: int = 0
var _failures: int = 0
var _registry: ArenaRegistry
var _laps_seen: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var part: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--part="):
			part = arg.trim_prefix("--part=")
	_registry = ArenaRegistry.new()
	add_child(_registry)
	_registry.switch_arena(&"lake")
	await _registry.arena_changed
	await _frames(2)
	if part != "bots":
		await _track()
		await _count_and_grid()
		await _cannon()
		await _badges()
		await _laps_and_shortcuts()
		await _endings()
		await _strange_values()
		await _other_arena()
		await _orphans()
	if part != "rules":
		await _bot_race()
	print("T-523 RACE %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


# ------------------------------------------------------------------ the arena
func _track() -> void:
	var race: MatchDirector = _match(1, false, {"laps": 1, "mine_interval": 0.0, "bomb_interval": 0.0, "cannon_interval": 0.0})
	var mode: RaceMode = race.mode as RaceMode
	var icy: bool = true
	var walled: bool = true
	var turns: bool = true
	for step: int in 48:
		var angle: float = TAU * (float(step) + 0.5) / 48.0
		for lane: float in [-0.9, 0.0, 0.9]:
			var hit: Dictionary = _ray(mode.track_point(angle, lane, 1.0), Vector3.DOWN * 3.0)
			icy = icy and not hit.is_empty() and (hit["collider"] as Node).is_in_group(&"ice_surfaces") and absf((hit["position"] as Vector3).y) < 0.01
			turns = turns and absf(angle_difference(mode.turn_of(mode.track_point(angle, lane)) * TAU, angle)) < 0.01
		var out: Vector3 = mode.track_point(angle, 1.0) - mode.track_point(angle, 0.0)
		walled = walled and not _ray(mode.track_point(angle, 0.0, 0.3), out * 1.4).is_empty() and not _ray(mode.track_point(angle, 0.0, 0.3), -out * 1.4).is_empty()
	_check(icy, "the whole track is flat ice")
	_check(walled, "kerb outside and island inside all the way round")
	_check(turns, "angle round the track matches the position in every lane")
	var front: Vector3 = mode.track_point(0.3, 0.0)
	var front_too: Vector3 = mode.track_point(-0.3, 0.0)
	_check(is_equal_approx(front.z, front_too.z) and mode.straight > 3.0 and is_equal_approx(mode.track_point(PI * 0.5, 1.0).x, mode.straight + mode.outer_radius), "a running track: straight sides, round ends")
	_check(not mode.on_track(Vector3.ZERO) and mode.on_track(mode.track_point(1.0, 0.0)), "the island is not track")
	_check(mode.track_heading(0.0).dot(Vector3.RIGHT) > 0.99, "the race goes right from the start line")
	_check(_ray(Vector3(13.0, 2.0, 0.0), Vector3.DOWN * 4.0).is_empty(), "open water outside the kerb")
	await _drop(race)


# ------------------------------------------------------------------ start
func _count_and_grid() -> void:
	var race: MatchDirector = _match(8, false, {"mine_interval": 0.0, "bomb_interval": 0.0, "cannon_interval": 0.0, "start_delay": 0.5}, true)
	var mode: RaceMode = race.mode as RaceMode
	await _frames(4)
	var behind: bool = true
	var apart: bool = true
	for a: TeamManager.Member in race.teams.members:
		behind = behind and a.actor() != null and a.actor().global_position.x < -0.4 and a.actor().global_position.z > 0.0
		for b: TeamManager.Member in race.teams.members:
			apart = apart and (a == b or a.actor().global_position.distance_to(b.actor().global_position) > 0.75)
	_check(behind and apart, "eight runners behind the line, each on a place of their own")
	var human: SpazBody = race.teams.members[0].actor()
	var movement: MovementComponent = human.get_node(^"Movement") as MovementComponent
	_check(mode._runner(race.teams.members[0]).control is ActionControlSource and movement.control is ScriptedControlSource, "the player's controls are off before the start")
	var from: Vector3 = human.global_position
	var seen: Array[int] = []
	var man: RaceSnowman = mode._snowman
	var numbers: Array[int] = []
	var bent: Array[float] = [man._sign.position.y, man._paddle.position.length(), man._button.position.length()]
	_check(bent[0] > 0.5 and bent.min() > 0.05 and man._sign.get_child_count() > 0, "the snowman's arm turns at the shoulder, the sign sits in his hand %s" % str(bent))
	var stood: Vector3 = man.global_position
	while not mode.started:
		if numbers.is_empty() or numbers.back() != man.number:
			numbers.append(man.number)
		if not seen.has(mode.signals_given()):
			seen.append(mode.signals_given())
		await _frames(1)
	_check(seen == [0, 1, 2, 3] and mode.signals_given() == 4, "3, 2, 1 and the shot come one after another %s" % str(seen))
	_check(numbers == [0, 3, 2, 1, 0] and man.presses == 1 and mode._cannon.saluted and mode._cannon.shots == 1 and man.global_position.is_equal_approx(stood), "the snowman holds up 3, 2, 1, presses the button and the cannon fires %s" % str(numbers))
	_check(human.global_position.distance_to(from) < 0.4, "nobody moves before the shot")
	_check(movement.control is ActionControlSource, "the shot gives the player their controls back")
	await _drop(race)


# ------------------------------------------------------------------ the cannon
func _cannon() -> void:
	var race: MatchDirector = _match(2, false, {"laps": 99, "mine_interval": 0.0, "bomb_interval": 0.0, "cannon_interval": 1.5, "start_delay": 0.0}, true)
	var mode: RaceMode = race.mode as RaceMode
	await _start(mode)
	var man: RaceSnowman = mode._snowman
	var gun: RaceCannon = mode._cannon
	var aims: Dictionary[BombBase, Vector3] = {}
	var landed: Dictionary[BombBase, Vector3] = {}
	var walked: float = 0.0
	var clear: bool = true
	for tick: int in 1500:
		await _frames(1)
		for bomb: BombBase in mode._live_hazards():
			if not aims.has(bomb):
				aims[bomb] = bomb.global_position
			elif not landed.has(bomb) and bomb.linear_velocity.y > -1.0 and bomb.global_position.y < 1.0:
				landed[bomb] = bomb.global_position
		var apart: Vector3 = man.position - gun.position
		clear = clear and Vector2(apart.x, apart.z).length() > 1.55 and not mode.on_track(man.global_position)
	var fired: int = gun.shots - 1
	_check(fired >= 6 and man.presses - 1 == ceili(fired / 3.0) and aims.size() == fired, "every press fires three bombs: %d presses, %d bombs" % [man.presses - 1, aims.size()])
	var good: int = 0
	var sides: Dictionary[int, bool] = {}
	for at: Vector3 in landed.values():
		good += 1 if mode.on_track(at) and at.y < 0.8 else 0
		sides[floori(mode.turn_of(at) * 4.0)] = true
	_check(landed.size() >= fired - 3 and good >= landed.size() - 1 and sides.size() >= 3, "they come down on the track, all round it: %d of %d, %d quarters" % [good, landed.size(), sides.size()])
	# With no press to stop for he is on his way most of the time.
	var front: bool = true
	mode._cannon_every = 0.0
	var last: Vector3 = man.global_position
	for tick: int in 1440:
		await _frames(1)
		walked += man.global_position.distance_to(last)
		last = man.global_position
		front = front and man.position.z - gun.position.z > 0.8
		var apart: Vector3 = man.position - gun.position
		clear = clear and Vector2(apart.x, apart.z).length() > 1.55 and not mode.on_track(man.global_position)
	_check(front, "he stays in front of the cannon, off the view of the far straight")
	_check(walked > 1.5 and clear, "the snowman walks about the island, clear of the cannon (%.1f m)" % walked)
	for bad: Vector3 in [Vector3(NAN, 0.0, 0.0), Vector3.INF, gun.global_position, gun.global_position + Vector3.UP * RaceCannon.LENGTH, Vector3(1.0e9, 0.0, 0.0)]:
		for value: float in [0.0, -500.0, 999999.0, NAN]:
			var launch: Array[Vector3] = gun.launch_for(bad, value, value)
			if not launch[0].is_finite() or not launch[1].is_finite() or launch[1].length() > RaceCannon.MAX_SPEED + 0.01:
				_check(false, "launch for %s, %s" % [bad, value])
	_check(true, "odd targets give a finite launch")
	await _drop(race)


# ------------------------------------------------------------------ badges
func _badges() -> void:
	var badge: RaceBadge = RaceBadge.new()
	add_child(badge)
	var cells: Dictionary[Rect2, bool] = {}
	var inside: bool = true
	for place: int in range(1, 9):
		badge.show_place(place)
		cells[badge._cloth.region_rect] = true
		inside = inside and Rect2(Vector2.ZERO, RaceBadge.SHEET.get_size()).encloses(badge._cloth.region_rect) and not badge._words.visible
	_check(cells.size() == 8 and inside, "eight places, a picture each")
	for place: int in [0, -500, 9, 999999]:
		badge.show_place(place)
		_check(badge._words.visible and badge.text == str(place) and badge._cloth.region_rect == RaceBadge.BLANK, "place %d is written on the blank badge" % place)
	badge.show_lap(2, 3)
	var usual: bool = badge.text == "2/3" and badge._cloth.region_rect == RaceBadge.LAP
	badge.show_lap(3, 3)
	_check(usual and badge._cloth.region_rect == RaceBadge.LAST_LAP, "a lap banner, a red one for the last")
	for seconds: float in [NAN, INF, -5.0]:
		badge.show_time(1, seconds)
	_check(badge.text == "1   0:00.0", "odd times read as nothing")
	badge.show_time(2, 65.25)
	_check(badge.text.begins_with("2   1:05."), "place and time at the finish: %s" % badge.text)
	badge.queue_free()
	await _frames(2)


# ------------------------------------------------------------------ sectors
func _laps_and_shortcuts() -> void:
	var race: MatchDirector = _match(2, false, {"laps": 2, "mine_interval": 0.0, "bomb_interval": 0.0, "cannon_interval": 0.0, "start_delay": 0.0})
	var mode: RaceMode = race.mode as RaceMode
	var runner: TeamManager.Member = race.teams.members[0]
	await _start(mode)
	_check(int(mode.standing(runner)["gate"]) == -1, "nothing counts behind the line")
	await _visit(mode, runner, 7)
	await _visit(mode, runner, 6)
	_check(int(mode.standing(runner)["gate"]) == -1 and runner.alive, "running the wrong way earns nothing")
	await _visit(mode, runner, 7)
	await _visit(mode, runner, 0)
	_check(int(mode.standing(runner)["gate"]) == 0, "crossing the line starts the first lap")
	await _visit(mode, runner, 1)
	await _visit(mode, runner, 3)
	_check(int(mode.standing(runner)["gate"]) == 3 and runner.alive, "being blown over one sector is forgiven")
	await _visit(mode, runner, 2)
	await _visit(mode, runner, 3)
	_check(int(mode.standing(runner)["gate"]) == 3, "no sector counts twice")
	await _visit(mode, runner, 6)
	_check(not runner.alive and int(mode.standing(runner)["gate"]) == 3, "a shortcut over the island kills")
	await _until(func() -> bool: return runner.alive, 900)
	await _frames(1)
	_check(runner.alive and int(mode.turn_of(runner.actor().global_position) * 8.0) == 3, "back in at the last sector reached")
	for sector: int in [4, 5, 6, 7, 0]:
		await _visit(mode, runner, sector)
	_check(int(mode.standing(runner)["laps"]) == 1 and race.score(runner.team) == 1 and mode._runner(runner).badge.text == "2/2", "a full round is one lap")
	for sector: int in [1, 2, 3, 4, 5, 6, 7]:
		await _visit(mode, runner, sector)
	_check(int(mode.standing(runner)["rank"]) == 1, "the leader is shown first")
	await _visit(mode, runner, 0)
	_check(int(mode.standing(runner)["place"]) == 1 and runner.out and runner.actor() == null and runner.deaths == 1, "over the line: off the field without a death")
	await _until(func() -> bool: return race.state == MatchDirector.State.RESULTS, 300)
	_check(race.state == MatchDirector.State.RESULTS and mode.decide_winners() == [runner.team] and race.score(runner.team) == 2, "first over the line wins")
	await _drop(race)


# ------------------------------------------------------------------ ends
func _endings() -> void:
	var race: MatchDirector = _match(8, false, {"laps": 1, "mine_interval": 0.0, "bomb_interval": 0.0, "cannon_interval": 0.0, "start_delay": 0.0})
	var mode: RaceMode = race.mode as RaceMode
	await _start(mode)
	await _lap(mode, race.teams.members[4])
	_check(race.state == MatchDirector.State.PLAYING, "eight players: the race goes on for second place")
	await _lap(mode, race.teams.members[2])
	_check(race.state == MatchDirector.State.ENDING and mode.decide_winners() == [race.teams.members[4].team], "it ends when half of the paid places are taken")
	await _drop(race)
	for everybody: bool in [false, true]:
		race = _match(4, true, {"laps": 1, "mine_interval": 0.0, "bomb_interval": 0.0, "cannon_interval": 0.0, "start_delay": 0.0, "entire_team_must_finish": everybody})
		mode = race.mode as RaceMode
		await _start(mode)
		var team: Array[TeamManager.Member] = race.teams.members_of(2)
		await _lap(mode, team[0])
		if everybody:
			_check(race.state == MatchDirector.State.PLAYING and race.score(2) == 0, "whole team: one finisher is not enough")
			await _lap(mode, team[1])
		_check(race.state == MatchDirector.State.ENDING and mode.decide_winners() == [2], "team race ends with the first finished team (whole team: %s)" % everybody)
		await _drop(race)
	race = _match(2, false, {"laps": 3, "mine_interval": 0.0, "bomb_interval": 0.0, "cannon_interval": 0.0, "start_delay": 0.0})
	mode = race.mode as RaceMode
	await _start(mode)
	for sector: int in [0, 1, 2]:
		await _visit(mode, race.teams.members[1], sector)
	mode.time_up()
	_check(race.state == MatchDirector.State.ENDING and mode.decide_winners() == [race.teams.members[1].team], "time up: whoever got furthest wins")
	await _drop(race)


# ------------------------------------------------------------------ bad data
func _strange_values() -> void:
	for options: Dictionary in [{"laps": 0, "mine_interval": -5.0, "bomb_interval": -5.0, "cannon_interval": -5.0, "start_delay": -1.0},
			{"laps": "x", "mine_interval": NAN, "bomb_interval": INF, "cannon_interval": NAN, "start_delay": NAN}, {"laps": 999999, "mine_interval": 0.001, "bomb_interval": 0.0, "cannon_interval": 0.001, "start_delay": 0.0}]:
		var race: MatchDirector = _match(3, false, options)
		var mode: RaceMode = race.mode as RaceMode
		await _frames(240)
		var mines: int = 0
		for hazard: BombBase in mode._live_hazards():
			mines += 1 if hazard is BombMine else 0
		_check(mode.laps >= 1 and mode.laps <= 99 and mines <= RaceMode.MAX_MINES and _finite(race), "odd options %s: %d laps, %d mines, all finite" % [options, mode.laps, mines])
		await _drop(race)
	var race: MatchDirector = _match(3, false, {"start_delay": 0.0, "mine_interval": 0.0, "bomb_interval": 0.0, "cannon_interval": 0.0})
	await _start(race.mode as RaceMode)
	for member: TeamManager.Member in race.teams.members:
		member.actor().queue_free()
	await _frames(30)
	race.retire(null)
	_check(race.state == MatchDirector.State.PLAYING, "bodies removed in the middle of the race do no harm")
	await _until(func() -> bool: return race.teams.members.all(func(m: TeamManager.Member) -> bool: return m.alive), 300)
	_check(race.teams.members.all(func(m: TeamManager.Member) -> bool: return m.alive), "and they come back")
	await _drop(race)


func _other_arena() -> void:
	_registry.switch_arena(&"football")
	await _registry.arena_changed
	await _frames(2)
	var race: MatchDirector = _match(4, false, {"start_delay": 0.0})
	var mode: RaceMode = race.mode as RaceMode
	await _start(mode)
	await _frames(180)
	_check(mode.outer_radius > mode.inner_radius and mode.straight >= 0.0 and _finite(race), "an arena without a track gets one that fits")
	await _drop(race)
	_registry.switch_arena(&"lake")
	await _registry.arena_changed
	await _frames(2)


func _orphans() -> void:
	await _frames(10)
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 20:
		var race: MatchDirector = _match(4, false, {"start_delay": 0.0, "mine_interval": 0.1, "bomb_interval": 0.1, "cannon_interval": 0.1})
		await _frames(12)
		await _drop(race)
	await _frames(20)
	var after: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var left: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	_check(after <= nodes and left <= orphans, "20 races started and dropped: nodes %d -> %d, orphans %d -> %d" % [nodes, after, orphans, left])


# ------------------------------------------------------------------ a whole race
func _bot_race() -> void:
	var rule: GameModeRule = ArenaModes.rule_for(ArenaModes.match_at(&"lake", 0))
	var race: MatchDirector = _director(rule, 8, false)
	race.start()
	var mode: RaceMode = race.mode as RaceMode
	_laps_seen = 0
	mode.lap_done.connect(func(_member: TeamManager.Member, _laps: int) -> void: _laps_seen += 1)
	var finite: bool = true
	var ticks: int = int(RACE_SECONDS * Engine.physics_ticks_per_second)
	while race.state != MatchDirector.State.RESULTS and ticks > 0:
		ticks -= 30
		await _frames(30)
		finite = finite and _finite(race)
	_check(race.state == MatchDirector.State.RESULTS and mode.finishers.size() >= 2, "bots finish a three-lap race with mines and bombs (%.1f s)" % mode.race_seconds)
	_check(_laps_seen >= 8 and finite, "they get round again and again (%d laps in all)" % _laps_seen)
	await _drop(race)


# ------------------------------------------------------------------ helpers
func _match(count: int, team_mode: bool, options: Dictionary, human: bool = false) -> MatchDirector:
	var rule: GameModeRule = (load("res://config/modes/race.tres") as GameModeRule).duplicate(true) as GameModeRule
	rule.team_mode = team_mode
	for key: Variant in options:
		rule.options[StringName(str(key))] = options[key]
	var race: MatchDirector = _director(rule, count, human)
	race.start()
	return race


func _director(rule: GameModeRule, count: int, human: bool) -> MatchDirector:
	var race: MatchDirector = MatchDirector.new()
	race.rule = rule
	race.arena = _registry.arena
	race.spawn_registry = _registry
	race.auto_next_round = false
	_registry.arena.add_child(race)
	for index: int in count:
		if human and index == 0:
			race.add_player(1)
		else:
			race.add_bot(load(BOT) as BotProfile)
	return race


## Waits for green and keeps the bots standing, so that only the test moves them.
func _start(mode: RaceMode) -> void:
	await _until(func() -> bool: return mode.started, 900)
	for member: TeamManager.Member in mode.director.teams.members:
		_freeze(member)
	mode.director.member_spawned.connect(func(member: TeamManager.Member, _actor: SpazBody) -> void: _freeze.call_deferred(member))


func _freeze(member: TeamManager.Member) -> void:
	var body: SpazBody = member.actor()
	var brain: AIBrain = body.get_node_or_null(^"Brain") as AIBrain if body != null else null
	if brain != null:
		brain.guide = func(_brain: AIBrain) -> bool: return true


## Puts the runner in the middle of a sector for a moment.
func _visit(mode: RaceMode, member: TeamManager.Member, sector: int) -> void:
	var body: SpazBody = member.actor()
	if body == null:
		return
	body.teleport(Transform3D(Basis.IDENTITY, mode.track_point((float(sector) + 0.5) * TAU / 8.0, 0.85, 0.64)))
	await _frames(4)


func _lap(mode: RaceMode, member: TeamManager.Member) -> void:
	for sector: int in [0, 1, 2, 3, 4, 5, 6, 7, 0]:
		await _visit(mode, member, sector)


func _drop(race: MatchDirector) -> void:
	race.stop()
	race.get_parent().remove_child(race)
	race.queue_free()
	await _frames(4)


func _finite(race: MatchDirector) -> bool:
	for member: TeamManager.Member in race.teams.members:
		var body: SpazBody = member.actor()
		if body != null and not (body.global_position.is_finite() and body.velocity.is_finite()):
			return false
	return true


func _ray(from: Vector3, along: Vector3) -> Dictionary:
	return get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + along, 1))


func _until(condition: Callable, most: int) -> void:
	for i: int in most:
		if condition.call():
			return
		await get_tree().physics_frame


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL ", what)
