extends Node3D
## T-406 R3: Onslaught and Runaround co-op waves (config/waves/).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m4_coop.tscn

const FOOTBALL: PackedScene = preload("res://scenes/arenas/arena_football.tscn")
const SHROOM: PackedScene = preload("res://scenes/arenas/arena_shroom.tscn")
const PRESETS: Array[String] = ["onslaught_rookie", "onslaught_pro", "onslaught_uber",
	"runaround_rookie", "runaround_pro", "runaround_uber"]

var _checks: int = 0
var _failures: int = 0
var _arena: Node3D
var _ends: Array = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	EventBus.round_ended.connect(func(ids: Array[int]) -> void: _ends.append(ids.duplicate()))
	_data()
	await _use(FOOTBALL)
	await _onslaught_flow()
	await _onslaught_wipe()
	await _runaround()
	await _targeting()
	await _use(SHROOM)
	await _pro_ring()
	await _extremes()
	await _cycles()
	print("T-406 COOP %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _data() -> void:
	var kinds: Dictionary = CoopWavesMode._load_json(CoopWavesMode.KINDS_FILE)
	var profiles_ok: bool = kinds.size() == 16
	for name: String in kinds:
		var kind: Dictionary = kinds[name] as Dictionary
		profiles_ok = profiles_ok and load(str(kind["profile"])) is BotProfile
	_check(profiles_ok, "16 original bot classes map to loadable profiles")
	for preset: String in PRESETS:
		var rule: GameModeRule = _rule(preset)
		var data: Dictionary = CoopWavesMode._load_json(str(rule.options["wave_file"]))
		var table: Dictionary = data["waves_by_players"] as Dictionary
		var ok: bool = rule.is_valid() and rule.teams() == 1 and table.size() == 4
		for players: String in table:
			var waves: Array = table[players] as Array
			ok = ok and waves.size() == 6
			for wave: Variant in waves:
				for entry: Variant in wave as Array:
					var info: Dictionary = entry as Dictionary
					ok = ok and (not info.has("bot") or kinds.has(str(info["bot"])))
		_check(ok, "%s: 6 waves for 1-4 players, known bots" % preset)
	var rookie: Dictionary = (CoopWavesMode._load_json("res://config/waves/onslaught_rookie.json")["waves_by_players"]) as Dictionary
	_check((rookie["1"] as Array)[0].size() == 1 and (rookie["3"] as Array)[0].size() == 2,
		"Rookie wave 1: one Charger, a second one above 2 players")
	var pro: Dictionary = (CoopWavesMode._load_json("res://config/waves/onslaught_pro.json")["waves_by_players"]) as Dictionary
	var first: Array = (pro["1"] as Array)[0] as Array
	_check(first.size() == 4 and is_equal_approx(float((first[0] as Dictionary)["angle"]), -44.0),
		"Pro wave 1 (1 player, PRO entry included): 4 bots from -44 deg, as the original spacing gives")


func _onslaught_flow() -> void:
	var director: MatchDirector = await _start(_rule("onslaught_rookie"), 1)
	var mode: CoopWavesMode = director.mode as CoopWavesMode
	_check(mode.variant == &"onslaught" and mode.waves.size() == 6, "Rookie loads 6 waves")
	await _seconds(3.9)
	_check(mode.wave_number == 0, "no wave before 4 s")
	await _seconds(0.3)
	_check(mode.wave_number == 1 and mode.time_bonus == 40, "wave 1 at 4 s, time bonus 2 x 20 = 40 (%d)" % mode.time_bonus)
	await _seconds(4.2)
	_check(mode.bots_spawned == 0, "bot waits for its 3.97 s warning")
	await _seconds(0.5)
	_check(mode.bots_spawned == 1 and mode.living_bots() == 1, "Charger appears after the warning")
	await _seconds(1.5)
	var bonus: int = mode.time_bonus
	_check(bonus == 37, "time bonus shrinks from 5 s into the wave (%d)" % bonus)
	_kill_bots(mode, true)
	await _seconds(2.1)
	_check(mode.bots_killed == 1 and director.score(1) >= 20 + bonus, "one-hit kill 10 x 2 plus time bonus (%d)" % director.score(1))
	await _seconds(1.2)
	_check(mode.wave_number == 2, "next wave after the bonus pause")
	_ends.clear()
	for step: int in 900:
		_protect(director)
		_kill_bots(mode, false)
		await _frames(4)
		if not _ends.is_empty():
			break
	_check(mode.victory and _ends == [[1]], "clearing wave 6 wins (%s, wave %d)" % [str(_ends), mode.wave_number])
	_check(mode.bots_spawned == 1 + 2 + 2 + 4 + 3 + 3, "every Rookie bot for 1 player spawned (%d)" % mode.bots_spawned)
	director.queue_free()
	await _frames(3)


func _onslaught_wipe() -> void:
	var director: MatchDirector = await _start(_rule("onslaught_uber"), 2)
	var mode: CoopWavesMode = director.mode as CoopWavesMode
	await _seconds(9.0)
	_check(mode.living_bots() == 3, "Uber wave 1 (2 players): 2 turrets + Explodey, the 4th waits for Delay 4 (%d)" % mode.living_bots())
	var statics: int = 0
	for child: Node in mode.get_children():
		var movement: MovementComponent = child.get_node_or_null("Movement") as MovementComponent
		if movement != null and movement.control is CoopWavesMode.StationaryControl:
			statics += 1
			_check(movement.control.move_vector().length() <= CoopWavesMode.AIM_INPUT + 0.0001
				and movement.control.run_strength() == 0.0, "static bot only turns, never walks or runs")
	_check(statics >= 1, "ProStatic turrets use the stationary control (%d)" % statics)
	_ends.clear()
	var first: TeamManager.Member = director.teams.member(1)
	_unprotect(director)
	(first.actor().get_node("Health") as HealthComponent).kill()
	await _seconds(0.5)
	_check(_ends.is_empty() and not mode.defeat, "one of two down: the wave goes on")
	_check(not director.is_waiting(first), "onslaught: no timed respawn, back at a later wave")
	(director.teams.member(2).actor().get_node("Health") as HealthComponent).kill()
	await _seconds(1.0)
	_check(mode.defeat and _ends == [[]], "everyone down: defeat (%s)" % str(_ends))
	director.queue_free()
	await _frames(3)


func _runaround() -> void:
	var rule: GameModeRule = _rule("runaround_pro")
	var director: MatchDirector = await _start(rule, 1)
	var mode: CoopWavesMode = director.mode as CoopWavesMode
	_check(mode.variant == &"runaround" and mode.lives == 10, "Runaround starts with 10 lives")
	await _seconds(2.2)
	_check(mode.wave_number == 1 and mode.time_bonus == 150, "wave 1 at 2 s, time bonus 150")
	await _seconds(2.0)
	_check(mode.bots_spawned >= 2, "walkers leave the start (%d)" % mode.bots_spawned)
	var walker: CharacterBody3D = _first_bot(mode)
	var x0: float = walker.global_position.x if walker != null else 0.0
	await _seconds(1.5)
	_check(walker != null and is_instance_valid(walker) and walker.global_position.x > x0 + 0.5,
		"walkers head for the exit along their lane")
	var leaks: int = mode.leaks
	if is_instance_valid(walker):
		walker.global_position = Vector3(11.5, 0.7, 0.0)
	await _frames(3)
	_check(mode.leaks == leaks + 1 and mode.lives == 9 and not is_instance_valid(walker), "a walker at the exit is removed and costs a life")
	_ends.clear()
	mode.lives = 1
	await _frames(1)
	var next: CharacterBody3D = _first_bot(mode)
	if next == null:
		await _seconds(1.5)
		next = _first_bot(mode)
	if next != null:
		next.global_position = Vector3(11.5, 0.7, 0.0)
	await _seconds(1.0)
	_check(mode.lives == 0 and mode.defeat and _ends == [[]], "the last life leaking is defeat (%s)" % str(_ends))
	director.queue_free()
	await _frames(3)
	director = await _start(_rule("runaround_rookie"), 1)
	mode = director.mode as CoopWavesMode
	_unprotect(director)
	var member: TeamManager.Member = director.teams.member(1)
	(member.actor().get_node("Health") as HealthComponent).kill()
	await _frames(2)
	_check(director.is_waiting(member) and is_equal_approx(mode.respawn_delay(member), 3.0), "runaround respawn after 2 + 1 player s")
	director.queue_free()
	await _frames(3)


## T-498: in a match bots pick enemies by team (bots included), never teammates.
func _targeting() -> void:
	var rule: GameModeRule = (load("res://config/modes/team_deathmatch.tres") as GameModeRule).duplicate(true) as GameModeRule
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = _arena
	_arena.add_child(director)
	var brawler: BotProfile = load("res://config/bots/tier1_brawler.tres") as BotProfile
	director.add_bot(brawler, 1)
	director.add_bot(brawler, 1)
	director.add_bot(brawler, 2)
	director.start()
	await _frames(3)
	var a: CharacterBody3D = director.teams.member(1).actor()
	var mate: CharacterBody3D = director.teams.member(2).actor()
	var enemy: CharacterBody3D = director.teams.member(3).actor()
	a.global_position = Vector3(0.0, 0.7, 0.0)
	mate.global_position = Vector3(1.0, 0.7, 0.0)
	enemy.global_position = Vector3(4.0, 0.7, 0.0)
	await _frames(2)
	var senses: AIPerception = AIPerception.new()
	_check(senses.target(a) == enemy, "team game: a bot skips its closer teammate and targets the enemy bot")
	director.queue_free()
	await _frames(3)
	director = await _start(_rule("onslaught_rookie"), 1)
	var mode: CoopWavesMode = director.mode as CoopWavesMode
	await _seconds(8.7)
	var bot: CharacterBody3D = _first_bot(mode)
	var player: CharacterBody3D = director.teams.member(1).actor()
	_check(bot != null and senses.target(bot) == player, "co-op: wave bots go for the player")
	director.queue_free()
	await _frames(3)


func _pro_ring() -> void:
	var director: MatchDirector = await _start(_rule("onslaught_pro"), 1)
	var mode: CoopWavesMode = director.mode as CoopWavesMode
	await _seconds(9.2)
	var on_floor: bool = mode.bots_spawned == 4
	var centre: Vector3 = director.arena_centre()
	for child: Node in mode.get_children():
		var bot: CharacterBody3D = child as CharacterBody3D
		if bot != null:
			on_floor = on_floor and bot.global_position.y > centre.y - 3.0 and not director.out_of_bounds(bot.global_position)
	_check(on_floor, "Pro ring spawns 4 bots on the Doom Shroom floor (%d)" % mode.bots_spawned)
	director.queue_free()
	await _frames(3)


func _extremes() -> void:
	for bad: Variant in ["", "res://nope.json", 5, NAN]:
		var rule: GameModeRule = _rule("onslaught_rookie")
		rule.options[&"wave_file"] = bad
		_ends.clear()
		var director: MatchDirector = await _start(rule, 1)
		await _seconds(1.0)
		_check(_ends == [[]], "bad wave file %s ends the round cleanly" % str(bad))
		director.queue_free()
		await _frames(2)
	var rule: GameModeRule = _rule("runaround_uber")
	rule.options[&"lives"] = -5
	var director: MatchDirector = await _start(rule, 4)
	var mode: CoopWavesMode = director.mode as CoopWavesMode
	_check(mode.lives == 1, "negative lives clamp to 1")
	for i: int in 40:
		mode.tick(0.5)
	_check(mode.wave_number >= 1 and is_finite(float(mode.time_bonus)), "delta 0.5 steps stay finite")
	for i: int in 600:
		_kill_bots(mode, false)
		await _frames(1)
	var finite: bool = true
	for child: Node in mode.get_children():
		if child is CharacterBody3D:
			finite = finite and (child as CharacterBody3D).global_position.is_finite()
	_check(finite, "Uber with 4 players: bots killed the frame they spawn, no NaN")
	director.queue_free()
	await _frames(3)


func _cycles() -> void:
	await _frames(200)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 50:
		var director: MatchDirector = await _start(_rule(PRESETS[i % PRESETS.size()]), 1 + i % 4)
		await _frames(1)
		director.queue_free()
		await _frames(1)
	await _frames(200)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans, "50 cycles leave no orphans")


func _kill_bots(mode: CoopWavesMode, one_hit: bool) -> void:
	for child: Node in mode.get_children():
		var health: HealthComponent = child.get_node_or_null("Health") as HealthComponent
		if health != null and not health.is_dead:
			if not one_hit:  # two recorded hits: the 5 x points_mult kill
				EventBus.entity_damaged.emit(child as Node3D, 1.0, 0.0, null, &"test")
				EventBus.entity_damaged.emit(child as Node3D, 1.0, 0.0, null, &"test")
			health.kill()


func _first_bot(mode: CoopWavesMode) -> CharacterBody3D:
	for child: Node in mode.get_children():
		var health: HealthComponent = child.get_node_or_null("Health") as HealthComponent
		if child is CharacterBody3D and health != null and not health.is_dead and not child.is_queued_for_deletion():
			return child as CharacterBody3D
	return null


func _use(scene: PackedScene) -> void:
	if is_instance_valid(_arena):
		_arena.queue_free()
		await _frames(2)
	_arena = scene.instantiate() as Node3D
	add_child(_arena)
	await _frames(2)


func _rule(id: String) -> GameModeRule:
	return (load("res://config/waves/%s.tres" % id) as GameModeRule).duplicate(true) as GameModeRule


func _start(rule: GameModeRule, players: int) -> MatchDirector:
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = _arena
	_arena.add_child(director)
	for i: int in players:
		director.add_player(i + 1, 1)
	director.start()
	await _frames(3)
	_protect(director)
	return director


func _protect(director: MatchDirector) -> void:
	for member: TeamManager.Member in director.teams.members:
		var actor: CharacterBody3D = member.actor()
		if actor != null:
			(actor.get_node("Health") as HealthComponent).grant_spawn_protection(60.0)


func _unprotect(director: MatchDirector) -> void:
	for member: TeamManager.Member in director.teams.members:
		var actor: CharacterBody3D = member.actor()
		if actor != null:
			(actor.get_node("Health") as HealthComponent).grant_spawn_protection(0.0)


func _seconds(s: float) -> void:
	await _frames(roundi(s * Engine.physics_ticks_per_second))


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("T-406 %s: %s" % ["PASS" if ok else "FAIL", label])
