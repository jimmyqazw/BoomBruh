extends Node3D
## T-499 M4 M-GATE: every mode in one rotation through PlaylistManager, twice (the second lap is
## the soak: nodes, orphans and static memory must come back), five back-to-back rounds of one
## match, and the extension check (a mode written at run time, a playlist entry built in code).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m4_gate.tscn

const GAMES: Array[Array] = [
	["res://config/modes/deathmatch.tres", "shroom"], ["res://config/modes/team_deathmatch.tres", "bridgit"],
	["res://config/modes/elimination.tres", "rampage"], ["res://config/modes/team_elimination.tres", "crag"],
	["res://config/modes/ctf.tres", "bridgit"], ["res://config/modes/keep_away.tres", "crag"],
	["res://config/modes/koth.tres", "shroom"], ["res://config/modes/meteor.tres", "rampage"],
	["res://config/modes/football.tres", "football"], ["res://config/modes/hockey.tres", "hockey"],
	["res://config/modes/race.tres", "lake"],
	["res://config/waves/onslaught_rookie.tres", "football"], ["res://config/waves/onslaught_pro.tres", "shroom"],
	["res://config/waves/onslaught_uber.tres", "football"], ["res://config/waves/runaround_rookie.tres", "football"],
	["res://config/waves/runaround_pro.tres", "football"], ["res://config/waves/runaround_uber.tres", "football"],
]
const BOTS: Array[String] = ["res://config/bots/tier1_brawler.tres", "res://config/bots/tier1_bomber.tres",
	"res://config/bots/tier2_impact.tres", "res://config/bots/tier1_charger.tres"]
const LAPS: int = 2
const SECONDS_PER_GAME: float = 20.0
const MEMORY_DRIFT_BYTES: float = 4.0 * 1_048_576.0

var _checks: int = 0
var _failures: int = 0
var _registry: ArenaRegistry
var _results: Array = []
var _started: Array = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_registry = ArenaRegistry.new()
	add_child(_registry)
	await _rotation()
	await _five_rounds()
	await _decoupling()
	print("T-499 M4_GATE %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _rotation() -> void:
	var manager: PlaylistManager = PlaylistManager.new()
	manager.registry = _registry
	manager.pause_seconds = 0.5
	manager.scores_path = ""
	for game: Array in GAMES:
		manager.games.append({"mode": game[0], "arena": game[1], "rule": {}, "options": {}})
	manager.series = &"ffa"
	manager.ffa_series_points = 999  # the rotation is the test, not the series
	manager.game_started.connect(func(n: int, rule: GameModeRule, arena: StringName) -> void: _started.append([n, rule.mode_id, arena]))
	manager.game_finished.connect(func(r: Dictionary) -> void: _results.append(r))
	add_child(manager)
	manager.add_player(1)
	manager.add_player(2)
	for path: String in BOTS:
		manager.add_bot(load(path) as BotProfile)
	var marks: Array = []
	for lap: int in LAPS:
		_results.clear()
		_started.clear()
		_check(manager.start(), "lap %d starts" % (lap + 1))
		for index: int in GAMES.size():
			await _play_one(manager, index, lap)
		manager.stop()
		await _frames(120)
		marks.append([int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)),
			int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)),
			Performance.get_monitor(Performance.MEMORY_STATIC)])
		_check(_results.size() == GAMES.size() and _started.size() == GAMES.size(),
			"lap %d: %d games started, %d results" % [lap + 1, _started.size(), _results.size()])
		_check(_directors() == 0 and _actors() == 0, "lap %d: nothing left after stop" % (lap + 1))
	print("T-499 SOAK nodes %s orphans %s static_mb %s" % [str([marks[0][0], marks[1][0]]), str([marks[0][1], marks[1][1]]),
		str([snappedf(marks[0][2] / 1_048_576.0, 0.01), snappedf(marks[1][2] / 1_048_576.0, 0.01)])])
	_check(marks[1][0] == marks[0][0] and marks[1][1] == marks[0][1], "second lap: node and orphan counts come back")
	_check(absf(marks[1][2] - marks[0][2]) <= MEMORY_DRIFT_BYTES, "second lap: static memory within 4 MB")
	manager.queue_free()
	await _frames(3)


func _play_one(manager: PlaylistManager, index: int, lap: int) -> void:
	var want: Array = GAMES[index]
	await _until(func() -> bool: return manager.game_number == index + 1 and is_instance_valid(manager.director), 240)
	var director: MatchDirector = manager.director
	var label: String = "lap %d game %d %s@%s" % [lap + 1, index + 1, want[0].get_file().get_basename(), want[1]]
	if director == null:
		_check(false, label + ": started")
		return
	var finite: bool = true
	var peak_actors: int = 0
	var frames: int = roundi(SECONDS_PER_GAME * Engine.physics_ticks_per_second)
	for frame: int in frames:
		await get_tree().physics_frame
		if _results.size() > index:
			break
		if frame % 30 == 0:
			finite = finite and _finite()
			peak_actors = maxi(peak_actors, _actors())
			if _directors() != 1:
				finite = false
	var played: float = director.round_seconds() if is_instance_valid(director) else 0.0
	if _results.size() <= index and is_instance_valid(director):
		director.request_end()
	await _until(func() -> bool: return _results.size() > index, 240)
	var arena_ok: bool = _registry.active_id == StringName(want[1])
	_check(arena_ok and finite and peak_actors >= 1 and _results.size() == index + 1,
		"%s: %.1f s, one director, %d+ actors, finite, one result" % [label, played, peak_actors])


func _five_rounds() -> void:
	_registry.switch_arena(&"shroom")
	await _frames(3)
	var rule: GameModeRule = (load("res://config/modes/deathmatch.tres") as GameModeRule).duplicate(true) as GameModeRule
	rule.options[&"kills_per_player"] = 2
	rule.time_limit_seconds = 60.0
	rule.results_seconds = 1.0
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = _registry.arena
	director.spawn_registry = _registry
	_registry.arena.add_child(director)
	director.add_player(1)
	for path: String in BOTS:
		director.add_bot(load(path) as BotProfile)
	director.add_bot(load(BOTS[0]) as BotProfile)
	var ends: Array = []
	var counts: Array[int] = []
	var on_end: Callable = func(_w: Array[int]) -> void: ends.append(1)
	var on_start: Callable = func(_n: int) -> void: counts.append(_live_nodes(_registry.arena))
	EventBus.round_ended.connect(on_end)
	EventBus.round_started.connect(on_start)
	director.start()
	await _until(func() -> bool: return ends.size() >= 5, 60 * 70 * 5)
	EventBus.round_ended.disconnect(on_end)
	EventBus.round_started.disconnect(on_start)
	print("T-499 FIVE_ROUNDS live arena nodes at round start %s" % str(counts))
	_check(ends.size() >= 5, "five rounds start, fight and end in a row (%d)" % ends.size())
	# Live nodes in the arena when each round starts (the world is cleared, nobody spawned yet).
	_check(counts.size() >= 5 and counts.max() == counts.min(), "live arena nodes identical at every round start %s" % str(counts))
	director.stop()
	director.queue_free()
	await _frames(5)
	_check(_actors() == 0, "no actors after the match")


## A mode written at run time and a playlist entry built in code play without touching the
## director, the playlist or any mode script.
func _decoupling() -> void:
	var script: GDScript = GDScript.new()
	script.source_code = "extends GameMode\nvar steps: int = 0\n\nfunc tick(_delta: float) -> void:\n" \
		+ "\tsteps += 1\n\tif steps == 60:\n\t\tdirector.add_score(director.teams.team_ids()[0], 3)\n\t\tdirector.request_end()\n"
	_check(script.reload() == OK, "runtime mode script compiles")
	var rule: GameModeRule = GameModeRule.new()
	rule.mode_id = &"gate_custom"
	rule.mode_script = script
	rule.team_mode = false
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = _registry.arena
	director.spawn_registry = _registry
	director.auto_next_round = false
	_registry.arena.add_child(director)
	director.add_player(1)
	director.add_player(2)
	var winners: Array = []
	director.round_finished.connect(func(w: Array[int]) -> void: winners.append(w.duplicate()))
	director.start()
	await _until(func() -> bool: return not winners.is_empty(), 300)
	_check(director.mode.get_script() == script and winners == [[1]], "runtime mode plays and decides the round (%s)" % str(winners))
	director.stop()
	director.queue_free()
	await _frames(3)
	var manager: PlaylistManager = PlaylistManager.new()
	manager.registry = _registry
	manager.games = [{"mode": "res://config/modes/koth.tres", "arena": "crag", "team_mode": true,
		"rule": {"target_score": 2}, "options": {"hill_radius": 3.0}}]
	manager.auto_advance = false
	add_child(manager)
	manager.add_player(1)
	manager.add_player(2)
	manager.start()
	await _until(func() -> bool: return is_instance_valid(manager.director) and _registry.active_id == &"crag", 240)
	var koth: KothMode = manager.director.mode as KothMode if is_instance_valid(manager.director) else null
	_check(koth != null and is_equal_approx(koth.radius, 3.0) and manager.director.rule.team_mode,
		"code-built playlist entry: team KOTH on Crag with a 3 m hill")
	manager.stop()
	manager.queue_free()
	await _frames(3)


func _finite() -> bool:
	if not is_instance_valid(_registry.arena):
		return true
	for node: Node in _registry.arena.find_children("*", "PhysicsBody3D", true, false):
		var body: Node3D = node as Node3D
		if not body.global_position.is_finite():
			return false
		if body is RigidBody3D and not (body as RigidBody3D).linear_velocity.is_finite():
			return false
		if body is SpazBody and not (body as SpazBody).velocity.is_finite():
			return false
	return true


## Nodes under `root` that are not queued for deletion (queued subtrees are skipped whole).
func _live_nodes(root: Node) -> int:
	if not is_instance_valid(root) or root.is_queued_for_deletion():
		return 0
	var total: int = 1
	for child: Node in root.get_children():
		total += _live_nodes(child)
	return total


func _directors() -> int:
	return get_tree().get_nodes_in_group(MatchDirector.GROUP).size()


func _actors() -> int:
	if not is_instance_valid(_registry.arena):
		return 0
	var count: int = 0
	for node: Node in _registry.arena.find_children("*", "SpazBody", true, false):
		if not node.is_queued_for_deletion():
			count += 1
	return count


func _until(condition: Callable, max_frames: int) -> void:
	for i: int in max_frames:
		if condition.call():
			return
		await get_tree().physics_frame


## Counts are in 60ths of a second.
func _frames(n: int) -> void:
	for i: int in roundi(n * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("T-499 %s: %s" % ["PASS" if ok else "FAIL", label])
