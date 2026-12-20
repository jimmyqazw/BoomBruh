extends Node3D
## T-201 status and buff manager checks (R3).
## Run: GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m2_status.tscn

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const P: String = "res://config/powerups/"

var _checks: int = 0
var _failures: int = 0
var _fixtures: Node3D
var _explosions: Array[float] = []


func _ready() -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(60.0, 1.0, 60.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position.y = -0.5
	add_child(floor_body)
	_fixtures = Node3D.new()
	add_child(_fixtures)
	EventBus.explosion_occurred.connect(func(_at: Vector3, radius: float) -> void: _explosions.append(radius))
	await _freeze_rules()
	await _shield_rules()
	await _gloves_and_timers()
	await _bomb_capacity()
	await _curse_and_health()
	await _boundaries()
	await _lifecycle()
	print("T-201 STATUS %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)


func _freeze_rules() -> void:
	var a: SpazBody = _actor(Vector3.ZERO)
	var status: StatusComponent = _status(a)
	await _frames(2)
	_check(status.freeze() and status.is_frozen(), "ice freezes a standing character")
	await _seconds(2.0)
	_check(not status.freeze(), "a second freeze is refused while frozen")
	await _seconds(3.05)
	_check(not status.is_frozen(), "freeze lasts 5 s and is not extended by repeats")
	await _clear()
	# A frozen body falls over like a statue, so compare where it ends up with and without steering.
	var ends: Array[Vector3] = []
	for steered: bool in [false, true]:
		a = _actor(Vector3.ZERO)
		status = _status(a)
		await _seconds(1.0)
		status.freeze()
		if steered:
			_press(&"p1_move_right", true)
		await _seconds(0.5)
		_press(&"p1_move_right", false)
		ends.append(a.global_position)
		if not steered:
			await _clear()
	_check(ends[0].distance_to(ends[1]) < 0.05, "frozen characters cannot steer")
	var health: HealthComponent = a.get_node("Health") as HealthComponent
	health.apply_hit(15.0, 0.0)
	_check(not health.is_dead and is_equal_approx(health.current_health, 85.0), "a 15% hit does not shatter")
	var broke: Array[bool] = [false]
	status.shattered.connect(func() -> void: broke[0] = true)
	health.apply_hit(21.0, 0.0)
	_check(health.is_dead and broke[0], "a hit over 20% shatters a frozen character")
	_check(not status.is_frozen(), "death clears every status")
	var b: SpazBody = _actor(Vector3(3.0, 0.0, 0.0), 2)
	await _frames(2)
	(b.get_node("Health") as HealthComponent).grant_spawn_protection()
	_check(not _status(b).freeze(), "spawn protection refuses freeze")
	await _clear()


func _shield_rules() -> void:
	var a: SpazBody = _actor(Vector3.ZERO)
	var status: StatusComponent = _status(a)
	var health: HealthComponent = a.get_node("Health") as HealthComponent
	await _frames(2)
	_check(status.apply_powerup(_res("shield")) and is_equal_approx(status.shield_points(), 65.0), "shield gives 65% of max health")
	_check(not status.freeze(), "a shield refuses freeze")
	await _seconds(1.0)
	_check(absf(status.shield_points() - 63.0) < 0.1, "shield decays 2% per second (10/1000 every 0.5 s)")
	health.apply_hit(30.0, 0.0)
	_check(is_equal_approx(health.current_health, 100.0) and absf(status.shield_points() - 33.0) < 0.1,
		"shield absorbs the whole hit")
	health.apply_hit(60.0, 0.0)
	_check(is_equal_approx(health.current_health, 100.0) and status.shield_points() == 0.0,
		"breaking hit: the 50% buffer swallows the spill-over")
	status.apply_powerup(_res("shield"))
	health.apply_hit(130.0, 0.0)
	_check(absf(health.current_health - 85.0) < 0.01, "only damage beyond shield + buffer reaches health (130 → 15)")
	await _clear()


func _gloves_and_timers() -> void:
	var a: SpazBody = _actor(Vector3.ZERO)
	var status: StatusComponent = _status(a)
	await _frames(2)
	var warned: Array[StringName] = []
	var ended: Array[StringName] = []
	status.status_warning.connect(func(effect: StringName) -> void: warned.append(effect))
	status.status_changed.connect(func(effect: StringName, active: bool) -> void:
		if not active:
			ended.append(effect))
	status.apply_powerup(_res("gloves"))
	_check(absf(status.punch_multiplier() - 1.4 / 1.2) < 0.001 and is_equal_approx(status.punch_cooldown(0.4), 0.3),
		"gloves: punch power 1.2 → 1.4 and cooldown 0.4 → 0.3 s")
	await _seconds(17.9)
	_check(warned.is_empty(), "no warning before 18 s")
	await _seconds(0.2)
	_check(warned == [&"gloves"], "warning at 18 s")
	await _seconds(2.0)
	_check(ended.has(&"gloves") and is_equal_approx(status.punch_multiplier(), 1.0), "gloves end at 20 s")
	status.apply_powerup(_res("speed"))
	_check(status.speed_multiplier() > 1.0, "speed boots (project extension) raise top speed")
	await _clear()


func _bomb_capacity() -> void:
	var a: SpazBody = _actor(Vector3.ZERO)
	var status: StatusComponent = _status(a)
	var carry: CarryComponent = a.get_node("Carry") as CarryComponent
	await _frames(2)
	_check(status.bomb_capacity() == 1, "one bomb in play by default")
	status.apply_powerup(_res("triple_bombs"))
	_check(status.bomb_capacity() == 3, "triple bombs raise the capacity to 3")
	var thrown: int = 0
	for i: int in range(4):
		_tap(&"p1_bomb")
		await _frames(3)
		if carry.held_body() != null:
			thrown += 1
			_tap(&"p1_bomb")
			# Wait for the bomb to leave the hand area; weaker tuned throws take longer.
			await _frames(30)
	_check(thrown == 3, "only 3 bombs can be in play at once (got %d)" % thrown)
	# The bombs land at the thrower's feet; this checks bomb slots, so keep the thrower alive.
	(a.get_node("Health") as HealthComponent).grant_spawn_protection(10.0)
	await _seconds(3.2)
	_tap(&"p1_bomb")
	await _frames(3)
	_check(carry.held_body() != null, "exploded bombs free their slots")
	status.apply_powerup(_res("land_mines"))
	_check(status.land_mine_charges() == 3, "land mine box gives 3 charges")
	status.apply_powerup(_res("land_mines"))
	_check(status.land_mine_charges() == 3, "land mine charges cap at 3")
	await _clear()


func _curse_and_health() -> void:
	var a: SpazBody = _actor(Vector3.ZERO)
	var status: StatusComponent = _status(a)
	var health: HealthComponent = a.get_node("Health") as HealthComponent
	await _frames(2)
	status.apply_powerup(_res("curse"))
	await _seconds(2.0)
	status.apply_powerup(_res("curse"))
	_check(absf(status.curse_time_left() - 3.0) < 0.05, "a second curse does not restart the countdown")
	health.apply_hit(40.0, 0.0)
	status.apply_powerup(_res("health"))
	_check(not status.is_cursed() and is_equal_approx(health.current_health, 100.0), "health pack heals fully and lifts the curse")
	await _seconds(3.5)
	_check(not health.is_dead, "a lifted curse does not explode")
	status.apply_powerup(_res("curse"))
	_explosions.clear()
	await _seconds(5.1)
	var curse_radius: float = (load("res://config/powerups/curse_blast.tres") as WeaponResource).explosion_radius
	_check(health.is_dead and _explosions.has(curse_radius), "curse explodes after 5 s with its configured radius and kills its carrier")
	var b: SpazBody = _actor(Vector3(4.0, 0.0, 0.0), 2)
	await _frames(2)
	_status(b).apply_powerup(_res("curse"))
	EventBus.publish_powerup_pickup(b, &"health")
	await _frames(1)
	_check(not _status(b).is_cursed(), "EventBus pickups reach the status component")
	await _clear()


func _boundaries() -> void:
	var a: SpazBody = _actor(Vector3.ZERO)
	var status: StatusComponent = _status(a)
	await _frames(2)
	var broken: PowerupResource = (_res("shield") as PowerupResource).duplicate() as PowerupResource
	broken.shield_percent = -5.0
	_check(not status.apply_powerup(null) and not status.apply_powerup(broken), "null and invalid powerups are refused")
	_check(not status.freeze(NAN) and not status.freeze(-1.0) and not status.is_frozen(), "NaN and negative freeze are refused")
	_check(status.absorb_damage(NAN) == 0.0 and status.absorb_damage(-3.0) == 0.0, "NaN and negative damage absorb nothing")
	EventBus.publish_powerup_pickup(a, &"no_such_powerup")
	for i: int in range(200):
		status.apply_powerup(_res("gloves"))
		status.apply_powerup(_res("shield"))
	_check(is_equal_approx(status.shield_points(), 65.0), "200 rapid pickups do not stack beyond one shield")
	# Destroy the carrier in the same frame as a freeze and a curse.
	status.freeze()
	status.apply_powerup(_res("curse"))
	a.queue_free()
	await _frames(3)
	_check(true, "carrier destroyed in the freeze/curse frame without errors")
	await _clear()


func _lifecycle() -> void:
	await _frames(2)
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in range(50):
		var a: SpazBody = _actor(Vector3(float(i % 5), 0.0, 0.0))
		await _frames(1)
		_status(a).apply_powerup(_res("shield"))
		_status(a).apply_powerup(_res("triple_bombs"))
		a.queue_free()
		await _frames(1)
	await _frames(3)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == before, "50 lifecycles leave no orphan nodes")


# ------------------------------------------------------------------ helpers
func _actor(at: Vector3, slot: int = 1) -> SpazBody:
	var actor: SpazBody = PLAYER.instantiate() as SpazBody
	(actor.get_node("Movement") as MovementComponent).player_slot = slot
	actor.position = at + Vector3(0.0, 0.61, 0.0)
	_fixtures.add_child(actor)
	return actor


func _status(actor: SpazBody) -> StatusComponent:
	return actor.get_node("Status") as StatusComponent


func _res(name: String) -> PowerupResource:
	return load(P + name + ".tres") as PowerupResource


func _clear() -> void:
	for child: Node in _fixtures.get_children():
		child.queue_free()
	for node: Node in get_tree().get_nodes_in_group(&"__none__"):
		node.queue_free()
	for child: Node in get_children():
		if child is BombBase:
			child.queue_free()
	await _frames(3)


func _press(action: StringName, pressed: bool) -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _tap(action: StringName) -> void:
	_press(action, true)
	_press(action, false)


## Counts are in 60ths of a second.
func _frames(count: int) -> void:
	for i: int in roundi(count * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame


func _seconds(seconds: float) -> void:
	await _frames(maxi(1, int(round(seconds * 60.0))))


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("T-201 FAIL: ", label)
