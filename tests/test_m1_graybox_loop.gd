extends Node
## GODOT_MCP_RUNTIME=0 godot --headless --path . res://tests/test_m1_graybox_loop.tscn

const MAIN: PackedScene = preload("res://scenes/main_graybox.tscn")
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")

var _checks: int = 0
var _failures: int = 0
var _main: GrayboxLoop
var _round_events: Array = []


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	EventBus.round_ended.connect(func(ids: Array[int]) -> void: _round_events.append(ids.duplicate()))
	_main = MAIN.instantiate() as GrayboxLoop
	_main.respawn_delay = 0.2
	_main.round_reset_delay = 0.3
	var rule: GameModeRule = GameModeRule.new()
	rule.target_score = 3
	_main.rule = rule
	add_child(_main)
	await _frames(10)

	await _spawned()
	_check(_protected(1) and _protected(2), "fresh spawns get the original 1 second of spawn protection")
	EventBus.publish_entity_hit(_main.get_actor(2), 50.0, 0.0)
	await _frames(1)
	_check(is_equal_approx((_main.get_actor(2).get_node("Health") as HealthComponent).current_health, 100.0),
		"spawn protection blocks damage")
	_unprotect()
	await _movement()
	await _punch()
	await _bomb()
	await _fall_scoring()
	await _hp_scoring()
	await _rapid_fall_events()
	await _out_of_bounds()
	await _round_end()
	await _edges()
	await _spawn_cycles()

	print("T-107 GRAYBOX_LOOP %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)


func _spawned() -> void:
	var p1: SpazBody = _main.get_actor(1)
	var p2: SpazBody = _main.get_actor(2)
	_check(p1 != null and p2 != null and p1 != p2, "two players spawned")
	if p1 == null or p2 == null:
		return
	var m1: MovementComponent = p1.get_node("Movement") as MovementComponent
	var m2: MovementComponent = p2.get_node("Movement") as MovementComponent
	_check(m1.player_slot == 1 and m2.player_slot == 2, "player slots assigned")
	_check(p1.global_position.distance_to(Vector3(-3, 1, 0)) < 0.6 and p2.global_position.distance_to(Vector3(3, 1, 0)) < 0.6,
		"players start at arena spawn points")
	var forward: Vector3 = -p1.global_basis.z
	_check(forward.dot(Vector3.RIGHT) > 0.9, "player 1 faces the arena centre")
	_check(_main.get_score(1) == 0 and _main.get_score(2) == 0, "scores start at zero")


func _movement() -> void:
	var p1: SpazBody = _main.get_actor(1)
	var start: Vector3 = p1.global_position
	_press(&"p1_move_up", true)
	await _frames(20)
	_press(&"p1_move_up", false)
	await _frames(2)
	p1 = _main.get_actor(1)
	var expected: float = 0.25 * MovementComponent.DEFAULT_FEEL.walk_speed / 3.0
	_check(p1 != null and p1.global_position.z < start.z - expected, "player 1 moves from keyboard actions")


func _punch() -> void:
	var p1: SpazBody = _main.get_actor(1)
	var p2: SpazBody = _main.get_actor(2)
	p1.global_transform = Transform3D(Basis.looking_at(Vector3.RIGHT, Vector3.UP), Vector3(-0.5, 0.85, 0))
	p2.global_position = Vector3(0.35, 0.85, 0)
	p1.velocity = Vector3.ZERO
	p2.velocity = Vector3.ZERO
	await _frames(2)
	var health: HealthComponent = p2.get_node("Health") as HealthComponent
	var before: float = health.current_health
	_press(&"p1_punch", true)
	await _frames(1)
	_press(&"p1_punch", false)
	await _frames(30)
	_check(health.current_health < before, "player 1 punch damages player 2")


func _bomb() -> void:
	await _respawn_both()
	var p1: SpazBody = _main.get_actor(1)
	var carry: CarryComponent = p1.get_node("Carry") as CarryComponent
	_press(&"p1_bomb", true)
	await _frames(1)
	_press(&"p1_bomb", false)
	await _frames(3)
	var held: RigidBody3D = carry.held_body()
	_check(held is BombBase, "player 1 pulls out a bomb")
	_press(&"p1_bomb", true)
	await _frames(1)
	_press(&"p1_bomb", false)
	await _frames(3)
	# Threshold from the config (PLAN section 12.3): half the no-direction throw speed.
	var idle_speed: float = (p1.get_node("Movement") as MovementComponent).feel_config.idle_throw_speed
	_check(carry.held_body() == null and is_instance_valid(held) and held.linear_velocity.length() > idle_speed * 0.5,
		"player 1 throws the bomb")

	var p2: SpazBody = _main.get_actor(2)
	var health: HealthComponent = p2.get_node("Health") as HealthComponent
	var before: float = health.current_health
	var bomb: BombBase = BOMB.instantiate() as BombBase
	bomb.top_level = true
	bomb.position = p2.global_position + Vector3(-0.6, -0.4, 0)
	_main.add_child(bomb)
	await _frames(1)
	bomb.request_explosion()
	await _frames(4)
	p2 = _main.get_actor(2)
	_check(p2 != null and health.current_health < before, "bomb blast damages player 2")
	var ragdoll: RagdollComponent = p2.get_node("Ragdoll") as RagdollComponent
	var body: RigidBody3D = ragdoll.get_physics_body()
	var launched: bool = ragdoll.is_ragdolled() and is_instance_valid(body) and body.linear_velocity.length() > 1.0
	_check(launched or p2.velocity.length() > 1.0, "bomb blast launches player 2")
	await _frames(70)


func _fall_scoring() -> void:
	await _respawn_both()
	var p2: SpazBody = _main.get_actor(2)
	var score: int = _main.get_score(1)
	p2.global_position = Vector3(0, -10, 0)
	await _frames(4)
	_check(_main.get_score(1) == score + 1 and _main.get_score(2) == 0, "fall into hazard scores for the opponent")
	_check((p2.get_node("Health") as HealthComponent).is_dead, "fallen player dies")
	await _seconds(0.35)
	var fresh: SpazBody = _main.get_actor(2)
	_check(fresh != null and fresh != p2 and not is_instance_valid(p2), "fallen player respawns as a fresh instance")
	_check(fresh != null and fresh.global_position.distance_to(Vector3(3, 1, 0)) < 0.6
		and is_equal_approx((fresh.get_node("Health") as HealthComponent).current_health, 100.0),
		"respawned player is at spawn with full health")


func _hp_scoring() -> void:
	await _respawn_both()
	var score: int = _main.get_score(2)
	EventBus.publish_entity_hit(_main.get_actor(1), 999.0, 0.0)
	await _frames(2)
	_check(_main.get_score(2) == score + 1, "health death scores for the opponent")
	await _seconds(0.35)
	_check(_main.get_actor(1) != null, "health death respawns")


func _rapid_fall_events() -> void:
	await _respawn_both()
	var p1: SpazBody = _main.get_actor(1)
	var score: int = _main.get_score(2)
	for i: int in 30:
		if is_instance_valid(p1) and p1.is_inside_tree():
			EventBus.publish_entity_fell_out(p1)
		await _seconds(0.05)
	_check(_main.get_score(2) == score + 1, "30 rapid fall events score once")
	await _seconds(0.35)
	_check(_main.get_actor(1) != null and _main.get_actor(1).get_parent() == _main.get_node("Players")
		and _main.get_node("Players").get_children().filter(func(n: Node) -> bool: return n.name == &"Player1").size() == 1,
		"one player 1 after rapid events")


func _out_of_bounds() -> void:
	await _respawn_both()
	var score: int = _main.get_score(2)
	var p1: SpazBody = _main.get_actor(1)
	p1.global_position = Vector3(400, 5, 0)
	await _frames(4)
	_check(_main.get_score(2) == score + 1, "body flung beyond the fall zone still scores")
	await _seconds(0.35)


func _round_end() -> void:
	await _respawn_both()
	_round_events.clear()
	var guard: int = 0
	while not _main.is_round_over() and guard < 10:
		guard += 1
		var p2: SpazBody = _main.get_actor(2)
		_unprotect()
		if p2 != null:
			EventBus.publish_entity_hit(p2, 999.0, 0.0)
		await _seconds(0.25)
	_check(_main.is_round_over() and _round_events.size() == 1, "round ends once at target score")
	var winners: Array = _round_events[0] if not _round_events.is_empty() else []
	_check(winners.size() >= 1 and winners.has(1), "player 1 announced as winner")
	var banner: Label = _main.get_node("Hud/Banner") as Label
	_check(banner.visible, "winner banner visible")
	var p1_score: int = _main.get_score(1)
	var p2_score: int = _main.get_score(2)
	var p1_actor: SpazBody = _main.get_actor(1)
	if p1_actor != null:
		EventBus.publish_entity_hit(p1_actor, 999.0, 0.0)
	await _frames(2)
	_check(_main.get_score(2) == p2_score and _main.get_score(1) == p1_score, "deaths after round end do not score")
	await _seconds(0.5)
	_check(not _main.is_round_over() and _main.get_score(1) == 0 and _main.get_score(2) == 0 and not banner.visible,
		"round resets scores")
	_check(_main.get_actor(1) != null and _main.get_actor(2) != null, "round reset respawns both players")


func _edges() -> void:
	_check(_main.spawn_player(0) == null and _main.spawn_player(3) == null and _main.spawn_player(-1) == null,
		"invalid slots rejected")
	var rule: GameModeRule = _main.rule
	_main.rule = null
	_main.player_scene = null
	for delay: float in [0.0, -5.0, NAN, INF]:
		_main.respawn_delay = delay
		EventBus.publish_entity_hit(_main.get_actor(2), 999.0, 0.0)
		await _frames(3)
		_check(_main.get_actor(2) != null, "respawn delay %s handled" % delay)
	_main.respawn_delay = 0.2
	_main.player_scene = MAIN
	_check(_main.spawn_player(1) == null, "wrong player scene rejected")
	_main.player_scene = null
	_check(_main.spawn_player(1) != null, "null player scene falls back to default")
	_main.rule = rule
	await _frames(2)
	_check(EventBus.publish_entity_hit(null, 1.0, 1.0) == false, "null hit ignored")


func _spawn_cycles() -> void:
	await _frames(5)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 50:
		_main.spawn_player(1 + i % 2)
		await _frames(1)
	await _frames(5)
	var players: Node = _main.get_node("Players")
	var characters: int = players.get_children().filter(func(n: Node) -> bool: return n is SpazBody).size()
	_check(characters == 2, "50 spawn cycles leave two characters")
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == orphans, "50 spawn cycles leave no orphans")
	var finite: bool = true
	for slot: int in [1, 2]:
		var actor: SpazBody = _main.get_actor(slot)
		finite = finite and actor != null and actor.global_position.is_finite() and actor.velocity.is_finite()
	_check(finite, "player transforms stay finite")


func _respawn_both() -> void:
	_main.spawn_player(1)
	_main.spawn_player(2)
	await _frames(8)
	_unprotect()


func _protected(slot: int) -> bool:
	var actor: SpazBody = _main.get_actor(slot)
	return actor != null and (actor.get_node("Health") as HealthComponent).is_invincible()


## The checks below hit players right after spawning; clear the spawn protection first.
func _unprotect() -> void:
	for slot: int in [1, 2]:
		var actor: SpazBody = _main.get_actor(slot)
		if actor != null:
			(actor.get_node("Health") as HealthComponent).grant_spawn_protection(0.0)


func _press(action: StringName, pressed: bool) -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(event)


## Counts are in 60ths of a second.
func _frames(count: int) -> void:
	for i: int in roundi(count * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame


func _seconds(seconds: float) -> void:
	await _frames(maxi(1, ceili(seconds * 60.0)))


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("T-107 FAIL: ", label)
