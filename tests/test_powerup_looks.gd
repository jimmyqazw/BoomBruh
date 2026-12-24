extends Node3D
## T-728: gloves on the hands, the shield ball and the ice bomb's own blast, offline and on an online player's machine.
##   godot --headless --path . res://tests/test_powerup_looks.tscn

const BODY: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const BEAR: PackedScene = preload("res://assets/models/characters/teddy_bear/teddy_bear.glb")

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var ground := StaticBody3D.new()
	var box := CollisionShape3D.new()
	box.shape = BoxShape3D.new()
	(box.shape as BoxShape3D).size = Vector3(40, 1, 40)
	box.position.y = -0.5
	ground.add_child(box)
	add_child(ground)
	await _worn()
	await _online()
	await _ice()
	print("T-728 POWERUP_LOOKS %s %d/%d" % ["PASS" if _failures == 0 else "FAIL", _checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _worn() -> void:
	var actor: SpazBody = await _spawn(Vector3(0, SpazBody.STAND_HEIGHT, 0))
	var look := actor.get_node(^"StatusLook") as StatusLook
	var status := actor.get_node(^"Status") as StatusComponent
	_check(not look.gloves_shown() and not look.shield_shown(), "nothing is worn at first")
	EventBus.publish_powerup_pickup(actor, &"gloves")
	await _frames(2)
	_check(look.gloves_shown() and not look.shield_shown(), "a gloves box puts gloves on")
	var left: Vector3 = look.glove_at(0).origin
	var right: Vector3 = look.glove_at(1).origin
	_check((look.get_node(^"Gloves") as MultiMeshInstance3D).multimesh.mesh != null and left.distance_to(actor.visual.drawn(SpazBody.Part.LOWER_ARM_L).origin) < 0.2
		and right.distance_to(actor.visual.drawn(SpazBody.Part.LOWER_ARM_R).origin) < 0.2 and left.distance_to(right) > 0.2,
		"one glove is on each hand")
	status.set_physics_process(false)
	_pass(status, 18.5)
	_check(status.gloves_ending() and status.wears_gloves(), "the gloves warn before they run out")
	_pass(status, 1.6)
	await _frames(2)
	_check(not status.wears_gloves() and not look.gloves_shown(), "the gloves are gone after their time")

	EventBus.publish_powerup_pickup(actor, &"shield")
	await _frames(2)
	_check(look.shield_shown() and not look.gloves_shown(), "a shield box puts a ball around the body")
	_check((look.get_node(^"Shield") as Node3D).global_position.distance_to(actor.torso().global_position) < 0.3, "the ball is around the body")
	_pass(status, 33.0)
	await get_tree().create_timer(StatusLook.BUBBLE_OUT + 0.15).timeout
	_check(status.shield_points() <= 0.0 and not look.shield_shown(), "the ball is gone when the shield has run out")

	EventBus.publish_powerup_pickup(actor, &"shield")
	EventBus.publish_powerup_pickup(actor, &"gloves")
	await _frames(2)
	_check(look.shield_shown() and look.gloves_shown(), "both can be worn at once")
	EventBus.publish_entity_hit(actor, 1000.0, 0.0)
	await _frames(3)
	var gone: bool = not is_instance_valid(look) or not look.gloves_shown()
	await get_tree().create_timer(StatusLook.BUBBLE_OUT + 0.15).timeout
	_check(gone and (not is_instance_valid(look) or not look.shield_shown()), "death takes both off")
	if is_instance_valid(actor):
		actor.queue_free()

	var before: int = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	for i: int in 10:
		var other: SpazBody = await _spawn(Vector3(5, SpazBody.STAND_HEIGHT, 0))
		EventBus.publish_powerup_pickup(other, &"shield")
		EventBus.publish_powerup_pickup(other, &"gloves")
		await _frames(1)
		other.queue_free()
		await _frames(2)
	_check(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) <= before, "10 characters come and go without orphans")


func _online() -> void:
	var state := NetProtocol.State.new()
	var sent := NetProtocol.Character.new()
	sent.id = 7
	sent.shield = 0.5
	sent.flags = NetProtocol.GLOVES
	for part: int in NetProtocol.PARTS:
		sent.poses.append(Transform3D(Basis.IDENTITY, Vector3(0, 1, 0)))
	state.characters[7] = sent
	var got: NetProtocol.State = NetProtocol.read_state(NetProtocol.pack_state(state))
	var puppet: NetPuppet = NetPuppet.create(BEAR, Color.WHITE)
	add_child(puppet)
	await _frames(2)
	var look := puppet.get_node(^"StatusLook") as StatusLook
	puppet.pose(got.characters[7], got.characters[7], 1.0, 0.01)
	await _frames(2)
	_check(look.gloves_shown() and look.shield_shown(), "an online player sees gloves and shield")
	got.characters[7].flags = 0
	got.characters[7].shield = 0.0
	puppet.pose(got.characters[7], got.characters[7], 1.0, 0.01)
	await get_tree().create_timer(StatusLook.BUBBLE_OUT + 0.15).timeout
	_check(not look.gloves_shown() and not look.shield_shown(), "and sees them go")
	puppet.queue_free()


func _ice() -> void:
	var pool := VfxPool.new()
	add_child(pool)
	var audio := AudioManager.new()
	add_child(audio)
	var heard: Array[StringName] = []
	audio.played.connect(func(id: StringName, _usec: int) -> void: heard.append(id))
	var effects: Array[StringName] = []
	var listen: Callable = func(_at: Vector3, _radius: float) -> void: effects.append(EventBus.explosion_effect)
	EventBus.explosion_occurred.connect(listen)
	for path: String in ["res://scenes/weapons/bomb_ice.tscn", "res://scenes/weapons/bomb_basic.tscn"]:
		heard.clear()
		effects.clear()
		var ice: bool = path.contains("ice")
		var bomb := (load(path) as PackedScene).instantiate() as BombBase
		bomb.position = Vector3(-6, 0.4, 0)
		add_child(bomb)
		await get_tree().physics_frame
		bomb.request_explosion()
		for i: int in 3:
			await get_tree().physics_frame
		_check(pool.active_count(VfxPool.Kind.EXPLOSION) == 1 and pool.active_count(VfxPool.Kind.ICE_BLAST) == (1 if ice else 0),
			"%s: %s" % [path.get_file(), "the ice blast plays" if ice else "no ice blast"])
		_check(heard.has(&"ice_explosion") == ice and heard.has(&"explosion") != ice, "%s sounds right %s" % [path.get_file(), str(heard)])
		_check(effects == ([&"freeze"] if ice else [&""]) and EventBus.explosion_effect == &"", "the effect is told only during the event")
		for entry: Dictionary in pool._active:
			if int(entry["kind"]) == VfxPool.Kind.EXPLOSION:
				_check(not bool(entry["tnt"]) and bool(entry["ice"]) == ice, "%s is not drawn as TNT" % path.get_file())
			elif int(entry["kind"]) == VfxPool.Kind.ICE_BLAST:
				_check((entry["node"] as IceBlast).crystal_count() == IceBlast.CRYSTALS, "crystals stand on the floor")
		for i: int in 40:
			pool.advance(0.1)
		_check(pool.active_count(VfxPool.Kind.EXPLOSION) == 0 and pool.active_count(VfxPool.Kind.ICE_BLAST) == 0, "and goes back to the pool")
	var most: int = 0
	for i: int in 20:
		pool.play_explosion(Vector3((i % 5) * 3.0 - 6.0, 0.4, (i / 5) * 3.0 - 6.0), 3.0, true)
		most = maxi(most, pool.active_particles())
	_check(most <= pool.max_particles and pool.active_count(VfxPool.Kind.ICE_BLAST) == pool.ice_blast_pool, "20 ice bombs at once stay in budget (%d particles)" % most)
	pool.clear()
	_check(pool.play_explosion(Vector3(0, 60, 0), 3.0, true), "a blast in the air")
	_check(not pool.play_explosion(Vector3(NAN, 0, 0), 3.0, true) and not pool.play_explosion(Vector3.ZERO, -500.0, true), "bad numbers are refused")
	EventBus.explosion_occurred.disconnect(listen)
	pool.queue_free()
	audio.queue_free()


func _spawn(at: Vector3) -> SpazBody:
	var actor := BODY.instantiate() as SpazBody
	actor.model = BEAR
	actor.position = at
	add_child(actor)
	await _frames(2)
	return actor


func _pass(status: StatusComponent, seconds: float) -> void:
	for i: int in ceili(seconds / StatusComponent.MAX_STEP_SECONDS):
		status._physics_process(StatusComponent.MAX_STEP_SECONDS)


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame
		await get_tree().process_frame


func _check(ok: bool, title: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("%s %s" % ["ok  " if ok else "FAIL", title])
