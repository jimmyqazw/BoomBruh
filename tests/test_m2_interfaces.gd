extends Node3D
## T-207 shared interfaces: control sources for 8 seats, grabbable props and EventBus events (R3).
## Run: GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m2_interfaces.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const BASIC: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")

var _checks: int = 0
var _failures: int = 0
var _fixtures: Node3D
var _events: Dictionary[StringName, Array] = {}


func _ready() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(120.0, 1.0, 120.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position.y = -0.5
	add_child(floor_body)
	_fixtures = Node3D.new()
	add_child(_fixtures)
	_listen()
	_seat_sources()
	await _eight_seats()
	await _keyboard_unchanged()
	await _actions_and_events()
	await _grabbable_prop()
	await _kill_credit_and_ice()
	await _round_events()
	await _extremes()
	print("T-207 INTERFACES %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)


func _listen() -> void:
	for event: StringName in [&"entity_damaged", &"character_spawned", &"character_died", &"punch_thrown",
			&"character_jumped", &"character_landed", &"body_thrown", &"entity_frozen", &"entity_shattered",
			&"score_changed", &"round_started", &"time_remaining_changed"]:
		_events[event] = []
		var sink: Array = _events[event]
		EventBus.connect(event, func(a: Variant = null, b: Variant = null, c: Variant = null,
				d: Variant = null, e: Variant = null) -> void:
			sink.append([a, b, c, d, e]))


func _seat_sources() -> void:
	_check(ControlSource.for_seat(1) is ActionControlSource and ControlSource.for_seat(2) is ActionControlSource,
		"seats 1–2 read their InputMap actions")
	var inert: bool = true
	for seat: int in range(3, 9):
		inert = inert and ControlSource.for_seat(seat) is ScriptedControlSource
	_check(inert, "seats 3–8 without InputMap actions get an inert scripted source")
	_check(ControlSource.for_seat(-5) is ActionControlSource and ControlSource.for_seat(999) is ScriptedControlSource,
		"out-of-range seats clamp to 1..8")
	var keys: ActionControlSource = ControlSource.for_seat(1) as ActionControlSource
	var idle_run: float = keys.run_strength()
	Input.action_press(&"p1_punch")
	var punch_run: float = keys.run_strength()
	Input.action_release(&"p1_punch")
	_check(idle_run == 0.0 and punch_run == 1.0 and keys.run_strength() == 0.0,
		"holding punch runs, like the original's hold-any-button run")


func _eight_seats() -> void:
	var actors: Array[SpazBody] = []
	var controls: Array[ScriptedControlSource] = []
	for seat: int in range(1, 9):
		var actor: SpazBody = _actor(Vector3(float(seat) * 3.0 - 13.5, 0.0, 0.0), seat)
		var source: ScriptedControlSource = ScriptedControlSource.new()
		source.set_move(Vector2(0.0, -1.0))
		source.set_run(1.0)
		_movement(actor).control = source
		actors.append(actor)
		controls.append(source)
	var starts: Array[float] = []
	for actor: SpazBody in actors:
		starts.append(actor.global_position.z)
	await _seconds(0.6)
	var all_moved: bool = true
	# A quarter of what the run speed covers in 0.6 s, so PO feel changes never fail this.
	var expected: float = 0.25 * MovementComponent.DEFAULT_FEEL.run_speed * 0.6
	for i: int in actors.size():
		all_moved = all_moved and actors[i].global_position.z < starts[i] - expected
	_check(all_moved, "8 seats driven by scripted sources all run forward")
	_check(_movement(actors[7]).player_slot == 8, "player_slot accepts seat 8")
	await _clear()


func _keyboard_unchanged() -> void:
	var actor: SpazBody = _actor(Vector3.ZERO, 1)
	await _frames(3)
	var x: float = actor.global_position.x
	Input.action_press(&"p1_move_right")
	await _seconds(0.4)
	Input.action_release(&"p1_move_right")
	var expected: float = 0.25 * MovementComponent.DEFAULT_FEEL.walk_speed * 0.4
	_check(actor.global_position.x > x + expected, "keyboard seat 1 still moves through the default source")
	# Replacing and then clearing the control returns to the seat's InputMap source.
	var movement: MovementComponent = _movement(actor)
	var changes: Array[ControlSource] = []
	movement.control_changed.connect(func(source: ControlSource) -> void: changes.append(source))
	var scripted: ScriptedControlSource = ScriptedControlSource.new()
	movement.control = scripted
	movement.control = null
	_check(changes.size() == 2 and movement.control is ActionControlSource, "control swap and reset emit control_changed")
	var jumps: int = _events[&"character_jumped"].size()
	scripted.press(ControlSource.JUMP)
	await _frames(2)
	_check(_events[&"character_jumped"].size() == jumps, "a replaced source no longer drives the character")
	await _clear()


func _actions_and_events() -> void:
	var a: SpazBody = _actor(Vector3.ZERO, 3)
	var b: SpazBody = _actor(Vector3(0.0, 0.0, -0.75), 4)
	var source: ScriptedControlSource = ScriptedControlSource.new()
	_movement(a).control = source
	_health(a).grant_spawn_protection(0.0)
	_health(b).grant_spawn_protection(0.0)
	await _seconds(0.5)
	_reset_events()
	source.press(ControlSource.JUMP)
	_check(_events[&"character_jumped"].size() == 1 and a.velocity.y > 0.0, "scripted jump acts in the same frame")
	await _seconds(1.0)
	var landed: Array = _events[&"character_landed"].filter(func(e: Array) -> bool: return e[0] == a)
	_check(landed.size() >= 1 and float(landed[0][1]) > 0.0, "landing reports a positive impact speed")

	_reset_events()
	source.press(ControlSource.PUNCH)
	await _seconds(0.4)
	var hits: Array = _events[&"entity_damaged"].filter(func(e: Array) -> bool: return e[0] == b)
	_check(_events[&"punch_thrown"].size() == 1, "scripted punch publishes punch_thrown")
	_check(hits.size() == 1 and hits[0][3] == a and hits[0][4] == &"punch", "punch hit carries its attacker and weapon id")
	await _seconds(1.5)

	# Bomb, then punch while holding: throws instead of punching.
	_reset_events()
	source.press(ControlSource.BOMB)
	await _frames(2)
	var bomb: BombBase = _carry(a).held_body() as BombBase
	_check(is_instance_valid(bomb) and bomb.source == a, "scripted bomb press spawns a held bomb owned by its planter")
	source.press(ControlSource.PUNCH)
	await _frames(2)
	_check(_events[&"body_thrown"].size() == 1 and _events[&"punch_thrown"].is_empty(),
		"punch while holding throws and does not swing")
	if is_instance_valid(bomb):
		bomb.global_position = b.global_position + Vector3(0.5, 0.2, 0.0)
		bomb.request_explosion()
	await _frames(4)
	var blast: Array = _events[&"entity_damaged"].filter(func(e: Array) -> bool: return e[0] == b)
	_check(blast.size() >= 1 and blast[0][3] == a and blast[0][4] == &"basic_bomb",
		"blast hit names the planter and the weapon id")
	# Rapid repeated presses in one frame only start one swing.
	await _seconds(1.5)
	_reset_events()
	for i: int in 100:
		source.press(ControlSource.PUNCH)
	_check(_events[&"punch_thrown"].size() == 1, "100 presses in one frame start one punch")
	await _clear()


func _grabbable_prop() -> void:
	var a: SpazBody = _actor(Vector3.ZERO, 5)
	var source: ScriptedControlSource = ScriptedControlSource.new()
	_movement(a).control = source
	var prop: RigidBody3D = RigidBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	# 25 cm: with PO's 0.4 grab radius the reach ends 0.2 m above the floor, and a 20 cm box only
	# grazed it (under a millimetre), so the result flipped with the body's bob.
	box.size = Vector3(0.25, 0.25, 0.25)
	shape.shape = box
	prop.add_child(shape)
	prop.collision_mask = 1
	prop.position = Vector3(0.0, 0.15, -0.35)
	_fixtures.add_child(prop)
	_check(not CarryComponent.register_grabbable(null), "registering null is refused")
	_check(CarryComponent.register_grabbable(prop) and (prop.collision_layer & CarryComponent.GRABBABLE_LAYER) != 0,
		"register_grabbable puts the prop on the grab layer")
	await _seconds(0.4)
	source.press(ControlSource.GRAB)
	await _frames(3 + ceili(CarryComponent.PICKUP_CATCH_DELAY * 60.0) + 1)
	_check(_carry(a).held_body() == prop, "a registered prop can be grabbed")
	await _frames(20)
	_check(_carry(a).held_body() == prop, "the prop stays held")
	_reset_events()
	# Throw strength is a feel value (config/po_feel.json), so check direction, not distance.
	var held_z: float = prop.global_position.z
	source.set_move(Vector2(0.0, -1.0))
	source.press(ControlSource.GRAB)
	await _frames(2)
	source.set_move(Vector2.ZERO)
	await _seconds(0.5)
	_check(_carry(a).held_body() == null and _events[&"body_thrown"].size() == 1 and prop.global_position.z < held_z - 0.3,
		"the prop is thrown forward (%.2f m)" % (held_z - prop.global_position.z))
	# A prop that is not registered is ignored.
	CarryComponent.unregister_grabbable(prop)
	prop.global_position = a.global_position + Vector3(0.0, 0.0, -0.35)
	prop.linear_velocity = Vector3.ZERO
	await _seconds(0.5)
	source.press(ControlSource.GRAB)
	await _frames(3 + ceili(CarryComponent.PICKUP_CATCH_DELAY * 60.0) + 1)
	_check(_carry(a).held_body() == null, "unregistered props cannot be grabbed")
	await _clear()


func _kill_credit_and_ice() -> void:
	var a: SpazBody = _actor(Vector3.ZERO, 6)
	var b: SpazBody = _actor(Vector3(0.0, 0.0, -0.75), 7)
	var source: ScriptedControlSource = ScriptedControlSource.new()
	_movement(a).control = source
	_health(b).grant_spawn_protection(0.0)
	await _seconds(0.5)
	_health(b).current_health = 1.0
	_reset_events()
	source.press(ControlSource.PUNCH)
	await _seconds(0.4)
	var deaths: Array = _events[&"character_died"].filter(func(e: Array) -> bool: return e[0] == b)
	_check(deaths.size() == 1 and deaths[0][1] == a, "character_died credits the last attacker")
	await _clear()

	var c: SpazBody = _actor(Vector3(10.0, 0.0, 0.0), 1)
	_health(c).grant_spawn_protection(0.0)
	await _frames(3)
	_reset_events()
	(c.get_node("Status") as StatusComponent).freeze(2.0)
	_check(_events[&"entity_frozen"].size() == 1 and is_equal_approx(float(_events[&"entity_frozen"][0][1]), 2.0),
		"freeze publishes entity_frozen with its duration")
	EventBus.publish_entity_hit(c, 900.0, 0.0)
	await _frames(2)
	_check(_events[&"entity_shattered"].size() == 1 and _events[&"character_died"].size() == 1
			and _events[&"character_died"][0][1] == null, "a frozen character shatters; a world hit credits nobody")
	await _clear()


func _round_events() -> void:
	_reset_events()
	var loop: GrayboxLoop = GrayboxLoop.new()
	_fixtures.add_child(loop)
	await _frames(2)
	_check(_events[&"round_started"].size() == 1 and int(_events[&"round_started"][0][0]) == 1, "round_started(1) on start")
	_check(_events[&"character_spawned"].size() == 2 and _events[&"score_changed"].size() == 2,
		"both seats spawn and report a starting score")
	var first: float = float(_events[&"time_remaining_changed"][0][0])
	await _seconds(1.2)
	var last: float = float(_events[&"time_remaining_changed"].back()[0])
	_check(first > 0.0 and last <= first - 1.0 and _events[&"time_remaining_changed"].size() <= 3,
		"time remaining counts down once per second (%.0f → %.0f)" % [first, last])
	var victim: SpazBody = loop.get_actor(1)
	_health(victim).grant_spawn_protection(0.0)
	EventBus.publish_entity_fell_out(victim)
	await _frames(2)
	var scored: Array = _events[&"score_changed"].filter(func(e: Array) -> bool: return int(e[0]) == 2 and int(e[1]) == 1)
	_check(scored.size() == 1, "a death publishes the new score")
	await _clear()


func _extremes() -> void:
	var source: ScriptedControlSource = ScriptedControlSource.new()
	source.set_move(Vector2(INF, NAN))
	var nan_safe: bool = source.move_vector() == Vector2.ZERO
	source.set_move(Vector2(999999.0, -500.0))
	var limited: bool = source.move_vector().length() <= 1.0001
	source.set_run(NAN)
	var run_safe: bool = source.run_strength() == 0.0
	source.set_run(-500.0)
	run_safe = run_safe and source.run_strength() == 0.0
	_check(nan_safe and limited and run_safe, "NaN, INF, 999999 and -500 inputs are bounded")
	source.press(&"not_an_action")
	var refused: bool = not EventBus.publish_landing(null, 1.0) and not EventBus.publish_throw(self, null, Vector3.ONE) \
		and not EventBus.publish_score(-1, 0) and not EventBus.publish_round_start(0) \
		and not EventBus.publish_time_remaining(NAN) and not EventBus.publish_frozen(self, -1.0) \
		and not EventBus.publish_character_spawned(null, 1) and not EventBus.publish_entity_hit(self, NAN, 0.0, self)
	_check(refused, "publishers refuse null, negative and NaN arguments")
	# A source that outlives its character, and a character destroyed mid-press.
	var survivor: ScriptedControlSource = ScriptedControlSource.new()
	var actor: SpazBody = _actor(Vector3.ZERO, 8)
	_movement(actor).control = survivor
	await _frames(2)
	survivor.set_held(ControlSource.BOMB, true)
	actor.free()
	survivor.press(ControlSource.PUNCH)
	survivor.press(ControlSource.JUMP)
	_check(survivor.action_pressed.get_connections().is_empty(), "freed characters drop their control connections")
	await _clear()
	await _frames(2)
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 50:
		var cycle: SpazBody = _actor(Vector3(float(i % 5), 0.0, 0.0), 1 + i % 8)
		var scripted: ScriptedControlSource = ScriptedControlSource.new()
		_movement(cycle).control = scripted
		scripted.press(ControlSource.BOMB)
		scripted.press(ControlSource.JUMP)
		await _frames(1)
		cycle.queue_free()
		await _frames(1)
	await _clear()
	await _frames(3)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == before, "50 control swap cycles leave no orphans")


func _actor(at: Vector3, seat: int) -> SpazBody:
	var actor: SpazBody = PLAYER.instantiate() as SpazBody
	(actor.get_node("Movement") as MovementComponent).player_slot = seat
	actor.position = at + Vector3(0.0, 0.61, 0.0)
	_fixtures.add_child(actor)
	return actor


func _movement(actor: SpazBody) -> MovementComponent:
	return actor.get_node("Movement") as MovementComponent


func _health(actor: SpazBody) -> HealthComponent:
	return actor.get_node("Health") as HealthComponent


func _carry(actor: SpazBody) -> CarryComponent:
	return actor.get_node("Carry") as CarryComponent


func _reset_events() -> void:
	for event: StringName in _events.keys():
		_events[event].clear()


func _clear() -> void:
	for child: Node in _fixtures.get_children():
		child.queue_free()
	await _frames(3)


## Counts are in 60ths of a second.
func _frames(count: int) -> void:
	for i: int in roundi(count * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame


func _seconds(seconds: float) -> void:
	await _frames(ceili(seconds * 60.0))


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("%s  %s" % ["PASS" if ok else "FAIL", label])
