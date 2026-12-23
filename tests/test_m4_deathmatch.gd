extends Node3D
## T-402 R2: Death Match and Elimination rules (config/modes/deathmatch*.tres, elimination*.tres).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m4_deathmatch.tscn

const ARENA: PackedScene = preload("res://scenes/arenas/arena_shroom.tscn")
const RULES: Array[String] = ["deathmatch", "team_deathmatch", "elimination", "team_elimination"]

var _checks: int = 0
var _failures: int = 0
var _arena: Node3D
var _ends: Array = []


func _ready() -> void:
	_arena = ARENA.instantiate() as Node3D
	add_child(_arena)
	_run.call_deferred()


func _run() -> void:
	EventBus.round_ended.connect(func(ids: Array[int]) -> void: _ends.append(ids.duplicate()))
	for id: String in RULES:
		var rule: GameModeRule = _rule(id)
		_check(rule != null and rule.is_valid() and rule.mode_script == DeathmatchMode, "%s.tres loads with DeathmatchMode" % id)
	await _free_for_all()
	await _teams()
	await _elimination()
	await _team_elimination()
	await _edges()
	await _credit()
	print("T-402 DEATHMATCH %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _free_for_all() -> void:
	var rule: GameModeRule = _rule("deathmatch")
	rule.respawn_multiplier = 0.0
	var director: MatchDirector = await _start(rule, 3)
	var mode: DeathmatchMode = director.mode as DeathmatchMode
	_check(mode.target == 5, "free-for-all target: 5 kills x team size 1 = %d" % mode.target)
	_kill(director, 2, 1)
	_check(director.score(1) == 1, "enemy kill +1")
	_kill(director, 1, -1)
	_check(director.score(1) == 0, "suicide -1")
	_kill(director, 3, -1)
	_check(director.score(3) == 0, "suicide never goes below 0")
	await _seconds(1.2)
	_kill(director, 2, 0)
	_check(director.score(2) == 0 and director.score(1) == 0, "a fall without a killer takes nothing below 0")
	await _seconds(1.2)
	_check(_actor(director, 2) != null, "killer-less death still respawns")
	_ends.clear()
	for i: int in 5:
		await _seconds(1.1)
		_unprotect(director)
		_kill(director, 2 + i % 2, 1)
	_check(director.score(1) == 5 and director.state == MatchDirector.State.ENDING, "fifth kill starts the end delay")
	await _seconds(0.6)
	_check(_ends == [[1]], "P1 wins once (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)
	rule = _rule("deathmatch")
	rule.options[&"allow_negative_scores"] = true
	director = await _start(rule, 2)
	_kill(director, 1, -1)
	_check(director.score(1) == -1, "allow_negative_scores keeps -1")
	director.queue_free()
	await _frames(2)


func _teams() -> void:
	var rule: GameModeRule = _rule("team_deathmatch")
	rule.respawn_multiplier = 0.0
	var director: MatchDirector = await _start(rule, 3, [1, 1, 2])
	var mode: DeathmatchMode = director.mode as DeathmatchMode
	_check(mode.target == 10, "team target: 5 x largest team 2 = %d" % mode.target)
	_kill(director, 3, 1)
	_check(director.score(1) == 1 and director.score(2) == 0, "enemy kill +1 to the killer's team")
	_kill(director, 2, 1)
	_check(director.score(2) == 1 and director.score(1) == 1, "team kill gives the other team +1")
	await _seconds(1.2)
	_unprotect(director)
	_kill(director, 3, -1)
	_check(director.score(1) == 2, "suicide gives the other team +1")
	director.set_score(1, 9)
	director.set_score(2, 9)
	await _seconds(1.2)
	_unprotect(director)
	_ends.clear()
	var one: SpazBody = _actor(director, 1)
	var three: SpazBody = _actor(director, 3)
	_hit(three, one)
	await _frames(6)  # 0.1 s later, still inside the 0.5 s end delay
	_hit(one, three)
	await _seconds(0.6)
	_check(_ends == [[]], "both teams reach 10 inside the end delay: draw (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)


func _elimination() -> void:
	var rule: GameModeRule = _rule("elimination")
	var director: MatchDirector = await _start(rule, 3)
	_ends.clear()
	await _seconds(2.0)
	_kill(director, 3, 1)
	await _seconds(3.5)
	_check(_actor(director, 3) == null and director.teams.member(3).out, "one life: no respawn")
	_check(director.score(1) == 0, "elimination gives no kill points")
	_check(director.score(3) == 2, "eliminated player's score is whole seconds survived (%d)" % director.score(3))
	_kill(director, 2, 1)
	await _seconds(0.6)
	_check(_ends == [[1]], "last one standing wins (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)
	rule = _rule("elimination")
	rule.lives = 3
	rule.respawn_multiplier = 0.0
	director = await _start(rule, 2)
	for i: int in 2:
		_kill(director, 2, 1)
		await _seconds(1.2)
		_unprotect(director)
	_check(_actor(director, 2) != null and director.teams.member(2).lives_left == 1, "3 lives: back twice, one left")
	director.queue_free()
	await _frames(2)
	director = await _start(_rule("elimination"), 2)
	_ends.clear()
	var one: SpazBody = _actor(director, 1)
	var two: SpazBody = _actor(director, 2)
	_hit(two, one)
	_hit(one, two)
	await _seconds(0.7)
	_check(_ends == [[]], "both last players out in the same step: draw (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)
	rule = _rule("elimination")
	rule.lives = 2
	rule.time_limit_seconds = 1.0
	director = await _start(rule, 2)
	_ends.clear()
	_kill(director, 2, 1)
	await _seconds(1.7)
	_check(_ends == [[1]], "time limit: more lives left wins (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)


func _team_elimination() -> void:
	var rule: GameModeRule = _rule("team_elimination")
	rule.lives = 2
	rule.options[&"balance_total_lives"] = true
	var director: MatchDirector = await _start(rule, 3, [1, 1, 2])
	_check(director.teams.member(3).lives_left == 4 and director.teams.member(1).lives_left == 2,
		"balanced lives: lone player gets 4, pair 2 each")
	director.queue_free()
	await _frames(2)
	rule = _rule("team_elimination")
	rule.options[&"solo_mode"] = true
	rule.respawn_multiplier = 0.0
	director = await _start(rule, 4, [1, 1, 2, 2])
	_check(_actor(director, 1) != null and _actor(director, 2) == null and _actor(director, 3) != null
		and _actor(director, 4) == null, "solo: one player per team on the field")
	_ends.clear()
	_kill(director, 1, 3)
	await _seconds(1.2)
	_check(_actor(director, 2) != null and _ends.is_empty(), "solo: teammate enters when the first is out")
	_unprotect(director)
	_kill(director, 2, 3)
	await _seconds(0.6)
	_check(_ends == [[2]], "team 2 wins when team 1 runs out (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)


func _edges() -> void:
	for bad: Variant in [0, -5, "x", NAN, 1e12]:
		var rule: GameModeRule = _rule("deathmatch")
		rule.options[&"kills_per_player"] = bad
		var director: MatchDirector = await _start(rule, 2)
		var target: int = (director.mode as DeathmatchMode).target
		_check(target >= 1 and target <= 1000, "kills_per_player %s gives target %d" % [str(bad), target])
		director.queue_free()
		await _frames(2)
	var director: MatchDirector = await _start(_rule("deathmatch"), 2)
	_ends.clear()
	var victim: SpazBody = _actor(director, 2)
	for i: int in 30:
		_hit(victim, _actor(director, 1))
		await _frames(3)
	_check(director.score(1) == 1, "30 rapid hits on one body score once (%d)" % director.score(1))
	director.queue_free()
	await _frames(150)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 50:
		director = await _start(_rule(RULES[i % RULES.size()]), 2)
		_kill(director, 2, 1)
		director.queue_free()
		await _frames(1)
	await _frames(150)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans, "50 mode cycles leave no orphans")


## T-718: in teams every death gives somebody a point: falls, a dead bomber's bomb, and being thrown off.
func _credit() -> void:
	var rule: GameModeRule = _rule("team_deathmatch")
	rule.respawn_multiplier = 0.0
	var director: MatchDirector = await _start(rule, 2, [1, 2] as Array[int])
	_kill(director, 1, 0)
	_check(director.score(2) == 1 and director.score(1) == 0, "falling off gives the other side a point (%d)" % director.score(2))
	await _seconds(1.2)
	_unprotect(director)
	var bomber: SpazBody = _actor(director, 2)
	var bomb: BombBase = (load("res://scenes/weapons/bomb_basic.tscn") as PackedScene).instantiate() as BombBase
	bomb.source = bomber
	_kill(director, 2, 0)
	_check(director.score(1) == 1, "and the other way round")
	bomber.free()
	await _seconds(1.2)
	_unprotect(director)
	var victim: SpazBody = _actor(director, 1)
	EventBus.publish_entity_hit(victim, 10000.0, 0.0, null, &"bomb", bomb._source_id)
	_check(director.score(2) == 2 and director.teams.member(2).kills == 1 and director.teams.member(1).suicides == 1, "a dead bomber's bomb still counts for them")
	bomb.free()
	await _seconds(1.2)
	_unprotect(director)
	EventBus.character_handled.emit(_actor(director, 1), _actor(director, 2))
	_kill(director, 1, 0)
	_check(director.score(2) == 3 and director.teams.member(2).kills == 2, "thrown off the edge counts for the thrower")
	director.queue_free()
	await _frames(2)


func _rule(id: String) -> GameModeRule:
	var rule: GameModeRule = load("res://config/modes/%s.tres" % id) as GameModeRule
	return rule.duplicate(true) as GameModeRule if rule != null else null


func _start(rule: GameModeRule, players: int, team_of: Array[int] = []) -> MatchDirector:
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = _arena
	_arena.add_child(director)
	for i: int in players:
		director.add_player(i + 1, team_of[i] if i < team_of.size() else 0)
	director.start()
	await _frames(3)
	_unprotect(director)
	return director


## Kills member `victim`: by member `killer`, -1 for an own bomb, 0 for a plain fall.
func _kill(director: MatchDirector, victim: int, killer: int) -> void:
	var body: SpazBody = _actor(director, victim)
	if body == null:
		_check(false, "member %d is alive to be killed" % victim)
		return
	if killer > 0:
		_hit(body, _actor(director, killer))
	elif killer < 0:
		EventBus.publish_entity_hit(body, 10000.0, 0.0, null, &"bomb")
	else:
		EventBus.publish_entity_fell_out(body)


func _hit(target: SpazBody, source: SpazBody) -> void:
	if target != null:
		EventBus.publish_entity_hit(target, 10000.0, 0.0, source, &"punch")


func _actor(director: MatchDirector, id: int) -> SpazBody:
	var member: TeamManager.Member = director.teams.member(id)
	return member.actor() if member != null and member.alive else null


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
	print("T-402 %s: %s" % ["PASS" if ok else "FAIL", label])
