extends Node3D
## T-404 R2: King of the Hill (Football Stadium) and Meteor Shower (Rampage).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m4_koth_meteor.tscn

const FOOTBALL: PackedScene = preload("res://scenes/arenas/arena_football.tscn")
const RAMPAGE: PackedScene = preload("res://scenes/arenas/arena_rampage.tscn")

var _checks: int = 0
var _failures: int = 0
var _arena: Node3D
var _ends: Array = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	EventBus.round_ended.connect(func(ids: Array[int]) -> void: _ends.append(ids.duplicate()))
	await _use(FOOTBALL)
	await _koth()
	await _use(RAMPAGE)
	await _meteor()
	await _cycles()
	print("T-404 KOTH_METEOR %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _koth() -> void:
	var rule: GameModeRule = _rule("koth")
	_check(rule.target_score == 30 and is_equal_approx(rule.option_float(&"hill_radius", 0.0), 1.8), "KOTH defaults: 30 s, radius 1.8")
	rule.target_score = 6
	var director: MatchDirector = await _start(rule, [0, 0, 0])
	var mode: KothMode = director.mode as KothMode
	var c: Vector3 = mode.centre
	_check(Vector2(c.x, c.z).length() < 0.5, "hill in the middle of the field")
	var one: SpazBody = _actor(director, 1)
	var two: SpazBody = _actor(director, 2)
	var three: SpazBody = _actor(director, 3)
	_place(two, Vector3(-8, 0, 5))
	_place(three, Vector3(8, 0, 5))
	_place(one, c + Vector3(1.7, 0, 0))
	await _seconds(2.05)
	_check(director.score(1) == 2, "alone inside (1.7 m): +1 per second (%d)" % director.score(1))
	_place(two, c + Vector3(-1.0, 0, 0))
	await _seconds(2.0)
	_check(director.score(1) == 2 and director.score(2) == 0 and mode.contested, "two players inside: contested, clocks frozen")
	_place(one, c + Vector3(1.95, 0, 0))
	await _seconds(1.0)
	_check(director.score(2) == 1 and director.score(1) == 2, "1.95 m is outside; P2 alone scores")
	_place(one, Vector3(-8, 0, -5))
	_place(two, Vector3(8, 0, -5))
	await _seconds(1.0)
	_check(director.score(1) == 2 and director.score(2) == 1 and not mode.contested, "empty hill: nobody scores")
	_unprotect(director)
	_place(three, c)
	(three.get_node("Health") as HealthComponent).kill()
	await _seconds(1.0)
	_check(director.score(3) == 0, "a dead body in the hill does not count")
	_ends.clear()
	_place(one, c)
	await _seconds(4.6)
	_check(_ends == [[1]] and director.score(1) == 6, "first to 6 s wins once (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)
	rule = _rule("koth")
	rule.team_mode = true
	director = await _start(rule, [1, 1, 2])
	mode = director.mode as KothMode
	_place(_actor(director, 3), Vector3(8, 0, 5))
	_place(_actor(director, 1), mode.centre + Vector3(0.5, 0, 0))
	_place(_actor(director, 2), mode.centre + Vector3(-0.5, 0, 0))
	await _seconds(2.05)
	_check(director.score(1) == 2, "two teammates inside still +1 per second (%d)" % director.score(1))
	director.queue_free()
	await _frames(2)
	for bad: Variant in [NAN, -3.0, 1e9, "big"]:
		rule = _rule("koth")
		rule.options[&"hill_radius"] = bad
		director = await _start(rule, [0, 0])
		var radius: float = (director.mode as KothMode).radius
		_check(radius >= 0.5 and radius <= 20.0, "hill_radius %s clamps to %.2f" % [str(bad), radius])
		director.queue_free()
		await _frames(2)


func _meteor() -> void:
	var rule: GameModeRule = _rule("meteor")
	_check(not rule.allow_punch and not rule.allow_bombs and not rule.allow_grab and not rule.respawn_enabled,
		"meteor: no punch, bombs, grab or respawn")
	var director: MatchDirector = await _start(rule, [0, 0])
	var mode: MeteorMode = director.mode as MeteorMode
	await _seconds(2.8)
	_check(mode.dropped == 0, "nothing falls in the first 3 s")
	await _seconds(0.4)
	_check(mode.dropped >= 1, "first cluster at 3 s (%d)" % mode.dropped)
	var high: bool = false
	for child: Node in mode.get_children():
		if child is BombBase:
			high = high or _arena.to_local((child as Node3D).global_position).y > 9.0
	_check(high, "meteors start high above the arena")
	_check(_count(mode, "Warning") >= 1, "a warning ring marks the landing spot")
	await _seconds(5.0)
	_check(is_equal_approx(mode.interval, 2.0 * 0.9 * 0.9), "interval x0.9 every 2.5 s (2 players): %.3f" % mode.interval)
	_check(mode.dropped >= 3, "clusters keep coming (%d)" % mode.dropped)
	_ends.clear()
	_unprotect(director)
	EventBus.publish_entity_fell_out(_actor(director, 2))
	await _seconds(0.7)
	_check(_ends == [[1]], "last survivor wins (%s)" % str(_ends))
	_check(director.score(1) >= director.score(2) + 1000, "survivor score includes the 1 s bonus (%d vs %d)" % [director.score(1), director.score(2)])
	_check(_actor(director, 2) == null, "no respawn")
	director.queue_free()
	await _frames(2)
	rule = _rule("meteor")
	rule.options[&"epic"] = true
	rule.options[&"max_active_bombs"] = 6
	director = await _start(rule, [0])
	mode = director.mode as MeteorMode
	_unprotect(director)
	(_actor(director, 1).get_node("Health") as HealthComponent).grant_spawn_protection(60.0)
	_actor(director, 1).process_mode = Node.PROCESS_MODE_DISABLED  # blasts must not knock them off
	var most: int = 0
	for i: int in 30:
		await _seconds(0.5)
		most = maxi(most, _count(mode, "Meteor"))
	_check(mode.interval < 0.25, "epic: x0.9 every 0.625 s, 15 s in (%.3f)" % mode.interval)
	mode.tick(200.0)
	_check(is_equal_approx(mode.interval, 0.01), "interval never below 0.01 s (%.3f)" % mode.interval)
	_check(most <= 6, "never more than max_active_bombs meteors (%d)" % most)
	_ends.clear()
	EventBus.publish_entity_fell_out(_actor(director, 1))
	await _seconds(0.7)
	_check(_ends == [[1]], "single player: round ends when they are out (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)
	director = await _start(_rule("meteor"), [0, 0])
	_unprotect(director)
	_ends.clear()
	var a: SpazBody = _actor(director, 1)
	var b: SpazBody = _actor(director, 2)
	EventBus.publish_entity_fell_out(a)
	EventBus.publish_entity_fell_out(b)
	await _seconds(0.7)
	_check(_ends == [[]], "both out in the same step: draw (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)


func _cycles() -> void:
	await _frames(200)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 50:
		var director: MatchDirector = await _start(_rule("koth" if i % 2 else "meteor"), [0, 0])
		await _frames(1)
		director.queue_free()
		await _frames(1)
	await _frames(200)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans, "50 cycles leave no orphans")


func _count(mode: Node, prefix: String) -> int:
	var count: int = 0
	for child: Node in mode.get_children():
		if child.name.begins_with(prefix) and not child.is_queued_for_deletion():
			count += 1
	return count


func _use(scene: PackedScene) -> void:
	if is_instance_valid(_arena):
		_arena.queue_free()
		await _frames(2)
	_arena = scene.instantiate() as Node3D
	add_child(_arena)
	await _frames(2)


func _place(actor: SpazBody, at: Vector3) -> void:
	if actor != null:
		actor.global_position = Vector3(at.x, 0.7, at.z)
		actor.velocity = Vector3.ZERO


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
	await _frames(3)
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
	print("T-404 %s: %s" % ["PASS" if ok else "FAIL", label])
