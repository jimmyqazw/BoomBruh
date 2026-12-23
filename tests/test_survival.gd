extends Node3D
## T-525: Survival, endless co-op waves on Doom Shroom (config/waves/survival.json).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_survival.tscn

const SHROOM: PackedScene = preload("res://scenes/arenas/arena_shroom.tscn")

var _checks: int = 0
var _failures: int = 0
var _arena: Node3D
var _ends: Array = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	EventBus.round_ended.connect(func(ids: Array[int]) -> void: _ends.append(ids.duplicate()))
	_arena = SHROOM.instantiate() as Node3D
	add_child(_arena)
	await _frames(2)
	await _generator()
	await _flow()
	await _wipe()
	await _extremes()
	await _cycles()
	print("T-525 SURVIVAL %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


## The waves drawn: one easy bot first, then more and harder ones, never more than ten.
func _generator() -> void:
	var director: MatchDirector = await _start(_rule(), 1)
	var mode: CoopWavesMode = director.mode as CoopWavesMode
	var kinds: Dictionary = CoopWavesMode._load_json(CoopWavesMode.KINDS_FILE)
	_check(mode.endless() and mode.waves.is_empty() and mode.hud_text().begins_with("WAVE 0") and not "/" in mode.hud_text(), "survival has no wave list and no last wave")
	var known: bool = true
	var bounded: bool = true
	var within: bool = true
	var first_easy: bool = true
	var bots: Dictionary[int, float] = {}
	var strength: Dictionary[int, float] = {}
	for wave: int in [1, 2, 3, 7, 14, 30]:
		var total: int = 0
		var points: int = 0
		for draw: int in 40:
			mode.rng.seed = draw * 97 + wave
			var entries: Array = mode.random_wave(wave)
			var top: int = 1 if wave <= 2 else (2 if wave == 3 else (3 if wave <= 6 else 4))
			var sum: int = 0
			for entry: Dictionary in entries:
				known = known and kinds.has(str(entry["bot"])) and is_finite(float(entry["angle"]))
				var value: int = int((kinds.get(str(entry["bot"]), {}) as Dictionary).get("points", 99))
				within = within and value <= top
				sum += value
			bounded = bounded and entries.size() >= 1 and entries.size() <= 10 and sum <= maxi(1, 3 * wave - 2)
			if wave == 1:
				first_easy = first_easy and entries.size() == 1 and sum == 1
			total += entries.size()
			points += sum
		bots[wave] = float(total) / 40.0
		strength[wave] = float(points) / maxf(1.0, float(total))
	_check(known, "every drawn bot is a known class at a real angle")
	_check(bounded and within, "1 to 10 bots, no more than 3N - 2 points, tiers as the wave allows")
	_check(first_easy, "wave 1 is one easy bot")
	_check(bots[1] < bots[3] and bots[3] < bots[7] and bots[7] <= bots[30], "more enemies as waves go on (%s)" % str(bots))
	_check(strength[2] < strength[7] and strength[7] < strength[30], "stronger enemies as waves go on (%s)" % str(strength))
	_check([mode.mines_for(-5), mode.mines_for(0), mode.mines_for(1), mode.mines_for(2), mode.mines_for(5), mode.mines_for(999)] == [0, 0, 0, 1, 4, 12], "mines: none in wave 1, one more each wave, at most 12")
	await _stop(director)


func _flow() -> void:
	var rule: GameModeRule = _rule()
	rule.options[&"seed"] = 525
	var director: MatchDirector = await _start(rule, 1)
	var mode: CoopWavesMode = director.mode as CoopWavesMode
	await _seconds(4.2)
	_check(mode.wave_number == 1 and mode.hud_text() == "WAVE 1", "wave 1 at 4 s (%s)" % mode.hud_text())
	await _seconds(4.5)
	_check(mode.living_bots() == 1 and mode.live_mines().is_empty(), "one enemy, no mines in wave 1")
	_check(mode.wave_number == 1, "the wave waits for its enemies to fall")
	var mines_ok: bool = true
	var clear: bool = true
	var home: Transform3D = director.teams.member(1).actor().global_transform
	for wave: int in range(2, 6):
		for step: int in 400:
			_hold(director, home)
			_kill_bots(mode)
			await _frames(4)
			if mode.wave_number >= wave:
				break
		_check(mode.wave_number == wave and not mode.victory and _ends.is_empty(),
			"clearing every enemy opens wave %d (at wave %d, player %s, rounds ended %d)" % [wave, mode.wave_number,
			"alive" if director.teams.member(1).alive else "dead", _ends.size()])
		for step: int in 38:  # 2.5 s: the bonus pause, then the wave and its mines
			_hold(director, home)
			await _frames(4)
		_hold(director, home)
		mines_ok = mines_ok and mode.live_mines().size() == mode.mines_for(wave)
		var player: SpazBody = director.teams.member(1).actor()
		for mine: BombMine in mode.live_mines():
			clear = clear and (player == null or mine.global_position.distance_to(player.global_position) >= 2.4)
	_check(mines_ok, "one more mine every wave (%d in wave %d)" % [mode.live_mines().size(), mode.wave_number])
	_check(clear, "no mine laid under the player")
	_check(mode.best_wave >= 4 and mode.bots_killed >= 4 and director.score(1) > 0, "kills and waves count (best %d, score %d)" % [mode.best_wave, director.score(1)])
	await _stop(director)


func _wipe() -> void:
	var director: MatchDirector = await _start(_rule(), 2)
	var mode: CoopWavesMode = director.mode as CoopWavesMode
	await _seconds(9.0)
	_ends.clear()
	_unprotect(director)
	(director.teams.member(1).actor().get_node("Health") as HealthComponent).kill()
	await _seconds(0.5)
	_check(_ends.is_empty() and not mode.defeat, "one of two down: the wave goes on")
	(director.teams.member(2).actor().get_node("Health") as HealthComponent).kill()
	await _seconds(1.0)
	_check(mode.defeat and _ends == [[]], "everyone down ends survival (%s)" % str(_ends))
	await _stop(director)


func _extremes() -> void:
	for start: int in [-500, 0, 999, 999999]:
		var rule: GameModeRule = _rule()
		rule.options[&"start_wave"] = start
		rule.options[&"seed"] = -7
		var director: MatchDirector = await _start(rule, 1)
		var mode: CoopWavesMode = director.mode as CoopWavesMode
		await _seconds(4.5)
		var expected: int = clampi(start, 1, 999)
		_check(mode.wave_number == expected, "start wave %d plays wave %d (%d)" % [start, expected, mode.wave_number])
		await _seconds(4.0)
		_check(mode.living_bots() <= 10 and mode.live_mines().size() <= 12, "start wave %d: at most 10 enemies and 12 mines (%d, %d)" % [start, mode.living_bots(), mode.live_mines().size()])
		await _stop(director)


func _cycles() -> void:
	await _frames(30)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 20:
		var rule: GameModeRule = _rule()
		rule.options[&"start_wave"] = 3
		var director: MatchDirector = await _start(rule, 1)
		await _frames(10 if i % 2 == 0 else 300)
		await _stop(director)
	await _frames(200)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans, "20 cycles leave no orphans")


func _kill_bots(mode: CoopWavesMode) -> void:
	for child: Node in mode.get_children():
		var health: HealthComponent = child.get_node_or_null("Health") as HealthComponent
		if child is SpazBody and health != null and not health.is_dead:
			health.kill()


func _rule() -> GameModeRule:
	return (load("res://config/waves/survival.tres") as GameModeRule).duplicate(true) as GameModeRule


func _start(rule: GameModeRule, players: int) -> MatchDirector:
	_ends.clear()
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


func _stop(director: MatchDirector) -> void:
	director.stop()
	director.queue_free()
	await _frames(3)


func _protect(director: MatchDirector) -> void:
	for member: TeamManager.Member in director.teams.members:
		var actor: SpazBody = member.actor()
		if actor != null:
			(actor.get_node("Health") as HealthComponent).grant_spawn_protection(60.0)


## Protection stops damage, not the push of a blast: a bomb thrown before its bomber was cleared can still send the
## standing player off the cap, which ends a one-player round. So the player is also put back where it stood.
func _hold(director: MatchDirector, home: Transform3D) -> void:
	_protect(director)
	var actor: SpazBody = director.teams.member(1).actor()
	if actor != null and actor.global_position.distance_to(home.origin) > 0.3:
		actor.teleport(home)


func _unprotect(director: MatchDirector) -> void:
	for member: TeamManager.Member in director.teams.members:
		var actor: SpazBody = member.actor()
		if actor != null:
			(actor.get_node("Health") as HealthComponent).grant_spawn_protection(0.0)


func _seconds(s: float) -> void:
	await _frames(roundi(s * 60.0))


## Counts are in 60ths of a second.
func _frames(n: int) -> void:
	for i: int in roundi(n * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("T-525 %s: %s" % ["PASS" if ok else "FAIL", label])
