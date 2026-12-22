extends Node3D
## T-407 R2: playlist rotation, series points, awards and co-op stars.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m4_playlist.tscn

const SCORES: String = "user://test_m4_playlist_scores.json"

var _checks: int = 0
var _failures: int = 0
var _registry: ArenaRegistry
var _started: Array = []
var _finished: Array = []
var _series: Array = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_awards()
	_rules()
	_registry = ArenaRegistry.new()
	add_child(_registry)
	await _rotation()
	await _series_points()
	await _coop()
	await _guards()
	await _cycles()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCORES))
	print("T-407 PLAYLIST %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _awards() -> void:
	_check(AwardCalc.ffa_point_awards(1) == [] and AwardCalc.ffa_point_awards(2) == [6]
		and AwardCalc.ffa_point_awards(3) == [6, 3] and AwardCalc.ffa_point_awards(5) == [8, 4, 2]
		and AwardCalc.ffa_point_awards(8) == [8, 4, 2, 1], "FFA placement points 6 / 6-3 / 8-4-2 / 8-4-2-1")
	_check(AwardCalc.team_series_target(7) == 4 and AwardCalc.team_series_target(1) == 1, "best of 7 is first to 4")
	var four: Dictionary = {1: 5, 2: 3, 3: 3, 4: 0}
	_check(AwardCalc.game_points(true, 4, four, [1] as Array[int]) == {1: 8, 2: 4, 3: 4, 4: 2}, "tied places share points")
	_check(AwardCalc.game_points(true, 3, {1: 2, 2: 2, 3: 2}, [] as Array[int]).is_empty(), "FFA all tied: a draw gives nothing")
	_check(AwardCalc.game_points(false, 4, {1: 3, 2: 1}, [1] as Array[int]) == {1: 1}, "teams: the winner takes one game")
	_check(AwardCalc.game_points(false, 4, {1: 1, 2: 1}, [] as Array[int]).is_empty(), "teams draw: nobody scores")
	_check(AwardCalc.series_winner(true, {1: 24, 2: 24}, 24) == 0 and AwardCalc.series_winner(true, {1: 26, 2: 24}, 24) == 1
		and AwardCalc.series_winner(false, {1: 3, 2: 2}, 4) == 0, "series ends only past the target with a single leader")
	var records: Array = [
		{"id": 1, "team": 1, "score": 9, "kills": 4, "deaths": 1, "suicides": 0},
		{"id": 2, "team": 2, "score": 7, "kills": 4, "deaths": 3, "suicides": 2},
		{"id": 3, "team": 1, "score": 2, "kills": 0, "deaths": 3, "suicides": 1},
	]
	var given: Array[Dictionary] = AwardCalc.awards(records, 1, false)
	var by: Dictionary = {}
	for award: Dictionary in given:
		by[award["award"]] = award["id"]
	_check(by == {AwardCalc.MVP: 1, AwardCalc.MOST_KILLS: 2, AwardCalc.MOST_DEATHS: 3, AwardCalc.MOST_SUICIDES: 2},
		"MVP from the winning team; ties go to the later player as in the original (%s)" % str(by))
	var ffa: Array[Dictionary] = AwardCalc.awards([{"id": 1, "score": 1, "kills": 0, "deaths": 0, "suicides": 0}], 1, true)
	_check(ffa.size() == 2 and ffa[0]["award"] == AwardCalc.MOST_KILLS, "FFA has no MVP; no self-kill award without self-kills")
	_check(AwardCalc.awards([], 1, false).is_empty(), "no players, no awards")
	_check(is_equal_approx(AwardCalc.rating(1, 1), 10.0) and is_equal_approx(AwardCalc.rating(2, 5), 7.5)
		and is_equal_approx(AwardCalc.rating(5, 5), 0.0) and AwardCalc.rating(0, 0) == 0.0, "rating 10 x (1 - (rank-1)/(total-1))")
	_check(AwardCalc.stars(10.0) == 3 and AwardCalc.stars(9.5) == 3 and AwardCalc.stars(9.4) == 2 and AwardCalc.stars(7.5) == 2
		and AwardCalc.stars(0.1) == 1 and AwardCalc.stars(0.0) == 0 and AwardCalc.stars(NAN) == 0 and AwardCalc.stars(-3.0) == 0,
		"stars: 9.5 / 7.5 / above 0")


func _rules() -> void:
	var manager: PlaylistManager = PlaylistManager.new()
	var ok: bool = manager.load_playlist("res://config/playlists/default_teams.json")
	var valid: bool = ok and manager.games.size() == 16 and not manager.is_ffa()
	for game: Dictionary in manager.games:
		var rule: GameModeRule = PlaylistManager.build_rule(game)
		valid = valid and rule != null and rule.team_mode
	_check(valid, "default teams list: 16 games, every rule builds in team mode")
	var first: GameModeRule = PlaylistManager.build_rule(manager.games[0])
	_check(first.mode_id == &"ctf" and first.target_score == 3 and is_equal_approx(first.time_limit_seconds, 600.0)
		and is_equal_approx(first.option_float(&"flag_idle_return_time", 0.0), 30.0), "CTF on Bridgit keeps the original settings")
	ok = manager.load_playlist("res://config/playlists/default_ffa.json")
	var dm: GameModeRule = PlaylistManager.build_rule(manager.games[0])
	_check(ok and manager.is_ffa() and manager.games.size() == 9 and dm.option_int(&"kills_per_player", 0, 0, 99) == 10
		and not dm.team_mode, "default FFA list: 9 games, DM to 10 kills per player")
	var epic: GameModeRule = PlaylistManager.build_rule({"mode": "res://config/modes/deathmatch.tres",
		"rule": {"respawn_multiplier": 0.25, "lives": NAN, "target_score": "x"}, "options": {"epic": true}})
	_check(epic != null and is_equal_approx(epic.respawn_multiplier, 0.25) and epic.option_bool(&"epic", false),
		"overrides apply; bad values are ignored")
	_check(PlaylistManager.build_rule({"mode": "res://nope.tres"}) == null and not manager.load_playlist("res://nope.json"),
		"missing mode or playlist is refused")
	manager.free()


func _rotation() -> void:
	var manager: PlaylistManager = _manager("res://config/playlists/default_ffa.json")
	manager.pause_seconds = 0.0
	manager.add_player(1)
	manager.add_player(2)
	_check(manager.start(), "FFA series starts")
	var baseline: int = -1
	var leftovers: bool = false
	var arenas: Array = []
	for game: int in manager.games.size():
		await _until(func() -> bool: return manager.game_number == game + 1 and is_instance_valid(manager.director), 120)
		var director: MatchDirector = manager.director
		if director == null:
			break
		arenas.append(_registry.active_id)
		if game == 0:
			await _frames(5)
		leftovers = leftovers or _count_directors() != 1
		await _frames(2)
		director.request_end()
		await _until(func() -> bool: return manager.game_number == game + 2 or not manager.running, 120)
		if game == 0:
			baseline = _registry.arena.get_child_count() if is_instance_valid(_registry.arena) else -1
	_check(arenas.size() == 9, "all 9 FFA games played in turn (%d)" % arenas.size())
	_check(arenas.slice(0, 4) == [&"shroom", &"bridgit", &"rampage", &"crag"], "playlist order and arenas kept (%s)" % str(arenas.slice(0, 4)))
	_check(not leftovers, "exactly one director alive at any time")
	_check(_started.size() == 10 and _finished.size() == 9, "one start and one result per game (%d/%d)" % [_started.size(), _finished.size()])
	manager.stop()
	await _frames(3)
	_check(_count_directors() == 0 and _count_actors() == 0, "stop leaves no director, actors or items")
	manager.queue_free()
	await _frames(2)
	manager = _manager("res://config/playlists/default_teams.json")
	manager.shuffle = true
	manager.seed_shuffle(7)
	var picks: Array = []
	var repeats: int = 0
	for i: int in manager.games.size():
		var next: Dictionary = manager.pull_next()
		picks.append(next)
		if i > 0 and (next["arena"] == picks[i - 1]["arena"]):
			repeats += 1
	var unique: Dictionary = {}
	for pick: Dictionary in picks:
		unique[pick] = true
	_check(unique.size() == 16, "shuffle plays every game once per pass")
	_check(repeats <= 4, "shuffle mostly avoids repeating the last map (%d repeats)" % repeats)
	manager.queue_free()
	await _frames(2)


func _series_points() -> void:
	_series.clear()
	var manager: PlaylistManager = _manager("res://config/playlists/default_teams.json")
	var tdm: Dictionary = {"mode": "res://config/modes/team_deathmatch.tres", "arena": "shroom", "team_mode": true}
	manager.games = [tdm, tdm.merged({"arena": "crag"}), tdm, tdm.merged({"arena": "bridgit"})]
	manager.pause_seconds = 0.0
	manager.add_player(1)
	manager.add_player(2)
	manager.add_player(3)
	manager.add_player(4)
	manager.start()
	for game: int in 4:
		await _until(func() -> bool: return manager.game_number == game + 1 and is_instance_valid(manager.director), 120)
		var director: MatchDirector = manager.director
		await _frames(3)
		var red: TeamManager.Member = director.teams.member(1)
		var blue: TeamManager.Member = director.teams.member(2)
		red.kills += 2
		blue.suicides += 1 if game < 2 else 0
		red.score += 5
		director.set_score(1, 99)
		director.request_end()
		await _until(func() -> bool: return manager.last_result.get("game", 0) == game + 1, 120)
	_check(manager.last_result.has("series") and _series.size() == 1,
		"team 1 wins 4 games: series over (best of 7) (%s)" % str(manager.last_result.get("totals")))
	var result: Dictionary = _series[0] if not _series.is_empty() else {}
	var by: Dictionary = {}
	for award: Dictionary in result.get("awards", []) as Array:
		by[award["award"]] = [award["id"], award["value"]]
	_check(result.get("winner") == 1 and by.get(AwardCalc.MVP, [0])[0] == 1, "MVP is the top scorer of the winning team")
	_check(by.get(AwardCalc.MOST_KILLS) == [1, 8] and by.get(AwardCalc.MOST_SUICIDES) == [2, 2],
		"series totals: 8 kills, 2 self-kills (%s)" % str(by))
	_check(manager.totals.is_empty(), "the next series starts from zero")
	manager.stop()
	manager.queue_free()
	await _frames(3)


func _coop() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SCORES))
	var manager: PlaylistManager = _manager("res://tests/fixtures/coop_levels.json")
	manager.scores_path = SCORES
	_check(manager.is_coop() and manager.games.size() == 6, "co-op list: 6 wave levels")
	var first: Dictionary = manager.record_coop_score("level", 500)
	_check(first["rank"] == 1 and first["stars"] == 3, "first score: rank 1 of 1, three stars")
	for score: int in [900, 800, 700, 100]:
		manager.record_coop_score("level", score)
	var mid: Dictionary = manager.record_coop_score("level", 750)
	_check(mid["rank"] == 3 and mid["total"] == 6 and is_equal_approx(mid["rating"], 6.0) and mid["stars"] == 1,
		"750 ranks 3 of 6: rating 6.0, one star")
	_check(mid["best_stars"] == 3, "the best rating is kept")
	var zero: Dictionary = manager.record_coop_score("level", 0)
	_check(zero["stars"] == 0, "zero score: no star")
	manager.add_player(1)
	manager.pause_seconds = 0.0
	manager.start()
	await _until(func() -> bool: return is_instance_valid(manager.director), 120)
	manager.director.request_end()
	await _until(func() -> bool: return manager.last_result.has("rating"), 120)
	_check(manager.last_result.has("rating") and not manager.last_result.has("series"), "co-op game rated, no series")
	manager.stop()
	manager.queue_free()
	await _frames(3)


func _guards() -> void:
	var manager: PlaylistManager = _manager("res://config/playlists/default_teams.json")
	_check(not manager.start(), "no players: no start")
	for i: int in 10:
		manager.add_player(1)
	_check(manager.players.size() == 8, "at most 8 players")
	manager.start()
	_check(not manager.add_player(2) and not manager.start(), "no joining or restarting while running")
	for i: int in 20:
		manager.next_game()  # rapid skipping
	await _frames(10)
	_check(_count_directors() <= 1, "rapid next_game calls keep one director")
	manager.stop()
	manager.stop()
	manager.queue_free()
	await _frames(3)
	var broken: PlaylistManager = _manager("res://config/playlists/default_teams.json")
	broken.games = [{"mode": "res://config/modes/ctf.tres", "arena": "shroom", "rule": {"target_score": -9}}]
	broken.add_player(1)
	broken.start()
	await _frames(20)
	_check(not broken.running and _count_directors() == 0, "a list where nothing can start stops itself")
	broken.queue_free()
	await _frames(2)


func _cycles() -> void:
	await _frames(120)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 50:
		var manager: PlaylistManager = _manager("res://config/playlists/default_ffa.json" if i % 2 else "res://config/playlists/default_teams.json")
		manager.add_player(1)
		manager.add_player(2)
		manager.start()
		await _frames(2)
		manager.next_game()
		await _frames(2)
		manager.queue_free()
		await _frames(1)
	await _frames(120)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans, "50 playlist cycles leave no orphans")
	_check(_count_directors() == 0 and _count_actors() == 0, "nothing left in the arena")


func _manager(path: String) -> PlaylistManager:
	_started.clear()
	_finished.clear()
	var manager: PlaylistManager = PlaylistManager.new()
	manager.playlist_path = path
	manager.registry = _registry
	manager.game_started.connect(func(n: int, _r: GameModeRule, _a: StringName) -> void: _started.append(n))
	manager.game_finished.connect(func(r: Dictionary) -> void: _finished.append(r))
	manager.series_finished.connect(func(r: Dictionary) -> void: _series.append(r))
	add_child(manager)
	return manager


func _count_directors() -> int:
	return get_tree().get_nodes_in_group(MatchDirector.GROUP).size()


func _count_actors() -> int:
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
	print("T-407 %s: %s" % ["PASS" if ok else "FAIL", label])
