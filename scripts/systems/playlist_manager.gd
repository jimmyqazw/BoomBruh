class_name PlaylistManager
extends Node
## Plays a playlist of (mode rule, arena) games as a series, like BombSquad 1.8.11's multi-team
## sessions (_multiteamsession.py, _freeforallsession.py, _dualteamsession.py):
## - Games come from a JSON in config/playlists/ (`games`: mode .tres, arena id, team_mode and
##   rule/option overrides). Order is kept, or shuffled like ShuffleList: up to 4 tries to avoid
##   repeating the last game's map or mode, refilled when used up.
## - Between games everything is torn down: the director stops and is freed with its mode, actors
##   and items; the next game builds fresh on the playlist's arena.
## - Teams series: one point per won game, best of `series_length` (first to 4). Free-for-all:
##   placement points (AwardCalc.ffa_point_awards) until a single leader reaches 24. Co-op lists
##   rate each game with stars against the local best scores instead.
## - Player stats (score, kills, deaths, self-kills) add up over the series for the awards.

## A game is built and about to start: nobody has spawned yet.
signal game_prepared(what: MatchDirector)
signal game_started(number: int, rule: GameModeRule, arena_id: StringName)
signal game_finished(result: Dictionary)
signal series_finished(result: Dictionary)

const MAX_PLAYERS: int = 8
const MAX_LOCAL_SCORES: int = 100

@export_file("*.json") var playlist_path: String = "res://config/playlists/default_teams.json"
@export var registry: ArenaRegistry
@export var shuffle: bool = false
@export_range(1, 99) var series_length: int = AwardCalc.TEAM_SERIES_LENGTH
@export_range(1, 999) var ffa_series_points: int = AwardCalc.FFA_SERIES_POINTS
## Next game after this pause (the rule's results time when negative); false waits for next_game().
@export var auto_advance: bool = true
@export var pause_seconds: float = -1.0
## Local best scores per co-op level for the star rating.
@export var scores_path: String = "user://coop_scores.json"
@export var score_label: Label
@export var banner_label: Label

var games: Array[Dictionary] = []
var series: StringName = &"teams"
var players: Array[Dictionary] = []
## TeamManager.looks of every team game.
var team_looks: Array[int] = []
var totals: Dictionary[int, int] = {}
var game_number: int = 0
var director: MatchDirector
var current: Dictionary = {}
var last_result: Dictionary = {}
var running: bool = false

var _queue: Array[Dictionary] = []
var _last: Dictionary = {}
var _members: Array = []
var _pause_left: float = -1.0
var _waiting_arena: bool = false
var _failed_starts: int = 0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	if games.is_empty():
		load_playlist(playlist_path)


func _exit_tree() -> void:
	# Leaving the tree may be the game quitting: free the match now, while its world and physics still exist.
	# Queued, it would be deleted after them, and its characters' joints and bodies could not be freed.
	_teardown(true)


## Reads a playlist JSON; false (and an empty list) when it is missing or has no usable game.
func load_playlist(path: String) -> bool:
	games.clear()
	_queue.clear()
	_last = {}
	if path.is_empty() or not FileAccess.file_exists(path):
		push_warning("PlaylistManager: missing playlist '%s'" % path)
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return false
	var data: Dictionary = parsed
	series = StringName(str(data.get("series", "teams")))
	for game: Variant in data.get("games", []) as Array:
		if game is Dictionary and ResourceLoader.exists(str((game as Dictionary).get("mode", ""))) \
				and ArenaRegistry.MAPS.has(StringName(str((game as Dictionary).get("arena", "")))):
			games.append(game)
	return not games.is_empty()


func is_ffa() -> bool:
	return series == &"ffa"


func is_coop() -> bool:
	return series == &"coop"


## Players stay in this order (and on these teams) for the whole series.
func add_player(seat: int, team: int = 0) -> bool:
	return _add({"seat": clampi(seat, 1, ControlSource.MAX_SEATS), "profile": null, "team": team})


func add_bot(profile: BotProfile, team: int = 0) -> bool:
	return _add({"seat": 0, "profile": profile, "team": team})


func _add(entry: Dictionary) -> bool:
	if running or players.size() >= MAX_PLAYERS:
		return false
	if int(entry["team"]) <= 0:
		entry["team"] = players.size() % 2 + 1
	entry.merge(_zero_stats())
	players.append(entry)
	return true


static func _zero_stats() -> Dictionary:
	return {"score": 0, "kills": 0, "deaths": 0, "suicides": 0, "games": 0}


func start() -> bool:
	if running or players.is_empty() or games.is_empty() or not _registry_ready():
		return false
	running = true
	game_number = 0
	_reset_series()
	next_game()
	return true


func stop() -> void:
	running = false
	_pause_left = -1.0
	_waiting_arena = false
	_teardown()


func _reset_series() -> void:
	totals.clear()
	for player: Dictionary in players:
		player.merge(_zero_stats(), true)


## Ends the current game (if any) and starts the next one from the list.
func next_game() -> void:
	if not running:
		return
	_pause_left = -1.0
	_teardown()
	current = pull_next()
	if current.is_empty() or not _registry_ready():
		stop()
		return
	var arena_id: StringName = StringName(str(current["arena"]))
	if registry.active_id == arena_id and is_instance_valid(registry.arena) and registry.arena.is_inside_tree():
		_launch.call_deferred(registry.arena)
		return
	_waiting_arena = true
	if not registry.arena_changed.is_connected(_on_arena_changed):
		registry.arena_changed.connect(_on_arena_changed)
	if not registry.switch_arena(arena_id):
		_waiting_arena = false
		_skip_failed()


## The next game spec, ShuffleList style.
func pull_next() -> Dictionary:
	if games.is_empty():
		return {}
	if _queue.is_empty():
		_queue = games.duplicate()
	var index: int = 0
	if shuffle:
		for attempt: int in 4:
			index = _rng.randi_range(0, _queue.size() - 1)
			var test: Dictionary = _queue[index]
			if _queue.size() > 1 and not _last.is_empty():
				if test.get("arena") == _last.get("arena") or test.get("mode") == _last.get("mode"):
					continue
			break
	var picked: Dictionary = _queue.pop_at(index)
	_last = picked
	return picked


func seed_shuffle(value: int) -> void:
	_rng.seed = value


## The rule for one playlist entry: the mode's .tres with the entry's overrides.
static func build_rule(entry: Dictionary) -> GameModeRule:
	var base: GameModeRule = load(str(entry.get("mode", ""))) as GameModeRule if ResourceLoader.exists(str(entry.get("mode", ""))) else null
	if base == null:
		return null
	var rule: GameModeRule = base.duplicate(true) as GameModeRule
	if entry.has("team_mode"):
		rule.team_mode = bool(entry["team_mode"])
	var fields: Dictionary = entry.get("rule", {}) as Dictionary
	for key: Variant in fields:
		var name: String = str(key)
		if name in ["target_score", "lives", "time_limit_seconds", "respawn_multiplier", "friendly_fire", "team_count"]:
			var value: Variant = fields[key]
			if (value is float or value is int) and is_finite(float(value)):
				rule.set(name, value)
			elif value is bool:
				rule.set(name, value)
	var options: Dictionary = entry.get("options", {}) as Dictionary
	for key: Variant in options:
		rule.options[StringName(str(key))] = options[key]
	return rule if rule.is_valid() else null


func _on_arena_changed(_id: StringName, arena: Node3D) -> void:
	if not _waiting_arena:
		return
	_waiting_arena = false
	_launch(arena)


func _launch(arena: Node3D) -> void:
	if not running or not is_instance_valid(arena) or not arena.is_inside_tree() or is_instance_valid(director):
		return
	var rule: GameModeRule = build_rule(current)
	if rule == null:
		_skip_failed()
		return
	director = MatchDirector.new()
	director.name = "PlaylistDirector"
	director.rule = rule
	director.arena = arena
	director.spawn_registry = registry
	director.auto_next_round = false
	director.teams.looks = team_looks.duplicate()
	director.score_label = score_label
	director.banner_label = banner_label
	arena.add_child(director)
	_members.clear()
	for player: Dictionary in players:
		var team: int = int(player["team"]) if rule.team_mode else 0
		var member: TeamManager.Member = director.add_bot(player["profile"] as BotProfile, team) \
			if player["seat"] == 0 else director.add_player(int(player["seat"]), team)
		_members.append(member)
	director.round_finished.connect(_on_round_finished)
	game_prepared.emit(director)
	if not director.start():
		_skip_failed()
		return
	var drops: PowerupSpawner = PowerupSpawner.for_match(director)
	if drops != null:
		director.add_child(drops)
	_failed_starts = 0
	game_number += 1
	game_started.emit(game_number, rule, StringName(str(current["arena"])))


func _skip_failed() -> void:
	_teardown()
	_failed_starts += 1
	if _failed_starts >= maxi(games.size(), 1) * 2:
		push_warning("PlaylistManager: no game in '%s' could start" % playlist_path)
		stop()
		return
	next_game.call_deferred()


func _on_round_finished(winners: Array[int]) -> void:
	if not is_instance_valid(director):
		return
	var records: Array = []
	for i: int in players.size():
		var member: TeamManager.Member = _members[i] if i < _members.size() else null
		var record: Dictionary = {"id": i + 1, "team": _series_team(i, member), "score": 0, "kills": 0,
			"deaths": 0, "suicides": 0}
		if member != null:
			for stat: String in ["score", "kills", "deaths", "suicides"]:
				record[stat] = member.get(stat)
				players[i][stat] = int(players[i][stat]) + int(member.get(stat))
			players[i]["games"] = int(players[i]["games"]) + 1
		records.append(record)
	var scores: Dictionary = {}
	for team: int in director.scores():
		scores[_series_id(team)] = director.score(team)
	var series_winners: Array[int] = []
	for team: int in winners:
		series_winners.append(_series_id(team))
	var result: Dictionary = {"game": game_number, "mode": current.get("mode"), "arena": current.get("arena"),
		"winners": series_winners, "scores": scores, "players": records}
	if is_coop():
		result["rating"] = record_coop_score(str(current.get("mode")), director.score(1))
	else:
		var points: Dictionary = AwardCalc.game_points(is_ffa(), players.size(), scores, series_winners)
		for team: Variant in points:
			totals[int(team)] = totals.get(int(team), 0) + int(points[team])
		for team: Variant in scores:
			if not totals.has(int(team)):
				totals[int(team)] = 0
		result["points"] = points
		result["totals"] = totals.duplicate()
	last_result = result
	game_finished.emit(result)
	var target: int = ffa_series_points if is_ffa() else AwardCalc.team_series_target(series_length)
	var champion: int = 0 if is_coop() else AwardCalc.series_winner(is_ffa(), totals, target)
	if champion != 0:
		var series_result: Dictionary = {"winner": champion, "totals": totals.duplicate(),
			"awards": AwardCalc.awards(series_records(), champion, is_ffa()), "players": series_records()}
		last_result["series"] = series_result
		series_finished.emit(series_result)
		_reset_series()
	if auto_advance:
		var pause: float = pause_seconds if is_finite(pause_seconds) and pause_seconds >= 0.0 \
			else director.active_rule().results_delay()
		_pause_left = clampf(pause, 0.0, 60.0)


## Series-wide records (ids are player positions, 1-based) for the awards.
func series_records() -> Array:
	var out: Array = []
	for i: int in players.size():
		var player: Dictionary = players[i]
		out.append({"id": i + 1, "team": _series_team(i, null), "score": int(player["score"]),
			"kills": int(player["kills"]), "deaths": int(player["deaths"]), "suicides": int(player["suicides"])})
	return out


## Teams series count fixed team ids; a free-for-all counts each player (id = position).
func _series_team(index: int, _member: TeamManager.Member) -> int:
	return index + 1 if is_ffa() else int(players[index]["team"])


func _series_id(director_team: int) -> int:
	if not is_ffa():
		return director_team
	for i: int in _members.size():
		var member: TeamManager.Member = _members[i]
		if member != null and member.team == director_team:
			return i + 1
	return director_team


func _physics_process(delta: float) -> void:
	if _pause_left < 0.0 or not is_finite(delta):
		return
	_pause_left -= clampf(delta, 0.0, 0.5)
	if _pause_left <= 0.0:
		_pause_left = -1.0
		next_game()


func _teardown(now: bool = false) -> void:
	if is_instance_valid(director):
		if director.round_finished.is_connected(_on_round_finished):
			director.round_finished.disconnect(_on_round_finished)
		director.stop()
		var parent: Node = director.get_parent()
		if parent != null:
			parent.remove_child(director)
		if now:
			director.free()
		else:
			director.queue_free()
	director = null
	_members.clear()


func _registry_ready() -> bool:
	return is_instance_valid(registry) and registry.is_inside_tree() and not registry.is_queued_for_deletion()


# --- Co-op stars ---------------------------------------------------------------------------------

## Adds a co-op score to the local table and rates it: {rank, total, rating, stars, best_rating}.
func record_coop_score(level: String, score: int) -> Dictionary:
	var table: Dictionary = _load_scores()
	var entry: Dictionary = table.get(level, {"scores": [], "rating": 0.0}) as Dictionary
	var scores: Array = entry.get("scores", []) as Array
	scores.append(maxi(score, 0))
	scores.sort_custom(func(a: Variant, b: Variant) -> bool: return int(a) > int(b))
	if scores.size() > MAX_LOCAL_SCORES:
		scores.resize(MAX_LOCAL_SCORES)
	var rank: int = scores.find(maxi(score, 0)) + 1
	var value: float = AwardCalc.rating(rank, scores.size()) if score > 0 else 0.0
	entry["scores"] = scores
	entry["rating"] = maxf(float(entry.get("rating", 0.0)), value)  # like Level.set_rating: only rises
	table[level] = entry
	_save_scores(table)
	return {"rank": rank, "total": scores.size(), "rating": value, "stars": AwardCalc.stars(value),
		"best_rating": float(entry["rating"]), "best_stars": AwardCalc.stars(float(entry["rating"]))}


## The best stars earned on a co-op level (its mode file), for the menus.
static func best_stars(level: String, path: String = "user://coop_scores.json") -> int:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
	var entry: Variant = (parsed as Dictionary).get(level) if parsed is Dictionary else null
	return AwardCalc.stars(float((entry as Dictionary).get("rating", 0.0))) if entry is Dictionary else 0


func _load_scores() -> Dictionary:
	if scores_path.is_empty() or not FileAccess.file_exists(scores_path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(scores_path))
	return parsed if parsed is Dictionary else {}


func _save_scores(table: Dictionary) -> void:
	if scores_path.is_empty():
		return
	var file: FileAccess = FileAccess.open(scores_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(table))
