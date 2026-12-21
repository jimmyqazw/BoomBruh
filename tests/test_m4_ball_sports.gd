extends Node3D
## T-405 R3: Bomb Football (Football Stadium) and Hockey (Hockey Stadium).
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m4_ball_sports.tscn

const FOOTBALL: PackedScene = preload("res://scenes/arenas/arena_football.tscn")
const HOCKEY: PackedScene = preload("res://scenes/arenas/arena_hockey.tscn")
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")

var _checks: int = 0
var _failures: int = 0
var _arena: Node3D
var _ends: Array = []
var _bursts: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	EventBus.round_ended.connect(func(ids: Array[int]) -> void: _ends.append(ids.duplicate()))
	EventBus.explosion_occurred.connect(func(_at: Vector3, _r: float) -> void: _bursts += 1)
	await _use(FOOTBALL)
	await _football()
	await _use(HOCKEY)
	await _hockey()
	await _fuzz()
	await _cycles()
	print("T-405 BALL_SPORTS %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _football() -> void:
	var rule: GameModeRule = _rule("football")
	_check(rule.target_score == 21 and rule.option_int(&"points_per_goal", 0) == 7, "football defaults: 7 per goal, 21 to win")
	var director: MatchDirector = await _start(rule, [1, 2])
	var mode: BallSportsMode = director.mode as BallSportsMode
	_check(mode.goals.size() == 2, "two goals found")
	_check(mode.ball_live() and Vector2(mode.ball.global_position.x, mode.ball.global_position.z).length() < 0.5,
		"ball placed in the middle")
	_check(is_equal_approx(mode.ball.physics_material_override.bounce, 0.5) and is_equal_approx(mode.ball.linear_damp, 0.2),
		"ball bounce and damping come from the rule")
	var one: SpazBody = _actor(director, 1)
	await _body_pushes(mode, one, 1.0, 0.8)
	_check(await _grab(one, mode.ball), "P1 picks up the ball")
	var first: RigidBody3D = mode.ball
	var bursts: int = _bursts
	await _walk(one, _goal(mode, 2).global_position)
	_check(director.score(1) == 7, "carried into the east end zone: team 1 +7 (%d)" % director.score(1))
	_check(director.teams.member(1).score == 50, "carrier on the scoring team gets 50")
	_check(_bursts > bursts and _count(mode, "Celebration") == 1, "goal sets off the celebration")
	await _seconds(0.5)
	_check(director.score(1) == 7, "a ball sitting in the goal scores once")
	await _seconds(0.7)
	_check(not is_instance_valid(first), "scored ball removed after 1 s")
	_check(_count(mode, "Celebration") == 0, "celebration flash cleared")
	await _seconds(1.9)
	_check(mode.ball_live() and mode.ball != first and Vector2(mode.ball.global_position.x, mode.ball.global_position.z).length() < 0.5,
		"new kickoff ball in the middle after 3 s")
	_shoot(mode.ball, _goal(mode, 1).global_position, 16.0)
	await _seconds(2.0)
	_check(director.score(2) == 7, "own goal: the other team scores (%d)" % director.score(2))
	await _seconds(2.5)
	mode.ball.global_position = Vector3(0, 0.8, 40)
	await _frames(3)
	_check(mode.ball_live() and Vector2(mode.ball.global_position.x, mode.ball.global_position.z).length() < 0.5,
		"ball out of the arena is back at once")
	director.set_score(1, 14)
	_ends.clear()
	_shoot(mode.ball, _goal(mode, 2).global_position, 16.0)
	await _seconds(2.0)
	_check(_ends == [[1]] and director.score(1) == 21, "21 points wins once (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)
	rule = _rule("football")
	rule.options[&"idle_reset_seconds"] = 1.0
	director = await _start(rule, [1, 2])
	mode = director.mode as BallSportsMode
	var idle: RigidBody3D = mode.ball
	idle.global_position = Vector3(5, 0.8, 5)
	await _seconds(1.2)
	_check(not is_instance_valid(idle) and mode.ball_live(), "ball left alone for idle_reset_seconds goes back")
	director.queue_free()
	await _frames(2)


func _hockey() -> void:
	var rule: GameModeRule = _rule("hockey")
	_check(rule.target_score == 1 and not rule.option_bool(&"grabbable", true), "hockey defaults: first goal wins, puck not grabbable")
	var director: MatchDirector = await _start(rule, [1, 2])
	var mode: BallSportsMode = director.mode as BallSportsMode
	_check(mode.ball_live() and mode.ball.get_node("Collision").shape is CylinderShape3D, "a puck on the ice")
	var one: SpazBody = _actor(director, 1)
	_check(not await _grab(one, mode.ball), "the puck cannot be picked up")
	EventBus.publish_entity_hit(mode.ball, 0.0, 0.0, one, &"punch")
	_check(mode.last_toucher == director.teams.member(1), "a hit on the puck marks the last toucher")
	await _body_pushes(mode, one, 1.5, 2.5)
	_ends.clear()
	_shoot(mode.ball, _goal(mode, 2).global_position, 7.0)
	await _seconds(2.5)
	_check(director.score(1) == 1 and director.teams.member(1).score == 100, "puck slides in: +1 and 100 for the last toucher")
	await _seconds(0.5)
	_check(_ends == [[1]], "first goal wins hockey (%s)" % str(_ends))
	director.queue_free()
	await _frames(2)


## Running into the ball or puck sends it off, and it goes on after the runner lets go.
func _body_pushes(mode: BallSportsMode, actor: SpazBody, seconds: float, least: float) -> void:
	var movement: MovementComponent = actor.get_node("Movement") as MovementComponent
	var before: ControlSource = movement.control
	var control: ScriptedControlSource = ScriptedControlSource.new()
	movement.control = control
	mode.ball.global_position = Vector3(-4.0, 0.3, 0.0)
	mode.ball.global_basis = Basis.IDENTITY
	mode.ball.linear_velocity = Vector3.ZERO
	mode.ball.angular_velocity = Vector3.ZERO
	actor.global_position = Vector3(-7.5, 0.7, 0.0)
	actor.velocity = Vector3.ZERO
	control.set_run(1.0)
	control.set_move(Vector2.RIGHT)
	for i: int in 40:
		await _seconds(0.1)
		if mode.ball.global_position.x > -3.8:
			break
	await _seconds(0.5)
	control.release_all()
	await _seconds(seconds)
	var slid: float = mode.ball.global_position.x + 4.0
	_check(slid > least, "a running body pushes it along (%.1f m)" % slid)
	movement.control = before


func _fuzz() -> void:
	var rule: GameModeRule = _rule("hockey")
	rule.target_score = 100
	rule.options[&"ball_mass"] = NAN
	rule.options[&"ball_bounce"] = 7.0
	rule.options[&"ball_linear_damp"] = -5.0
	rule.options[&"points_per_goal"] = -9
	rule.options[&"ball_scene"] = "res://missing.tscn"
	var director: MatchDirector = await _start(rule, [1, 2])
	var mode: BallSportsMode = director.mode as BallSportsMode
	_check(mode.ball_live() and mode.ball.mass > 0.0 and mode.ball.physics_material_override.bounce <= 1.0
		and mode.ball.linear_damp >= 0.0, "bad ball options clamp, missing scene falls back")
	for i: int in 20:
		mode.tick(0.5)
		mode.tick(0.0)
	mode.ball.linear_velocity = Vector3(999999, 0, 0)
	await _seconds(0.5)
	_check(mode.ball_live() and mode.ball.global_position.is_finite(), "a ball at extreme speed comes back finite")
	for i: int in 100:
		var bomb: BombBase = BOMB.instantiate() as BombBase
		director.actors_root().add_child(bomb)
		bomb.global_position = mode.ball.global_position + Vector3(randf_range(-1, 1), 0.5, randf_range(-1, 1))
	await _frames(2)
	for node: Node in director.actors_root().get_children():
		if node is BombBase:
			(node as BombBase).request_explosion()
	await _seconds(1.0)
	_check(not mode.ball_live() or mode.ball.global_position.is_finite(), "100 bombs around the puck: finite")
	await _seconds(4.0)
	director.set_score(1, 0)
	var doomed: RigidBody3D = mode.ball
	_check(mode.ball_live(), "a puck is in play before the same-step test")
	mode.score_goal(2)
	doomed.queue_free()  # scored and freed in the same step
	mode.score_goal(2)
	await _seconds(3.5)
	_check(director.score(1) == 1 and mode.ball_live() and mode.ball != doomed, "goal and free in one step: scored once, new puck")
	mode.score_goal(-4)
	mode.score_goal(99)
	_check(director.score(1) >= 1, "unknown goal teams are harmless")
	director.queue_free()
	await _frames(2)


func _cycles() -> void:
	await _frames(100)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 50:
		var director: MatchDirector = await _start(_rule("hockey" if i % 2 else "football"), [1, 2])
		director.queue_free()
		await _frames(1)
	await _frames(100)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans, "50 cycles leave no orphans")


func _goal(mode: BallSportsMode, defending: int) -> GoalZone:
	for goal: GoalZone in mode.goals:
		if goal.defending_team == defending:
			return goal
	return null


func _shoot(ball: RigidBody3D, at: Vector3, speed: float = 9.0) -> void:
	var to: Vector3 = at - ball.global_position
	to.y = 0.0
	ball.linear_velocity = to.normalized() * speed + Vector3.UP * 1.0


func _grab(actor: SpazBody, body: RigidBody3D) -> bool:
	var at: Vector3 = body.global_position
	actor.global_position = Vector3(at.x - 0.45, maxf(at.y, 0.7), at.z)
	actor.velocity = Vector3.ZERO
	actor.global_basis = Basis.looking_at(Vector3.RIGHT, Vector3.UP)
	await _frames(2)
	(actor.get_node("Movement") as MovementComponent).control.press(ControlSource.GRAB)
	await _frames(4 + ceili(CarryComponent.PICKUP_CATCH_DELAY * Engine.physics_ticks_per_second) + 1)
	var carry: CarryComponent = actor.get_node("Carry") as CarryComponent
	return is_instance_valid(body) and carry.held_body() == body


## Moves a carrier in steps (the held ball follows) until it reaches `to`.
func _walk(actor: SpazBody, to: Vector3) -> void:
	for i: int in 120:
		var offset: Vector3 = Vector3(to.x - actor.global_position.x, 0.0, to.z - actor.global_position.z)
		if offset.length() < 0.2:
			break
		actor.global_position += offset.limit_length(0.25)
		await _frames(1)
	await _frames(3)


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
	for member: TeamManager.Member in director.teams.members:
		var actor: SpazBody = member.actor()
		if actor != null:
			(actor.get_node("Health") as HealthComponent).grant_spawn_protection(0.0)
	return director


func _actor(director: MatchDirector, id: int) -> SpazBody:
	var member: TeamManager.Member = director.teams.member(id)
	return member.actor() if member != null and member.alive else null


func _seconds(s: float) -> void:
	await _frames(roundi(s * Engine.physics_ticks_per_second))


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("T-405 %s: %s" % ["PASS" if ok else "FAIL", label])
