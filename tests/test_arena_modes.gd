extends Node3D
## Every match of every arena (config/arena_modes.json) is allowed by the original's map list, starts, and stays playable.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_arena_modes.tscn [-- --arena=football]

const NEEDS: Dictionary[String, String] = {"deathmatch": "melee", "team_deathmatch": "melee", "elimination": "melee",
	"team_elimination": "melee", "ctf": "team_flag", "keep_away": "keep_away", "football": "football", "hockey": "hockey", "race": "race", "survival": "melee"}
const FIRST: Dictionary[String, String] = {"football": "football", "hockey": "hockey", "bridgit": "ctf", "rampage": "meteor",
	"shroom": "deathmatch", "crag": "team_elimination", "lake": "race", "rail": "deathmatch"}
const FRAMES: int = 240

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var only: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--arena="):
			only = arg.trim_prefix("--arena=")
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ArenaModes.PATH)) as Dictionary
	_check((data["arenas"] as Dictionary).size() == ArenaRegistry.MAPS.size(), "every arena has matches")
	_check(ArenaModes.matches(&"nowhere").is_empty() and ArenaModes.match_at(&"nowhere", 3).is_empty()
		and ArenaModes.rule_for({}) == null, "an unknown arena gives nothing")
	var registry: ArenaRegistry = ArenaRegistry.new()
	add_child(registry)
	for id: StringName in ArenaRegistry.MAPS:
		if not only.is_empty() and String(id) != only:
			continue
		registry.switch_arena(id)
		await registry.arena_changed
		await get_tree().physics_frame
		var types: Array = (data["arenas"] as Dictionary)[String(id)]["play_types"] as Array
		var list: Array[Dictionary] = ArenaModes.matches(id)
		_check(ArenaModes.match_at(id, -1) == list[-1] and ArenaModes.match_at(id, list.size()) == list[0], "%s: match numbers wrap" % id)
		for i: int in list.size():
			await _play(registry, id, list[i], types, i)
	registry.queue_free()
	print("ARENA MODES %s %d/%d checks passed" % [only, _checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _play(registry: ArenaRegistry, id: StringName, entry: Dictionary, types: Array, index: int) -> void:
	var rule: GameModeRule = ArenaModes.rule_for(entry)
	var tag: String = "%s #%d %s" % [id, index + 1, entry.get("title", "?")]
	_check(rule != null, tag + ": rule builds")
	if rule == null:
		return
	var mode_id: String = String(rule.mode_id)
	_check(id == &"rampage" if mode_id == "meteor" else types.has(NEEDS.get(mode_id, "?")), tag + ": the original plays it here")
	if index == 0:
		_check(FIRST[String(id)] == mode_id, tag + ": signature match first")
	for key: Variant in entry["rule"] as Dictionary:
		_check(is_equal_approx(float(rule.get(str(key))), float(entry["rule"][key])), "%s: %s applied" % [tag, key])
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = registry.arena
	director.spawn_registry = registry
	registry.arena.add_child(director)
	for n: int in 8:
		director.add_bot(load("res://config/bots/tier1_brawler.tres") as BotProfile)
	_check(director.start(), tag + ": starts")
	var mode: GameMode = director.mode
	var most: int = 0
	for f: int in FRAMES:
		await get_tree().physics_frame
		var alive: int = 0
		for member: TeamManager.Member in director.teams.members:
			alive += 1 if member.alive else 0
		most = maxi(most, alive)
		if f == 90:
			_objects(mode, tag)
	var room: int = mini(8, rule.maximum_players)  # co-op survival takes four, as in the original
	_check(most == room, "%s: all %d players get in (%d)" % [tag, room, most])
	_check(director.teams.team_ids().size() == (rule.team_count if rule.team_mode else 8), tag + ": teams")
	director.stop()
	registry.arena.remove_child(director)
	director.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame


## Flags, ball and puck lie on the map where they were put, a second and a half into the match.
func _objects(mode: GameMode, tag: String) -> void:
	if mode is CtfMode:
		var ctf: CtfMode = mode as CtfMode
		_check(ctf.bases.size() == 2 and ctf.bases[1].distance_to(ctf.bases[2]) > 4.0, tag + ": two bases apart")
		for team: int in ctf.bases:
			_check(_floor_under(ctf.bases[team]), "%s: base %d on the floor" % [tag, team])
			_check(is_instance_valid(ctf.flags.get(team)), "%s: flag %d stands" % [tag, team])
	elif mode is KeepAwayMode:
		var keep: KeepAwayMode = mode as KeepAwayMode
		_check(_floor_under(keep.start_point) and is_instance_valid(keep.flag), tag + ": the flag starts on the floor")
	elif mode is BallSportsMode:
		_check((mode as BallSportsMode).ball_live(), tag + ": the ball is in play")


func _floor_under(at: Vector3) -> bool:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.3, at + Vector3.DOWN * 3.0, 1)
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL ", what)
