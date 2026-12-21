extends Node3D
## T-403 R3: Capture the Flag and Keep Away on Football Stadium (flat, bases at x = -10.5 / +10.5).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m4_flags.tscn

const ARENA: PackedScene = preload("res://scenes/arenas/arena_football.tscn")
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")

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
	await _ctf_capture()
	await _ctf_returns()
	await _keep_away()
	await _fuzz()
	await _cycles()
	print("T-403 FLAGS %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _ctf_capture() -> void:
	var rule: GameModeRule = _rule("ctf")
	_check(rule.target_score == 3 and rule.option_float(&"flag_idle_return_time", 0.0) == 30.0, "CTF defaults: 3 captures, 30 s idle return")
	var director: MatchDirector = await _start(rule, [1, 2])
	var mode: CtfMode = director.mode as CtfMode
	_check(mode.flags.size() == 2 and mode.flags[1].at_home() and mode.flags[2].at_home(), "both flags stand at home")
	_check(mode.bases[1].x < -5.0 and mode.bases[2].x > 5.0, "bases at each team's end (%s)" % str(mode.bases))
	var one: SpazBody = _actor(director, 1)
	var two: SpazBody = _actor(director, 2)
	_check(await _grab(one, mode.flags[2]), "P1 picks up the enemy flag")
	var taken: GameFlag = mode.flags[2]
	await _move(one, mode.bases[1])
	await _frames(3)
	_check(director.score(1) == 1 and mode.captures == 1, "carrying it into the own base scores")
	await _frames(10)
	_check(not is_instance_valid(taken) and mode.flags.has(2) and mode.flags[2].at_home(), "captured flag replaced at its base")
	# Own flag away: no capture until it comes home.
	_check(await _grab(two, mode.flags[1]), "P2 takes P1's flag")
	await _move(two, Vector3(-3, 1, 4))
	_check(await _grab(one, mode.flags[2]), "P1 takes the enemy flag again")
	await _move(one, mode.bases[1])
	await _frames(5)
	_check(director.score(1) == 1, "no capture while the own flag is away")
	_drop(one)
	await _frames(5)
	_check(mode.flags[2].global_position.distance_to(mode.bases[1]) < 1.5, "enemy flag rests in P1's base")
	_drop(two)
	await _frames(20)
	_unprotect(director)
	await _move(one, mode.flags[1].global_position + Vector3(0.4, 0, 0))
	await _frames(15)
	_check(director.score(1) == 2, "touching the own flag home completes the waiting capture (%d)" % director.score(1))
	await _frames(10)
	_ends.clear()
	_check(await _grab(one, mode.flags[2]), "third run: grab")
	await _move(one, mode.bases[1])
	await _seconds(0.7)
	_check(_ends == [[1]], "third capture wins once (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)


func _ctf_returns() -> void:
	var rule: GameModeRule = _rule("ctf")
	rule.options[&"flag_idle_return_time"] = 2.0
	rule.options[&"flag_touch_return_time"] = 0.5
	var director: MatchDirector = await _start(rule, [1, 2])
	var mode: CtfMode = director.mode as CtfMode
	var two: SpazBody = _actor(director, 2)
	var one: SpazBody = _actor(director, 1)
	_check(await _grab(two, mode.flags[1]), "P2 grabs P1's flag")
	await _move(two, Vector3(0, 1, 5))
	_drop(two)
	await _move(two, Vector3(6, 1, -5))
	await _seconds(1.5)
	_check(not mode.flags[1].at_home(), "dropped flag waits")
	await _seconds(0.8)
	_check(mode.flags.has(1) and mode.flags[1].at_home(), "idle flag returns after flag_idle_return_time")
	_check(await _grab(two, mode.flags[1]), "P2 grabs it again")
	await _move(two, Vector3(0, 1, 5))
	_drop(two)
	await _move(two, Vector3(6, 1, -5))
	await _frames(10)
	await _move(one, mode.flags[1].global_position + Vector3(0.5, 0, 0))
	await _seconds(0.3)
	_check(not mode.flags[1].at_home(), "teammate touch shorter than 0.5 s: not yet")
	await _seconds(0.4)
	_check(mode.flags.has(1) and mode.flags[1].at_home(), "teammate touch for 0.5 s returns it")
	# Carrier falls off the arena: the flag comes back, never lost.
	_check(await _grab(one, mode.flags[2]), "P1 grabs the enemy flag")
	var lost: GameFlag = mode.flags[2]
	for i: int in 60:  # walk off the east end and drop
		one.global_position += Vector3(0.5, -0.2 if one.global_position.x > 21.0 else 0.0, 0.0)
		await _frames(1)
	_check(not is_instance_valid(lost) or lost.holder() != one, "falling carrier lets go")
	await _seconds(1.0)
	_check(not is_instance_valid(lost) and mode.flags.has(2) and mode.flags[2].at_home(), "carrier falls out: flag back home")
	var flag: GameFlag = mode.flags[2]
	flag.linear_velocity = Vector3(80, 4, 0)
	await _seconds(1.0)
	_check(mode.flags.has(2) and mode.flags[2] != flag and mode.flags[2].at_home(), "flag thrown out of the arena returns")
	director.queue_free()
	await _frames(2)


func _keep_away() -> void:
	var rule: GameModeRule = _rule("keep_away")
	_check(rule.target_score == 30 and rule.option_float(&"flag_reset_time", 0.0) == 20.0, "Keep Away defaults: 30 s, reset 20 s")
	rule.target_score = 4
	rule.options[&"flag_reset_time"] = 2.0
	var director: MatchDirector = await _start(rule, [0, 0, 0])
	var mode: KeepAwayMode = director.mode as KeepAwayMode
	_check(is_instance_valid(mode.flag) and Vector2(mode.flag.global_position.x, mode.flag.global_position.z).length() < 0.5,
		"neutral flag starts in the middle")
	var one: SpazBody = _actor(director, 1)
	await get_tree().process_frame
	_check(not mode.countdown.visible, "no countdown without a holder")
	_check(await _grab(one, mode.flag), "P1 picks up the flag")
	await _seconds(2.05)
	_check(director.score(1) == 2 and director.teams.member(1).score == 2, "two seconds held = 2 (%d)" % director.score(1))
	await get_tree().process_frame
	_check(mode.countdown.visible and mode.countdown.text == "2" and mode.countdown.global_position.y > one.global_position.y + 0.8,
		"seconds left over the carrier's head (%s)" % mode.countdown.text)
	_drop(one)
	await _frames(3)
	await get_tree().process_frame
	_check(not mode.countdown.visible, "countdown gone after the drop")
	await _move(one, Vector3(-6, 1, 5))
	await _seconds(1.5)
	_check(director.score(1) == 2, "clock stops without a holder")
	await _seconds(0.8)
	_check(is_instance_valid(mode.flag) and mode.flag.at_home(), "flag reset to the start after flag_reset_time")
	mode.flag.global_position = Vector3(40, 1, 0)
	await _seconds(0.3)
	_check(is_instance_valid(mode.flag) and mode.flag.at_home(), "out-of-bounds flag reset")
	var two: SpazBody = _actor(director, 2)
	_ends.clear()
	_check(await _grab(two, mode.flag), "P2 picks it up")
	await _seconds(4.7)
	_check(_ends == [[2]] and director.score(2) == 4, "P2 reaches 4 s and wins once (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)
	rule = _rule("keep_away")
	rule.team_mode = true
	director = await _start(rule, [1, 1, 2])
	mode = director.mode as KeepAwayMode
	_check(await _grab(_actor(director, 2), mode.flag), "team game: P2 (team 1) holds")
	await _seconds(1.05)
	_check(director.score(1) == 1 and director.score(2) == 0, "holder's team clock runs")
	director.queue_free()
	await _frames(2)


func _fuzz() -> void:
	var director: MatchDirector = await _start(_rule("ctf"), [1, 2])
	var mode: CtfMode = director.mode as CtfMode
	for i: int in 20:
		mode.tick(0.5)
		mode.tick(0.0)
	var flag: GameFlag = mode.flags.get(1)
	if is_instance_valid(flag):
		flag.queue_free()
	await _frames(12)
	_check(mode.flags.has(1) and is_instance_valid(mode.flags[1]), "a flag freed from outside comes back")
	mode.flags[2].linear_velocity = Vector3(999999, -999999, 0)
	for i: int in 100:
		var bomb: BombBase = BOMB.instantiate() as BombBase
		director.actors_root().add_child(bomb)
		bomb.global_position = mode.bases[1] + Vector3(randf_range(-1, 1), 0.6, randf_range(-1, 1))
	await _frames(2)
	for bomb: Node in director.actors_root().get_children():
		if bomb is BombBase:
			(bomb as BombBase).request_explosion()
	mode.flags[1].queue_free()  # freed in the same step the blasts hit it
	await _seconds(1.0)
	var finite: bool = true
	for team: int in mode.flags:
		if is_instance_valid(mode.flags[team]) and not mode.flags[team].global_position.is_finite():
			finite = false
	_check(finite and mode.flags.size() == 2, "100 bombs at a base, a huge flag speed and a same-step free: flags finite and present")
	director.queue_free()
	await _frames(2)
	director = await _start(_rule("keep_away"), [0, 0])
	(director.mode as KeepAwayMode).flag.linear_velocity = Vector3(0, 999999, 0)
	await _seconds(0.5)
	_check(is_instance_valid((director.mode as KeepAwayMode).flag), "keep-away flag survives extreme speed")
	director.queue_free()
	await _frames(2)


func _cycles() -> void:
	await _frames(150)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 50:
		var director: MatchDirector = await _start(_rule("ctf" if i % 2 else "keep_away"), [1, 2])
		director.queue_free()
		await _frames(1)
	await _frames(150)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans, "50 flag-mode cycles leave no orphans")


func _grab(actor: SpazBody, flag: GameFlag) -> bool:
	if actor == null or not is_instance_valid(flag):
		return false
	# Teleporting next to another character can knock this one over; let it stand up first.
	for i: int in 120:
		if actor.parts[SpazBody.Part.TORSO].global_basis.y.y > 0.8 and actor.knockout_left <= 0.0 and not actor.is_limp():
			break
		await _frames(1)
	if not is_instance_valid(flag):
		return false
	var at: Vector3 = flag.global_position
	actor.global_position = Vector3(at.x - 0.45, at.y + 0.1, at.z)
	actor.velocity = Vector3.ZERO
	actor.global_basis = Basis.looking_at(Vector3.RIGHT, Vector3.UP)
	await _frames(2)
	# The test teleports bodies around; a teleported drop can jolt the head into a brief impact
	# knockout, and a knocked-out character cannot grab. Wait it out like a player would.
	for i: int in 60:
		if actor.knockout_left <= 0.0 and not actor.is_limp():
			break
		await _frames(1)
	if actor.knockout_left > 0.0 or actor.is_limp():
		return false
	(actor.get_node("Movement") as MovementComponent).control.press(ControlSource.GRAB)
	await _frames(4 + ceili(CarryComponent.PICKUP_CATCH_DELAY * 60.0) + 1)
	return is_instance_valid(flag) and flag.holder() == actor


func _drop(actor: SpazBody) -> void:
	var carry: CarryComponent = actor.get_node("Carry") as CarryComponent
	if carry.held_body() != null:
		carry._release(false)


func _move(actor: SpazBody, to: Vector3) -> void:
	actor.global_position = Vector3(to.x, maxf(to.y, 0.7), to.z)
	actor.velocity = Vector3.ZERO
	await _frames(2)


func _rule(id: String) -> GameModeRule:
	return (load("res://config/modes/%s.tres" % id) as GameModeRule).duplicate(true) as GameModeRule


func _start(rule: GameModeRule, team_of: Array[int]) -> MatchDirector:
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = _arena
	_arena.add_child(director)
	for i: int in team_of.size():
		director.add_player(i + 1, team_of[i])
	director.start()
	await _frames(5)
	_unprotect(director)
	return director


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
	print("T-403 %s: %s" % ["PASS" if ok else "FAIL", label])
