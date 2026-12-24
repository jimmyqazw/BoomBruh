extends Node3D
## T-603 R2: pooled explosion / hit / ice effects, Trail3D trails, particle budget, lifecycle.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m6_vfx.tscn

const SHROOM: PackedScene = preload("res://scenes/arenas/arena_shroom.tscn")
const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const STEP: float = 1.0 / 60.0

var _checks: int = 0
var _failures: int = 0
var _arena: Node3D
var _pool: VfxPool


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_arena = SHROOM.instantiate() as Node3D
	add_child(_arena)
	var camera := Camera3D.new()
	add_child(camera)
	camera.look_at_from_position(Vector3(0, 14, 14), Vector3(0, 2, 0))
	_pool = _new_pool()
	await _frames(2)
	_pool_built()
	_explosion()
	_merge_and_flood()
	await _hits()
	await _ice()
	await _trails()
	_budget()
	await _extremes()
	_rapid()
	await _physics_untouched()
	await _cycles()
	print("T-603 VFX %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _new_pool(parent: Node = self) -> VfxPool:
	var pool := VfxPool.new()
	pool.rng_seed = 3
	parent.add_child(pool)
	pool.set_process(false)
	return pool


## Long enough for the slowest debris: rock chunks lie for 10 s, like the original's.
func _drain(pool: VfxPool = _pool) -> void:
	for i: int in 720:
		pool.advance(STEP)


func _pool_built() -> void:
	_check(_pool.pooled_total() == 44 and _pool.get_child_count() == 46
		and _pool.idle_count(VfxPool.Kind.EXPLOSION) == 10 and _pool.idle_count(VfxPool.Kind.TRAIL) == 12,
		"pools built up front: 10 blasts, 12 hit sparks, 6 ice bursts, 12 trails, 4 ice blasts")
	var cap: int = BlastDebris.CHUNK_MAX + BlastDebris.THICK_MAX + BlastDebris.THIN_MAX
	_check(cap <= _pool.max_particles,
		"the original's debris caps (%d chunks + %d + %d tendrils) fit the 400 budget" % [BlastDebris.CHUNK_MAX,
		BlastDebris.THICK_MAX, BlastDebris.THIN_MAX])
	_check(Performance.has_custom_monitor(VfxPool.PARTICLE_MONITOR), "publishes the perf_audit/active_particles monitor")


func _explosion() -> void:
	_pool.clear()
	var radius: float = 2.0
	EventBus.publish_explosion(Vector3(0, 2, 0), radius)
	_check(_pool.active_count(VfxPool.Kind.EXPLOSION) == 1, "EventBus.explosion_occurred plays a pooled blast")
	var entry: Dictionary = _pool._active[0]
	var node := entry["node"] as Node3D
	var lamp := node.get_node("Light") as OmniLight3D
	var outer := node.get_node("CoreOuter") as MeshInstance3D
	var shock := node.get_node("Shock") as MeshInstance3D
	var debris: BlastDebris = _pool.debris()
	var scl: float = float(entry["scl"])
	_check(scl >= VfxPool.SCL_MIN and scl <= VfxPool.SCL_MAX, "light scale scl %.2f in the original 0.6–0.9" % scl)
	var tendrils: int = debris.tendril_count()
	_check(tendrils >= 3 and tendrils <= 8 and debris.chunk_count() == 0,
		"smoke tendrils shoot out at once (%d), shrapnel waits" % tendrils)
	var brightest: float = 0.0
	var peak: float = -1.0
	var flash_end: float = -1.0
	var smoke_end: float = -1.0
	var core_end: float = -1.0
	var shock_end: float = -1.0
	var core_max: float = 0.0
	var flash_max: float = 0.0
	var sparked_at: float = -1.0
	var rocks: int = 0
	var sparks: int = 0
	var t: float = 0.0
	var step: float = 0.005
	while _pool.active_count(VfxPool.Kind.EXPLOSION) > 0 and t < 5.0:
		var bright: float = lamp.light_energy if lamp.visible else 0.0
		if bright > peak:
			peak = bright
			brightest = t
		if lamp.visible:
			flash_end = t
			flash_max = maxf(flash_max, float(entry["flash_size"]))
		if bool(entry["smoke"]):
			smoke_end = t
		if outer.visible:
			core_end = t
			core_max = maxf(core_max, outer.scale.x)
		if shock.visible:
			shock_end = t
		if sparked_at < 0.0 and debris.chunk_count(BlastDebris.Chunk.SPARK) > 0:
			sparked_at = t
		rocks = maxi(rocks, debris.chunk_count(BlastDebris.Chunk.ROCK))
		sparks = maxi(sparks, debris.chunk_count(BlastDebris.Chunk.SPARK))
		_pool.advance(step)
		t += step
	_check(absf(brightest - scl * 0.05) <= step + 0.0001 and peak >= 0.6 * _pool.light_energy
		and is_equal_approx(VfxPool.light_at(scl * 0.05, scl).x, VfxPool.PEAK_INTENSITY),
		"brightest at scl × 0.05 = %.3f s (measured %.3f s)" % [scl * 0.05, brightest])
	_check(absf(flash_end - scl * 2.0) <= step * 2.0, "light gone at scl × 2 = %.2f s (measured %.2f s)" % [scl * 2.0, flash_end])
	_check(absf(smoke_end - 1.0) <= step * 2.0, "the explosion node lives 1.0 s, like the original (measured %.2f s)" % smoke_end)
	_check(absf(core_end - VfxPool.CORE_SECONDS) <= step * 2.0 and absf(core_max - radius * _pool.look_scale * 1.2 * 0.75 * 0.9) < 0.05,
		"the core swells to 0.81 × the original-size radius and is gone at 0.26 s (measured %.2f s, %.2f m)" % [core_end, core_max])
	_check(absf(shock_end - 1.0 / VfxPool.DISTORT_FADE) <= step * 2.0, "the shock wave bends the view for 0.38 s (measured %.2f s)" % shock_end)
	_check(absf(sparked_at - VfxPool.SPARK_DELAY) <= 0.01, "shrapnel 0.05 s after the blast (measured %.3f s)" % sparked_at)
	_check(rocks >= 6 and sparks >= 14, "rock chunks (%d) and sparks with ground sparks (%d) fly" % [rocks, sparks])
	_check(absf(flash_max / radius - 0.55) < 0.02, "largest flash 0.55 × blast radius (%.2f)" % (flash_max / radius))
	print("T-603 BLAST_TIMELINE brightest=%.3fs flash_end=%.2fs smoke_end=%.2fs core_end=%.2fs shock_end=%.2fs flash_max_ratio=%.2f scl=%.2f"
		% [brightest, flash_end, smoke_end, core_end, shock_end, flash_max / radius, scl])
	_check(_pool.idle_count(VfxPool.Kind.EXPLOSION) == 10 and not node.visible, "the blast returns to the pool hidden")
	_drain()
	_check(_pool.active_particles() == 0 and debris.tendril_count() == 0, "every tendril and chunk is gone by 12 s")
	var ground: Dictionary = _arena.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(Vector3(3, 20, 3), Vector3(3, -20, 3)))
	var marks: int = _pool.scorch_count()
	if not ground.is_empty():
		_pool.play_explosion((ground["position"] as Vector3) + Vector3.UP * 0.3, 2.0)
	_check(not ground.is_empty() and _pool.scorch_count() == marks + 1, "a blast near the ground leaves a scorch mark")
	_pool.advance(VfxPool.SCORCH_SECONDS * 0.5)
	_check(_pool.scorch_count() == marks + 1, "the scorch is still there after %.1f s" % (VfxPool.SCORCH_SECONDS * 0.5))
	for i: int in 30:
		_pool.advance(0.5)
	_check(_pool.scorch_count() == 0, "and is gone after %.0f s, like the original" % VfxPool.SCORCH_SECONDS)
	EventBus.publish_explosion(Vector3(4, 2, 0), 2.9)
	var tnt: Dictionary = _pool._active[0]
	_check(bool(tnt["tnt"]) and float(tnt["scl"]) >= VfxPool.SCL_MIN * 3.0 - 0.001,
		"a TNT-sized blast runs the light 3× longer (scl %.2f) and 1.4× wider" % float(tnt["scl"]))
	_drain()


func _merge_and_flood() -> void:
	_pool.clear()
	for i: int in 5:
		EventBus.publish_explosion(Vector3(0.1 * i, 2, 0), 2.0)
	_check(_pool.active_count(VfxPool.Kind.EXPLOSION) == 1, "5 blasts on one spot in one frame merge into 1 effect")
	var nodes: int = get_tree().get_node_count()
	var ok: bool = true
	for i: int in 100:
		EventBus.publish_explosion(Vector3((i % 10) * 2.0 - 9.0, 2, floorf(i / 10.0) * 2.0 - 9.0), 2.0)
		ok = ok and _pool.active_particles() <= _pool.max_particles
	_check(ok and _pool.active_count(VfxPool.Kind.EXPLOSION) <= 10 and get_tree().get_node_count() == nodes,
		"100 blasts in one frame: ≤ 10 effects (oldest reused), no new nodes, ≤ 400 particles")
	_drain()
	_check(_pool.active_count(VfxPool.Kind.EXPLOSION) == 0 and _pool.idle_count(VfxPool.Kind.EXPLOSION) == 10, "all back in the pool")


func _player(at: Vector3) -> SpazBody:
	var player := PLAYER.instantiate() as SpazBody
	_arena.add_child(player)
	player.global_position = at
	return player


func _flash_of(body: SpazVisual) -> float:
	return (body.material_override as ShaderMaterial).get_shader_parameter(&"flash") as float


func _hits() -> void:
	_pool.clear()
	var victim := _player(Vector3(0, 2.4, 0))
	await _frames(2)
	# The body is drawn by SpazVisual, whose shader flashes; anything else worn on Visuals gets the overlay.
	var body := victim.get_node("Visuals/BodyMesh") as SpazVisual
	var hat := MeshInstance3D.new()
	hat.mesh = BoxMesh.new()
	victim.get_node("Visuals").add_child(hat)
	var fist := MeshInstance3D.new()
	fist.mesh = BoxMesh.new()
	victim.get_node("Visuals/PunchFist").add_child(fist)
	var marked := StandardMaterial3D.new()
	fist.material_overlay = marked
	EventBus.entity_damaged.emit(victim, 20.0, 0.0, null, &"punch")
	_check(_flash_of(body) == 1.0 and hat.material_overlay == VfxPool.HIT_FLASH and fist.material_overlay == marked,
		"a hit flashes the Visuals white, keeping an overlay that was already there")
	_check(_pool.active_count(VfxPool.Kind.HIT_SPARK) == 1, "a hit spark burst plays at the victim")
	EventBus.entity_damaged.emit(victim, 20.0, 0.0, null, &"punch")
	_check(_pool.flash_count() == 1, "a second hit while flashing extends it, no double entry")
	for i: int in 6:
		_pool.advance(STEP)
	_check(_flash_of(body) == 0.0 and hat.material_overlay == null and fist.material_overlay == marked and _pool.flash_count() == 0,
		"after 0.08 s the flash is removed, the other overlay untouched")
	fist.material_overlay = null
	EventBus.entity_damaged.emit(victim, 20.0, 0.0, null, &"bomb")
	victim.free()
	_pool.advance(0.2)
	_check(_pool.flash_count() == 0, "victim freed while flashing: entry dropped, no errors")
	_drain()


func _ice() -> void:
	_pool.clear()
	var victim := _player(Vector3(2, 2.4, 0))
	await _frames(2)
	EventBus.publish_frozen(victim, 5.0)
	EventBus.publish_shattered(victim)
	_check(_pool.active_count(VfxPool.Kind.ICE) == 2, "freezing and shattering spray ice crystals")
	victim.queue_free()
	_drain()
	_check(_pool.active_count(VfxPool.Kind.ICE) == 0 and _pool.active_particles() == 0, "ice bursts return to the pool")
	await _frames(1)


func _trails() -> void:
	_pool.clear()
	var attacker := _player(Vector3(-2, 2.4, 2))
	await _frames(2)
	EventBus.publish_punch(attacker)
	var punch: Dictionary = _pool._active[0]
	var trail := punch["node"] as Trail3D
	var fist := attacker.get_node("Visuals/PunchFist") as Node3D
	_check(trail.emitting and trail.visible and trail.global_position.is_equal_approx(fist.global_position),
		"a punch puts a Trail3D on the fist")
	attacker.global_position += Vector3(0.5, 0, 0)
	_pool.advance(STEP)
	_check(trail.global_position.is_equal_approx(fist.global_position), "the trail follows the fist")
	for i: int in 6:
		_pool.advance(STEP)
	_check(not trail.emitting and _pool.active_count(VfxPool.Kind.TRAIL) == 1, "punch trail stops after 0.10 s, then fades")
	for i: int in 12:
		_pool.advance(STEP)
	_check(_pool.active_count(VfxPool.Kind.TRAIL) == 0 and not trail.visible, "faded trail returns to the pool")
	var bomb := BOMB.instantiate() as BombBase
	bomb.position = Vector3(0, 4, 0)
	_arena.add_child(bomb)
	await _frames(1)
	bomb.launch(Vector3(1, 0, 0), 10.0)
	EventBus.publish_throw(attacker, bomb, bomb.linear_velocity)
	var thrown: Dictionary = _pool._active[0]
	var bomb_trail := thrown["node"] as Trail3D
	_check(bomb_trail.emitting, "a thrown bomb gets a trail")
	_pool.advance(STEP)
	bomb.linear_velocity = Vector3.ZERO
	_pool.advance(STEP)
	_check(not bomb_trail.emitting, "the bomb stopping (contact) ends its trail early")
	_drain()
	bomb.launch(Vector3(1, 0, 0), 10.0)
	EventBus.publish_throw(attacker, bomb, bomb.linear_velocity)
	var last := (_pool._active[0] as Dictionary)["node"] as Trail3D
	bomb.free()
	_pool.advance(STEP)
	_check(is_instance_valid(last) and not last.emitting, "the bomb freed mid-trail: trail stops, pooled node survives")
	EventBus.publish_throw(attacker, attacker, Vector3.ONE)
	_check(_pool.active_count(VfxPool.Kind.TRAIL) == 1, "thrown characters get no bomb trail")
	_drain()
	attacker.queue_free()
	await _frames(1)


func _budget() -> void:
	_pool.clear()
	_pool.max_particles = 30
	for i: int in 6:
		EventBus.publish_explosion(Vector3(i * 3.0 - 8.0, 2, 0), 2.0)
	var ok: bool = true
	for i: int in 30:
		_pool.advance(STEP)
		ok = ok and _pool.active_particles() <= 30
	var flashes: int = _pool.active_count(VfxPool.Kind.EXPLOSION)
	_check(ok and flashes == 6, "over a 30-particle budget: lights and cores all play, debris capped (≤ 30 live)")
	_drain()
	_pool.max_particles = 400
	_pool.low_quality = true
	EventBus.publish_explosion(Vector3(0, 2, 0), 2.0)
	_pool.advance(0.1)
	var entry: Dictionary = _pool._active[0]
	_check(_pool.debris().tendril_count() == 0 and _pool.debris().chunk_count() <= 25
		and not (entry["node"].get_node("Shock") as MeshInstance3D).visible and not _pool.play_ice(Vector3.ZERO),
		"low quality: the original's low setting (no tendrils, 35% chunks, no distortion), no ice")
	_pool.low_quality = false
	_pool.effects_enabled = false
	_check(not _pool.play_explosion(Vector3.ZERO, 2.0) and not _pool.attach_trail(_arena, 0.2), "effects off: nothing plays")
	_pool.effects_enabled = true
	_drain()


func _extremes() -> void:
	_pool.clear()
	var ok: bool = true
	for radius: float in [0.0, -500.0, NAN, INF]:
		ok = ok and not _pool.play_explosion(Vector3(0, 2, 0), radius)
	ok = ok and not _pool.play_explosion(Vector3(NAN, 0, 0), 2.0) and not _pool.play_explosion(Vector3(INF, 0, 0), 2.0)
	_pool.play_explosion(Vector3(0, 2, 0), 999999.0)
	var huge: Dictionary = _pool._active[0]
	ok = ok and float(huge["radius"]) <= 50.0
	_check(ok, "blast radius 0, −500, NaN, INF refused; 999999 capped at 50 m; non-finite positions refused")
	ok = not _pool.play_hit(null, 10.0)
	var victim := _player(Vector3(0, 2.4, -2))
	await _frames(1)
	for damage: float in [0.0, -1.0, NAN, INF]:
		ok = ok and not _pool.play_hit(victim, damage)
	ok = ok and not _pool.attach_trail(null, 0.2) and not _pool.play_ice(Vector3(NAN, 0, 0))
	for seconds: float in [0.0, -1.0, NAN]:
		ok = ok and not _pool.attach_trail(victim, seconds)
	_check(ok, "null targets, damage 0 / −1 / NaN / INF and trail time 0 / −1 / NaN refused")
	for dt: float in [0.0, -1.0, NAN, INF, 0.5, 1000.0]:
		_pool.advance(dt)
	_check(_pool.active_particles() >= 0 and _pool.get_child_count() == 46, "steps of 0, −1, NaN, INF, 0.5, 1000 s: safe, pool intact")
	EventBus.entity_damaged.emit(victim, 30.0, 0.0, null, &"bomb")
	victim.queue_free()
	await _frames(1)
	_pool.advance(0.2)
	_check(_pool.flash_count() == 0, "victim queue_free'd in the hit frame: no errors")
	_drain()


func _rapid() -> void:
	_pool.clear()
	var ok: bool = true
	for i: int in 30:
		EventBus.publish_explosion(Vector3(randf_range(-6, 6), 2, randf_range(-6, 6)), 2.0)
		EventBus.publish_punch(_arena.get_child(0) as Node3D)
		_pool.advance(0.05)
		ok = ok and _pool.active_particles() <= _pool.max_particles and _pool.get_child_count() == 46
	_drain()
	_check(ok and _pool.active_count(VfxPool.Kind.EXPLOSION) == 0 and _pool.active_count(VfxPool.Kind.TRAIL) == 0,
		"30 blasts and punches at 0.05 s: pool size fixed, all returned")


## The effects never touch physics: a blast pushes a body the same with or without the pool.
func _physics_untouched() -> void:
	var with_pool: Vector3 = await _blast_push()
	_pool.effects_enabled = false
	var without: Vector3 = await _blast_push()
	_pool.effects_enabled = true
	_check(with_pool.is_equal_approx(without) and with_pool.length() > 0.1,
		"blast push identical with effects on and off (%.3f m/s)" % with_pool.length())


func _blast_push() -> Vector3:
	var target := RigidBody3D.new()
	target.collision_layer = 1 << 4
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = 0.3
	shape.shape = sphere
	target.add_child(shape)
	target.gravity_scale = 0.0
	_arena.add_child(target)
	target.global_position = Vector3(1.0, 6.0, 0.0)
	var bomb := BOMB.instantiate() as BombBase
	_arena.add_child(bomb)
	bomb.global_position = Vector3(0.0, 6.0, 0.0)
	bomb.freeze = true
	await _frames(2)
	bomb.request_explosion()
	await _frames(2)
	var push: Vector3 = target.linear_velocity
	target.queue_free()
	await _frames(1)
	_drain()
	return push


func _cycles() -> void:
	_pool.clear()
	await _frames(2)
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var listeners: int = EventBus.explosion_occurred.get_connections().size()
	_pool.queue_free()
	await _frames(1)
	var removed: bool = not Performance.has_custom_monitor(VfxPool.PARTICLE_MONITOR)
	for i: int in 50:
		var pool := _new_pool()
		EventBus.publish_explosion(Vector3(i % 5, 2, 0), 2.0)
		pool.advance(0.1)
		pool.queue_free()
		await _frames(1)
	await _frames(2)
	_pool = _new_pool()
	await _frames(1)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - before
	var growth: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - nodes
	_check(removed and orphans == 0 and growth == 0 and EventBus.explosion_occurred.get_connections().size() == listeners,
		"50 pool create/free cycles: orphan growth %d, node growth %d, monitor and listeners cleaned" % [orphans, growth])


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if ok:
		print("T-603 PASS: %s" % label)
	else:
		_failures += 1
		print("T-603 FAIL: %s" % label)
