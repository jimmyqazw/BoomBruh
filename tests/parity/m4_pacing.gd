extends Node3D
## T-498 pacing reference (PLAN.md §8 class B, info only: the original has no AI-vs-AI matches).
## Plays rounds with seats that never press anything plus bots, and prints round length, deaths
## per minute and meteor survival. Bots only hunt human seats, so these numbers describe the
## project's AI pressure, not real matches.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/parity/m4_pacing.tscn -- --rounds=20

const SHROOM: PackedScene = preload("res://scenes/arenas/arena_shroom.tscn")
const RAMPAGE: PackedScene = preload("res://scenes/arenas/arena_rampage.tscn")
const BOTS: Array[String] = ["res://config/bots/tier1_brawler.tres", "res://config/bots/tier1_bomber.tres",
	"res://config/bots/tier1_charger.tres", "res://config/bots/tier2_impact.tres"]
const ROUND_CAP_S: float = 300.0

var _rounds: int = 20
var _arena: Node3D


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--rounds="):
			_rounds = clampi(arg.trim_prefix("--rounds=").to_int(), 1, 200)
	_run.call_deferred()


func _run() -> void:
	var report: Dictionary = {}
	report["deathmatch"] = await _measure("res://config/modes/deathmatch.tres", SHROOM, 2, BOTS.size())
	report["elimination"] = await _measure("res://config/modes/elimination.tres", SHROOM, 2, BOTS.size())
	report["meteor"] = await _measure("res://config/modes/meteor.tres", RAMPAGE, 4, 0)
	print("M4_PACING ", JSON.stringify(report))
	get_tree().quit(0)


func _measure(rule_path: String, arena: PackedScene, seats: int, bots: int) -> Dictionary:
	if is_instance_valid(_arena):
		_arena.queue_free()
		await get_tree().physics_frame
	_arena = arena.instantiate() as Node3D
	add_child(_arena)
	await get_tree().physics_frame
	var lengths: Array[float] = []
	var rates: Array[float] = []
	var capped: int = 0
	for round_index: int in _rounds:
		var rule: GameModeRule = (load(rule_path) as GameModeRule).duplicate(true) as GameModeRule
		rule.time_limit_seconds = ROUND_CAP_S
		var director: MatchDirector = MatchDirector.new()
		director.rule = rule
		director.arena = _arena
		director.auto_next_round = false
		_arena.add_child(director)
		for seat: int in seats:
			director.add_player(ControlSource.MAX_SEATS)  # an unbound seat: stands still
		for i: int in bots:
			director.add_bot(load(BOTS[i % BOTS.size()]) as BotProfile)
		director.start()
		while is_instance_valid(director) and director.state != MatchDirector.State.RESULTS:
			await get_tree().physics_frame
		var seconds: float = director.round_seconds()
		var deaths: int = 0
		for member: TeamManager.Member in director.teams.members:
			deaths += member.deaths
		if seconds >= ROUND_CAP_S - 0.5:
			capped += 1
		lengths.append(seconds)
		rates.append(deaths / maxf(seconds / 60.0, 0.001))
		director.stop()
		director.queue_free()
		await get_tree().physics_frame
	return {"rounds": _rounds, "median_round_s": _median(lengths), "min_round_s": lengths.min(),
		"max_round_s": lengths.max(), "median_deaths_per_min": _median(rates), "hit_time_cap": capped}


static func _median(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var sorted: Array[float] = values.duplicate()
	sorted.sort()
	var mid: int = sorted.size() / 2
	return sorted[mid] if sorted.size() % 2 == 1 else (sorted[mid - 1] + sorted[mid]) * 0.5
