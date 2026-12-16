extends Node3D
## T-401 R3: MatchDirector, TeamManager and GameModeRule on a real arena (Doom Shroom).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m4_director.tscn

const ARENA: PackedScene = preload("res://scenes/arenas/arena_shroom.tscn")
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")


## Test mode: one point per kill, own bombs cost a point; first to target_score requests the end.
class KillMode extends GameMode:
	var deaths: Array[String] = []

	func on_member_died(member: TeamManager.Member, killer: TeamManager.Member, suicide: bool) -> void:
		deaths.append("%d<%s%s" % [member.id, str(killer.id) if killer != null else "-", "!" if suicide else ""])
		if killer != null:
			director.add_score(killer.team, 1)
		elif suicide:
			director.add_score(member.team, -1)
		for team: int in director.scores():
			if rule.has_winning_score(director.score(team)):
				director.request_end()


var _checks: int = 0
var _failures: int = 0
var _arena: Node3D
var _ends: Array = []
var _punches: int = 0


func _ready() -> void:
	_arena = ARENA.instantiate() as Node3D
	add_child(_arena)
	_run.call_deferred()


func _run() -> void:
	EventBus.round_ended.connect(_on_round_ended)
	EventBus.punch_thrown.connect(func(_a: Node3D) -> void: _punches += 1)
	_rule_helpers()
	_team_manager()
	await _flow()
	await _attribution_and_ties()
	await _time_limit_and_reset()
	await _friendly_fire()
	await _lives_and_abilities()
	await _fuzz()
	await _cycles()
	print("T-401 DIRECTOR %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _rule_helpers() -> void:
	var rule: GameModeRule = GameModeRule.new()
	var table: Array[float] = []
	for size: int in [1, 2, 3, 4, 9, 0, -3]:
		table.append(rule.respawn_seconds(size))
	_check(table == [3.0, 5.0, 6.0, 7.0, 7.0, 3.0, 3.0], "standard respawn 1/2/3/4+ = 3/5/6/7 s: %s" % str(table))
	rule.respawn_multiplier = 0.0
	_check(rule.respawn_seconds(4) == 1.0, "respawn never below 1 s")
	rule.respawn_multiplier = 0.5
	_check(rule.respawn_seconds(1) == 2.0 and rule.respawn_seconds(2) == 3.0, "multiplier rounds to whole seconds")
	for bad: float in [NAN, INF, -INF, -500.0, 999999.0]:
		rule.respawn_multiplier = bad
		var value: float = rule.respawn_seconds(2)
		_check(is_finite(value) and value >= 1.0 and value <= 60.0, "respawn multiplier %s stays in 1..60 s (%s)" % [bad, value])
	rule.respawn_seconds_by_team_size = PackedFloat32Array()
	_check(rule.respawn_seconds(2) >= 1.0, "empty respawn table falls back")
	rule.options = {&"a": 2.5, "b": "text", &"c": NAN, &"d": 7, &"e": true}
	_check(rule.option_float(&"a", 1.0) == 2.5 and rule.option_float(&"b", 1.0) == 1.0
		and rule.option_float(&"c", 1.0) == 1.0 and rule.option_int(&"d", 0, 0, 5) == 5
		and rule.option_bool(&"e", false) and rule.option_int(&"missing", 3) == 3, "typed options reject bad values")
	rule.start_countdown_seconds = NAN
	rule.time_limit_seconds = -5.0
	rule.end_delay_seconds = INF
	_check(rule.countdown() == 0.0 and rule.time_limit() == 0.0 and rule.end_delay() == 0.0, "NaN/negative/INF times clamp to 0")
	rule.lives = -4
	_check(rule.lives_per_player() == 0, "negative lives mean unlimited")


func _team_manager() -> void:
	var manager: TeamManager = TeamManager.new()
	var rule: GameModeRule = GameModeRule.new()
	manager.configure(rule)
	for i: int in 9:
		manager.add_member(i + 1)
	_check(manager.members.size() == 8, "at most 8 members")
	_check(manager.team_ids().size() == 8 and manager.member(3).team == 3, "free-for-all: everyone is a team")
	manager.clear()
	rule.team_mode = true
	manager.configure(rule)
	for i: int in 5:
		manager.add_member(0)
	_check(manager.team_size(1) == 3 and manager.team_size(2) == 2, "team game balances members (3/2)")
	_check(manager.add_member(0, null, 2).team == 2 and manager.add_member(0, null, 9).team == 1,
		"explicit team kept, invalid team balanced")
	_check(manager.member(0) == null and manager.member(99) == null and manager.member_of(null) == null, "bad ids are null")
	manager.free()


func _director(rule: GameModeRule) -> MatchDirector:
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = _arena
	_arena.add_child(director)
	return director


func _flow() -> void:
	var rule: GameModeRule = GameModeRule.new()
	rule.mode_script = KillMode
	rule.target_score = 2
	rule.start_countdown_seconds = 1.0
	var director: MatchDirector = _director(rule)
	_check(not director.start(), "start without members is refused")
	_check(director.add_player(1) != null and director.add_player(2) != null, "two seats join")
	var states: Array[int] = []
	director.state_changed.connect(func(s: MatchDirector.State) -> void: states.append(s))
	_check(director.start() and not director.start(), "start once")
	_check(director.add_player(3) == null, "no joining after start")
	_check(director.state == MatchDirector.State.COUNTDOWN and _actor(director, 1) == null, "countdown: nobody spawned yet")
	await _seconds(1.1)
	_check(director.state == MatchDirector.State.PLAYING and _actor(director, 1) != null and _actor(director, 2) != null,
		"after the countdown both players are in")
	var first: CharacterBody3D = _actor(director, 2)
	_unprotect(director)
	_hit(_actor(director, 2), _actor(director, 1), &"punch")
	await _frames(2)
	_check(director.score(1) == 1 and (director.mode as KillMode).deaths == ["2<1"], "kill credited to the attacker")
	await _seconds(2.9)
	_check(_actor(director, 2) == null, "no respawn before 3 s (team size 1)")
	await _seconds(0.3)
	var second: CharacterBody3D = _actor(director, 2)
	_check(second != null and second != first, "respawned after the standard 3 s")
	await _frames(3)
	_check(not is_instance_valid(first), "old body removed")
	_ends.clear()
	_unprotect(director)
	_hit(_actor(director, 2), _actor(director, 1), &"punch")
	for i: int in 30:
		director.request_end()
	await _seconds(0.3)
	_check(_ends.is_empty() and director.state == MatchDirector.State.ENDING, "result waits for the end delay")
	await _seconds(0.3)
	_check(_ends.size() == 1 and _ends[0] == [1], "round ends exactly once, P1 wins (%s)" % str(_ends))
	_check(states.has(MatchDirector.State.RESULTS), "results state reached")
	director.queue_free()
	await _frames(2)


func _attribution_and_ties() -> void:
	var rule: GameModeRule = GameModeRule.new()
	rule.mode_script = KillMode
	rule.target_score = 1
	var director: MatchDirector = _director(rule)
	director.add_player(1)
	director.add_player(2)
	director.add_player(3)
	director.start()
	await _frames(3)
	_unprotect(director)
	_ends.clear()
	# Same-step trade: both reach the target before the end delay, so both win.
	var one: CharacterBody3D = _actor(director, 1)
	var two: CharacterBody3D = _actor(director, 2)
	_hit(two, one, &"punch")
	_hit(one, two, &"punch")
	await _seconds(0.7)
	_check(_ends.size() == 1 and _ends[0] == [1, 2], "same-frame trade ties (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)
	rule = GameModeRule.new()
	rule.mode_script = KillMode
	rule.target_score = 5
	director = _director(rule)
	director.add_player(1)
	director.add_player(2)
	director.start()
	await _frames(3)
	_unprotect(director)
	var mode: KillMode = director.mode as KillMode
	_hit(_actor(director, 1), null, &"bomb")
	EventBus.publish_entity_fell_out(_actor(director, 2))
	await _frames(2)
	_check(mode.deaths == ["1<-!", "2<-"], "own bomb is a suicide, a plain fall has no killer: %s" % str(mode.deaths))
	_check(director.score(1) == -1, "suicide scoring reaches the mode (%d)" % director.score(1))
	director.queue_free()
	await _frames(2)


func _time_limit_and_reset() -> void:
	var rule: GameModeRule = GameModeRule.new()
	rule.mode_script = KillMode
	rule.time_limit_seconds = 1.0
	rule.results_seconds = 0.5
	var director: MatchDirector = _director(rule)
	director.add_player(1)
	director.add_player(2)
	var times: Array[float] = []
	var record: Callable = func(s: float) -> void: times.append(s)
	EventBus.time_remaining_changed.connect(record)
	director.start()
	await _frames(3)
	_unprotect(director)
	_hit(_actor(director, 1), _actor(director, 2), &"punch")
	var bomb: Node3D = BOMB.instantiate() as Node3D
	director.actors_root().add_child(bomb)
	bomb.global_position = director.arena_centre() + Vector3.UP * 3.0
	_ends.clear()
	await _seconds(1.6)
	EventBus.time_remaining_changed.disconnect(record)
	_check(times.has(1.0) and times.has(0.0), "time limit counts down (%s)" % str(times))
	_check(_ends == [[2]], "time up: highest score wins (%s)" % str(_ends))
	await _seconds(0.6)
	_check(director.round_number == 2 and director.score(2) == 0, "next round starts with scores reset")
	_check(not is_instance_valid(bomb), "round reset removes leftover bombs")
	_check(_actor(director, 1) != null and _actor(director, 2) != null, "everyone respawns for the new round")
	_check(director.actors_root().get_child_count() == 2, "only the two new characters remain (%d)" % director.actors_root().get_child_count())
	director.queue_free()
	await _frames(2)


func _friendly_fire() -> void:
	for ff: bool in [false, true]:
		var rule: GameModeRule = GameModeRule.new()
		rule.team_mode = true
		rule.friendly_fire = ff
		var director: MatchDirector = _director(rule)
		director.add_player(1, 1)
		director.add_player(2, 1)
		director.add_player(3, 2)
		director.start()
		await _frames(3)
		_unprotect(director)
		var mate: HealthComponent = _actor(director, 2).get_node("Health") as HealthComponent
		var enemy: HealthComponent = _actor(director, 3).get_node("Health") as HealthComponent
		EventBus.publish_entity_hit(_actor(director, 2), 10.0, 0.0, _actor(director, 1), &"punch")
		EventBus.publish_entity_hit(_actor(director, 3), 10.0, 0.0, _actor(director, 1), &"punch")
		_check((mate.current_health < mate.character_config.max_health) == ff, "friendly fire %s: teammate %s" % [
			"on" if ff else "off", "hurt" if ff else "unhurt"])
		_check(enemy.current_health < enemy.character_config.max_health, "friendly fire %s: enemy hurt" % ("on" if ff else "off"))
		director.queue_free()
		await _frames(2)


func _lives_and_abilities() -> void:
	var rule: GameModeRule = GameModeRule.new()
	rule.lives = 1
	rule.allow_punch = false
	rule.allow_bombs = false
	var director: MatchDirector = _director(rule)
	director.add_player(1)
	director.add_player(2)
	director.add_bot(null)
	director.start()
	await _frames(3)
	var actor: CharacterBody3D = _actor(director, 1)
	var movement: MovementComponent = actor.get_node("Movement") as MovementComponent
	var punches: int = _punches
	var children: int = director.actors_root().get_child_count()
	for i: int in 30:
		movement.control.press(ControlSource.PUNCH)
		movement.control.press(ControlSource.BOMB)
		await _frames(3)
	_check(_punches == punches, "punching disabled by the rule")
	_check(director.actors_root().get_child_count() == children, "bombs disabled by the rule")
	_unprotect(director)
	(actor.get_node("Health") as HealthComponent).kill()
	await _seconds(4.0)
	var member: TeamManager.Member = director.teams.member(1)
	_check(member.out and _actor(director, 1) == null and member.lives_left == 0, "last life used: stays out")
	_check(director.teams_in_play().size() == 2, "two teams still in play")
	director.queue_free()
	await _frames(2)


func _fuzz() -> void:
	var rule: GameModeRule = GameModeRule.new()
	rule.respawn_multiplier = 999999.0
	rule.time_limit_seconds = NAN
	rule.mode_script = load("res://scripts/systems/team_manager.gd")  # not a GameMode
	var director: MatchDirector = _director(rule)
	_check(director.add_player(-5) != null and director.add_bot(null, -3) != null, "negative seat/team are clamped")
	director.start()
	_check(director.mode != null and director.mode.get_script() == GameMode, "wrong mode script falls back to the base mode")
	await _frames(3)
	director.set_score(99, 5)
	director.add_score(1, 9_999_999_999)
	_check(director.score(1) == GameModeRule.MAX_SCORE and not director.scores().has(99), "scores clamp, unknown teams ignored")
	for i: int in 20:
		director._physics_process(0.5)
		director._physics_process(0.0)
		director._physics_process(NAN)
	_unprotect(director)
	# Hit, then free the target in the same step; and free a living actor outright.
	var target: CharacterBody3D = _actor(director, 1)
	_hit(target, _actor(director, 2), &"punch")
	target.queue_free()
	var other: CharacterBody3D = _actor(director, 2)
	other.queue_free()
	await _frames(10)
	_check(_actor(director, 2) != null, "a character freed without dying comes back")
	var finite: bool = true
	for node: Node in director.actors_root().get_children():
		var body: Node3D = node as Node3D
		if body != null and not body.global_position.is_finite():
			finite = false
	_check(finite, "positions stay finite")
	var bombs: Array[Node3D] = []
	for i: int in 100:
		var bomb: Node3D = BOMB.instantiate() as Node3D
		director.actors_root().add_child(bomb)
		bomb.global_position = director.arena_centre() + Vector3(randf_range(-3, 3), 2.0, randf_range(-3, 3))
		bombs.append(bomb)
	await _frames(2)
	director.stop()
	await _frames(3)
	_check(director.actors_root().get_child_count() == 0 and director.state == MatchDirector.State.IDLE, "stop clears the arena")
	director.request_end()
	_check(director.state == MatchDirector.State.IDLE, "request_end ignored when idle")
	director.queue_free()
	await _frames(2)


func _cycles() -> void:
	await _frames(5)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for i: int in 50:
		var rule: GameModeRule = GameModeRule.new()
		rule.team_mode = i % 2 == 0
		var director: MatchDirector = _director(rule)
		director.add_player(1)
		director.add_bot(null)
		if i % 3 == 0:
			director.start()
		await _frames(2)
		director.queue_free()
		await _frames(1)
	# A director that never entered the tree frees its parts too.
	var loose: MatchDirector = MatchDirector.new()
	loose.add_player(1)
	loose.free()
	await _frames(150)  # bot corpse timers and queued frees settle
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans,
		"50 director cycles leave no orphans (%d -> %d)" % [orphans, int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))])
	_check(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) <= nodes,
		"node count returns (%d -> %d)" % [nodes, int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))])


func _actor(director: MatchDirector, id: int) -> CharacterBody3D:
	var member: TeamManager.Member = director.teams.member(id)
	return member.actor() if member != null and member.alive else null


func _unprotect(director: MatchDirector) -> void:
	for member: TeamManager.Member in director.teams.members:
		var actor: CharacterBody3D = member.actor()
		if actor != null:
			(actor.get_node("Health") as HealthComponent).grant_spawn_protection(0.0)


func _hit(target: CharacterBody3D, source: CharacterBody3D, weapon: StringName) -> void:
	if target != null:
		EventBus.publish_entity_hit(target, 10000.0, 0.0, source, weapon)


func _on_round_ended(ids: Array[int]) -> void:
	_ends.append(ids.duplicate())


func _seconds(s: float) -> void:
	await _frames(roundi(s * Engine.physics_ticks_per_second))


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("T-401 %s: %s" % ["PASS" if ok else "FAIL", label])
