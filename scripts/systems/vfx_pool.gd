class_name VfxPool
extends Node3D
## Pooled cartoon effects driven by EventBus (T-603, DESIGN_ACTIVE §5.4). Nothing is created or
## freed during play: every effect comes from a fixed pool built in _ready, and when a pool runs
## dry the oldest effect of that kind is reused.
## - explosion_occurred: a white-hot core and an orange point light on the original light curves
##   (peak at scl × 0.05 s, gone by scl × 2 s, scl 0.6–0.9, ×3 for TNT), a churning fireball that
##   rises and cools, a heat-wave ring (the original 'distortion'), a swelling smoke shell for 1.0 s
##   (the original explosion node's lifetime), then 0.05 s in sparks, rock chunks and a rising smoke
##   plume (the original shrapnel and smoke tendrils), and a scorch mark on the ground that stays
##   3 s and fades by 13 s (the original scorch). Blasts within merge_distance in one frame merge.
## - entity_damaged: white overlay on the victim's Visuals meshes only, plus a small spark burst.
## - entity_frozen / entity_shattered: ice crystal spray.
## - punch_thrown: a Trail3D on the fist for 0.10 s. body_thrown: a Trail3D on a thrown bomb for
##   0.20 s, stopped early when it slows down (contact) or is freed. Trails follow their target
##   from here, so freeing the target never frees a pooled node.
## Live particles stay under max_particles (400, REVIEW_POLICY §3): over budget, smoke, sparks and
## ice are dropped first and the flash, hit flash and trails are kept. The live count is published
## as the perf_audit/active_particles monitor.

const EXPLOSION_SCENE: PackedScene = preload("res://scenes/vfx/explosion.tscn")
const HIT_SPARK_SCENE: PackedScene = preload("res://scenes/vfx/hit_spark.tscn")
const ICE_SCENE: PackedScene = preload("res://scenes/vfx/ice_burst.tscn")
const TRAIL_SCENE: PackedScene = preload("res://scenes/vfx/trail.tscn")
const HIT_FLASH: Material = preload("res://scenes/vfx/hit_flash.tres")
const PARTICLE_MONITOR: StringName = &"perf_audit/active_particles"
const MAX_STEP: float = 0.5
const MIN_TIME_SCALE: float = 0.01
## Original Blast light (bomb.py): [time × scl, value] keys. Intensity in original units; radius
## as a share of the blast radius.
const LIGHT_INTENSITY: Array[Vector2] = [Vector2(0.0, 2.0), Vector2(0.02, 0.1), Vector2(0.025, 0.2),
	Vector2(0.05, 17.0), Vector2(0.06, 5.0), Vector2(0.08, 4.0), Vector2(0.2, 0.6), Vector2(2.0, 0.0)]
const LIGHT_RADIUS: Array[Vector2] = [Vector2(0.0, 0.2), Vector2(0.05, 0.55), Vector2(0.1, 0.3),
	Vector2(0.3, 0.15), Vector2(1.0, 0.05)]
const PEAK_INTENSITY: float = 17.0
const SCL_MIN: float = 0.6
const SCL_MAX: float = 0.9
const TNT_SCL: float = 3.0
const TNT_LIGHT: float = 1.4
const SPARK_DELAY: float = 0.05
const ICE_COLOR := Color(0.6, 0.6, 1.0)
const FIRE_COLOR := Color(1.0, 0.3, 0.1)
## The fireball: reaches full size in about FIRE_GROW_S, burns out by FIRE_SECONDS.
const FIRE_GROW_S: float = 0.035
const FIRE_SECONDS: float = 0.75
const FIRE_SIZE: float = 0.62
const FIRE_RISE: float = 0.9
const SHOCK_SECONDS: float = 0.22
const SHOCK_SIZE: float = 1.5
## Original scorch: half the blast radius (×1.15 for TNT), full until 3 s, gone at 13 s.
const SCORCH_HOLD_S: float = 3.0
const SCORCH_SECONDS: float = 13.0
const SCORCH_REACH: float = 2.5
const EMITTERS: Array[NodePath] = [^"Sparks", ^"Debris", ^"Plume"]

enum Kind { EXPLOSION, HIT_SPARK, ICE, TRAIL }

@export var effects_enabled: bool = true
## Quality fallback: never show smoke, sparks or ice (flash, hit flash and trails stay).
@export var low_quality: bool = false
@export_range(0, 4000) var max_particles: int = 400
@export_range(1, 64) var explosion_pool: int = 10
@export_range(1, 64) var spark_pool: int = 12
@export_range(1, 64) var ice_pool: int = 6
@export_range(1, 64) var trail_pool: int = 12
@export_range(0.0, 10.0) var merge_distance: float = 0.75
## Blasts at least this wide get the TNT light (original TNT radius 2.9 m).
@export_range(0.0, 100.0) var tnt_radius: float = 2.75
@export_range(0.0, 10.0) var smoke_seconds: float = 1.0
## Smoke grows to this share of the blast radius.
@export_range(0.0, 4.0) var smoke_scale: float = 1.0
@export_range(0.0, 1.0) var smoke_alpha: float = 0.55
@export_range(0.0, 1.0) var flash_seconds: float = 0.08
## Point-light energy at the brightest moment of a blast.
@export_range(0.0, 100.0) var light_energy: float = 9.0
@export_range(0, 64) var scorch_pool: int = 12
@export_range(0.0, 2.0) var bomb_trail_seconds: float = 0.20
@export_range(0.0, 2.0) var punch_trail_seconds: float = 0.10
## A trailed bomb below this speed (m/s) has stopped or hit something.
@export_range(0.0, 50.0) var stop_speed: float = 2.0
## A trailed bomb that lost this share of its launch speed has hit something.
@export_range(0.0, 1.0) var contact_drop: float = 0.5
@export var rng_seed: int = 0

var _idle: Dictionary[int, Array] = {}
var _active: Array[Dictionary] = []
var _flashes: Dictionary[int, Dictionary] = {}
var _frame: int = -1
var _frame_blasts: Array[Dictionary] = []
var _owns_monitor: bool = false
var _rng := RandomNumberGenerator.new()
var _scorches: Node3D
var _scorch_next: int = 0
static var _scorch_texture: Texture2D


func _ready() -> void:
	_rng.seed = rng_seed
	for kind: int in Kind.values():
		_idle[kind] = []
		for i: int in _pool_size(kind):
			var node := _instantiate(kind)
			add_child(node)
			_park(node)
			_idle[kind].append(node)
	_scorches = Node3D.new()
	_scorches.name = "Scorches"
	add_child(_scorches)
	for i: int in scorch_pool:
		var decal := Decal.new()
		decal.texture_albedo = _scorch_image()
		decal.visible = false
		decal.upper_fade = 0.2
		decal.lower_fade = 0.2
		decal.set_meta(&"age", SCORCH_SECONDS)
		_scorches.add_child(decal)


func _enter_tree() -> void:
	_connect(EventBus.explosion_occurred, _on_explosion)
	_connect(EventBus.entity_damaged, _on_damaged)
	_connect(EventBus.entity_frozen, _on_frozen)
	_connect(EventBus.entity_shattered, _on_shattered)
	_connect(EventBus.punch_thrown, _on_punch)
	_connect(EventBus.body_thrown, _on_thrown)
	if not Performance.has_custom_monitor(PARTICLE_MONITOR):
		Performance.add_custom_monitor(PARTICLE_MONITOR, active_particles)
		_owns_monitor = true


func _exit_tree() -> void:
	clear()
	for pair: Array in [[EventBus.explosion_occurred, _on_explosion], [EventBus.entity_damaged, _on_damaged],
			[EventBus.entity_frozen, _on_frozen], [EventBus.entity_shattered, _on_shattered],
			[EventBus.punch_thrown, _on_punch], [EventBus.body_thrown, _on_thrown]]:
		var event: Signal = pair[0]
		if event.is_connected(pair[1]):
			event.disconnect(pair[1])
	if _owns_monitor and Performance.has_custom_monitor(PARTICLE_MONITOR):
		Performance.remove_custom_monitor(PARTICLE_MONITOR)
	_owns_monitor = false


## Stops every effect and puts it back in its pool, and removes all hit flashes.
func clear() -> void:
	for entry: Dictionary in _active.duplicate():
		_release(entry)
	_active.clear()
	for id: int in _flashes.keys():
		_end_flash(id)
	_frame_blasts.clear()
	if _scorches != null:
		for decal: Node in _scorches.get_children():
			(decal as Decal).visible = false
			decal.set_meta(&"age", SCORCH_SECONDS)


## Scorch marks on the ground now.
func scorch_count() -> int:
	var count: int = 0
	if _scorches != null:
		for decal: Node in _scorches.get_children():
			count += 1 if (decal as Decal).visible else 0
	return count


## Particles alive now (the perf_audit/active_particles monitor).
func active_particles() -> int:
	var total: int = 0
	for entry: Dictionary in _active:
		total += int(entry.get("particles", 0))
	return total


func active_count(kind: Kind) -> int:
	var count: int = 0
	for entry: Dictionary in _active:
		if int(entry["kind"]) == kind:
			count += 1
	return count


func idle_count(kind: Kind) -> int:
	return (_idle.get(kind, []) as Array).size()


func flash_count() -> int:
	return _flashes.size()


## Pooled nodes of every kind, active or idle (constant after _ready).
func pooled_total() -> int:
	var total: int = 0
	for kind: int in Kind.values():
		total += _pool_size(kind)
	return total


## Flash intensity (original units) and radius share at `t` seconds into a blast of scale `scl`.
static func light_at(t: float, scl: float) -> Vector2:
	if not is_finite(t) or not is_finite(scl) or scl <= 0.0:
		return Vector2.ZERO
	return Vector2(_curve(LIGHT_INTENSITY, t / scl), _curve(LIGHT_RADIUS, t / scl))


func play_explosion(at: Vector3, radius: float, ice: bool = false) -> bool:
	if not effects_enabled or not at.is_finite() or not is_finite(radius) or radius <= 0.0:
		return false
	radius = minf(radius, 50.0)
	_new_frame()
	for blast: Dictionary in _frame_blasts:
		if (blast["at"] as Vector3).distance_to(at) <= merge_distance:
			var merged: Dictionary = blast["entry"]
			if _active.has(merged) and radius > float(merged["radius"]):
				merged["radius"] = radius
			return false
	var tnt: bool = radius >= tnt_radius
	var scl: float = _rng.randf_range(SCL_MIN, SCL_MAX) * (TNT_SCL if tnt else 1.0)
	var node := _take(Kind.EXPLOSION) as Node3D
	var extras: bool = not low_quality and active_particles() + _emitted(node) <= max_particles
	var emit_life: float = 0.0
	for path: NodePath in EMITTERS:
		emit_life = maxf(emit_life, (node.get_node(path) as GPUParticles3D).lifetime)
	var entry: Dictionary = {"kind": Kind.EXPLOSION, "node": node, "age": 0.0, "radius": radius,
		"scl": scl, "tnt": tnt, "extras": extras, "sparked": false, "particles": 0, "emit_life": emit_life,
		"life": maxf(maxf(scl * LIGHT_INTENSITY[-1].x, FIRE_SECONDS), maxf(smoke_seconds, SPARK_DELAY + emit_life) if extras else 0.0)}
	node.global_position = at
	var seed: float = _rng.randf_range(0.0, 100.0)
	for path: NodePath in [^"Flash", ^"Fire", ^"Smoke"]:
		var mesh := node.get_node(path) as GeometryInstance3D
		mesh.set_instance_shader_parameter(&"seed", seed)
		if path != ^"Smoke":
			mesh.set_instance_shader_parameter(&"ice", 1.0 if ice else 0.0)
	var light := node.get_node(^"Light") as OmniLight3D
	light.light_color = ICE_COLOR if ice else FIRE_COLOR.lerp(Color.WHITE, 0.15)
	# Plume and debris spread with the blast (their scene is built for a 2 m blast).
	var spread: float = clampf(radius / 2.0, 0.5, 3.0)
	for path: NodePath in [^"Plume", ^"Debris"]:
		(node.get_node(path) as Node3D).scale = Vector3.ONE * spread
	(node.get_node(^"Debris") as GPUParticles3D).set_meta(&"skip", ice)
	(node.get_node(^"Smoke") as MeshInstance3D).visible = extras
	(node.get_node(^"Shock") as MeshInstance3D).visible = extras
	node.visible = true
	_scorch(at, radius * (1.15 if tnt else 1.0), ice)
	_active.append(entry)
	_frame_blasts.append({"at": at, "entry": entry})
	_update_explosion(entry)
	return true


## Hit flash on the entity's Visuals meshes and a spark burst at it.
func play_hit(entity: Node3D, damage: float) -> bool:
	if not effects_enabled or not _usable(entity) or not is_finite(damage) or damage <= 0.0:
		return false
	_flash(entity)
	if low_quality:
		return true
	var node := _take_budgeted(Kind.HIT_SPARK)
	if node == null:
		return true
	var at: Vector3 = entity.global_position + Vector3(0.0, 0.3, 0.0)
	_burst(node, Kind.HIT_SPARK, at if at.is_finite() else Vector3.ZERO)
	return true


func play_ice(at: Vector3) -> bool:
	if not effects_enabled or low_quality or not at.is_finite():
		return false
	var node := _take_budgeted(Kind.ICE)
	if node == null:
		return false
	_burst(node, Kind.ICE, at)
	return true


## A Trail3D following `target` for `seconds`. `stop_when_slow` ends it early for bombs.
func attach_trail(target: Node3D, seconds: float, stop_when_slow: bool = false) -> bool:
	if not effects_enabled or not _usable(target) or not is_finite(seconds) or seconds <= 0.0:
		return false
	var trail := _take(Kind.TRAIL) as Trail3D
	trail.clear()
	trail.global_position = target.global_position
	trail.visible = true
	trail.emitting = true
	var body := target as RigidBody3D
	var speed: float = body.linear_velocity.length() if body != null else 0.0
	_active.append({"kind": Kind.TRAIL, "node": trail, "age": 0.0, "emit": minf(seconds, 2.0),
		"life": minf(seconds, 2.0) + trail.lifetime, "target": weakref(target),
		"slow": stop_when_slow and body != null, "speed": speed if is_finite(speed) else 0.0, "particles": 0})
	return true


func _process(delta: float) -> void:
	var dt: float = delta if is_finite(delta) else 0.0
	advance(clampf(dt, 0.0, MAX_STEP))


## One step of `seconds` game time (public for tests).
func advance(seconds: float) -> void:
	var dt: float = clampf(seconds, 0.0, MAX_STEP) if is_finite(seconds) else 0.0
	for entry: Dictionary in _active.duplicate():
		if not _active.has(entry):
			continue
		var node: Node = entry["node"]
		if not is_instance_valid(node):
			_active.erase(entry)
			continue
		entry["age"] = float(entry["age"]) + dt
		match int(entry["kind"]):
			Kind.EXPLOSION:
				_update_explosion(entry)
			Kind.TRAIL:
				_update_trail(entry)
		if float(entry["age"]) >= float(entry["life"]):
			_release(entry)
		elif int(entry["kind"]) in [Kind.HIT_SPARK, Kind.ICE] and float(entry["age"]) >= (node as GPUParticles3D).lifetime:
			entry["particles"] = 0
	_age_scorches(dt)
	for id: int in _flashes.keys():
		var flash: Dictionary = _flashes[id]
		flash["left"] = float(flash["left"]) - dt
		if float(flash["left"]) <= 0.0:
			_end_flash(id)


func _update_explosion(entry: Dictionary) -> void:
	var node := entry["node"] as Node3D
	var age: float = float(entry["age"])
	var scl: float = float(entry["scl"])
	var radius: float = float(entry["radius"])
	var light: Vector2 = light_at(age, scl)
	var flash := node.get_node(^"Flash") as MeshInstance3D
	var light_radius: float = radius * (TNT_LIGHT if bool(entry["tnt"]) else 1.0)
	var size: float = maxf(light.y * light_radius, 0.01)
	var bright: float = clampf(light.x / PEAK_INTENSITY, 0.0, 1.0)
	flash.scale = Vector3.ONE * size
	flash.transparency = 1.0 - bright
	flash.visible = light.x > 0.0
	flash.set_instance_shader_parameter(&"heat", bright)
	var lamp := node.get_node(^"Light") as OmniLight3D
	lamp.light_energy = light_energy * bright
	lamp.omni_range = maxf(light_radius * (1.5 + light.y * 6.0), 0.5)
	lamp.visible = light.x > 0.0
	# The fireball swells almost at once, then drifts up, cools from white to dull red and fades.
	var fire := node.get_node(^"Fire") as MeshInstance3D
	var burn: float = clampf(age / FIRE_SECONDS, 0.0, 1.0)
	var swell: float = 1.0 - exp(-age / FIRE_GROW_S)
	fire.visible = burn < 1.0
	fire.scale = Vector3.ONE * maxf(radius * FIRE_SIZE * swell * (1.0 + 0.35 * burn), 0.01)
	fire.position = Vector3.UP * radius * FIRE_RISE * burn * burn * 0.5
	fire.transparency = smoothstep(0.45, 1.0, burn)
	fire.set_instance_shader_parameter(&"heat", pow(1.0 - burn, 1.6))
	if not bool(entry["extras"]):
		return
	var shock := node.get_node(^"Shock") as MeshInstance3D
	var wave: float = clampf(age / SHOCK_SECONDS, 0.0, 1.0)
	shock.visible = wave < 1.0
	shock.scale = Vector3.ONE * maxf(radius * SHOCK_SIZE * sqrt(wave), 0.01)
	shock.set_instance_shader_parameter(&"strength", 1.0 - wave)
	var smoke := node.get_node(^"Smoke") as MeshInstance3D
	var phase: float = clampf(age / maxf(smoke_seconds, 0.01), 0.0, 1.0)
	var grow: float = 1.0 - (1.0 - phase) * (1.0 - phase)
	smoke.scale = Vector3.ONE * maxf(radius * smoke_scale * lerpf(0.3, 1.0, grow), 0.01)
	smoke.position = Vector3.UP * radius * 0.3 * grow
	# Hidden behind the fireball at first, darkest as the fire dies, then thinning out.
	smoke.set_instance_shader_parameter(&"fade", smoke_alpha / 0.55 * smoothstep(0.0, 0.25, phase) * (1.0 - phase))
	smoke.visible = phase < 1.0
	if not bool(entry["sparked"]) and age >= SPARK_DELAY:
		entry["sparked"] = true
		if active_particles() + _emitted(node) <= max_particles:
			for path: NodePath in EMITTERS:
				var emitter := node.get_node(path) as GPUParticles3D
				if not emitter.get_meta(&"skip", false):
					emitter.restart()
			entry["particles"] = _emitted(node)
	elif bool(entry["sparked"]) and age >= SPARK_DELAY + float(entry["emit_life"]):
		entry["particles"] = 0


## Particles one blast's emitters put out.
func _emitted(blast: Node) -> int:
	var total: int = 0
	for path: NodePath in EMITTERS:
		var emitter := blast.get_node(path) as GPUParticles3D
		total += 0 if emitter.get_meta(&"skip", false) else emitter.amount
	return total


## Lays a scorch mark on the ground under the blast, reusing the oldest one when all are out.
func _scorch(at: Vector3, radius: float, ice: bool) -> void:
	if _scorches == null or _scorches.get_child_count() == 0 or not is_inside_tree():
		return
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.1, at + Vector3.DOWN * SCORCH_REACH)
	query.collide_with_areas = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or (hit["collider"] is RigidBody3D):
		return
	var decal := _scorches.get_child(_scorch_next % _scorches.get_child_count()) as Decal
	_scorch_next += 1
	var width: float = radius * 1.5
	decal.size = Vector3(width, 0.8, width)
	decal.global_position = hit["position"] as Vector3
	decal.rotation = Vector3(0.0, _rng.randf_range(0.0, TAU), 0.0)
	decal.modulate = Color(1.7, 1.9, 2.4) if ice else Color.WHITE
	decal.set_meta(&"age", 0.0)
	decal.visible = true


func _age_scorches(dt: float) -> void:
	if _scorches == null:
		return
	for node: Node in _scorches.get_children():
		var decal := node as Decal
		if not decal.visible:
			continue
		var age: float = float(decal.get_meta(&"age", SCORCH_SECONDS)) + dt
		decal.set_meta(&"age", age)
		decal.albedo_mix = 1.0 - clampf((age - SCORCH_HOLD_S) / (SCORCH_SECONDS - SCORCH_HOLD_S), 0.0, 1.0)
		decal.visible = age < SCORCH_SECONDS


## A soft, ragged charred patch (made once, shared by every scorch mark).
static func _scorch_image() -> Texture2D:
	if _scorch_texture != null:
		return _scorch_texture
	var size: int = 128
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.045
	noise.fractal_octaves = 4
	var image := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y: int in size:
		for x: int in size:
			var p := Vector2(x, y) / (size - 1.0) * 2.0 - Vector2.ONE
			var n: float = noise.get_noise_2d(x, y)
			var r: float = p.length() + n * 0.35
			var alpha: float = (1.0 - smoothstep(0.45, 1.0, r)) * (0.85 + 0.3 * n)
			var soot: float = 0.03 + 0.05 * clampf(n + 0.5, 0.0, 1.0)
			image.set_pixel(x, y, Color(soot, soot * 0.9, soot * 0.8, clampf(alpha, 0.0, 0.95)))
	_scorch_texture = ImageTexture.create_from_image(image)
	return _scorch_texture


func _update_trail(entry: Dictionary) -> void:
	var trail := entry["node"] as Trail3D
	var target: Node3D = (entry["target"] as WeakRef).get_ref() as Node3D
	var live: bool = _usable(target)
	if live:
		var spot: Vector3 = target.global_position
		if spot.is_finite():
			trail.global_position = spot
	if not trail.emitting:
		return
	var stop: bool = not live or float(entry["age"]) >= float(entry["emit"])
	if not stop and bool(entry["slow"]):
		var speed: float = (target as RigidBody3D).linear_velocity.length()
		stop = not is_finite(speed) or speed < stop_speed or speed < float(entry["speed"]) * (1.0 - contact_drop)
	if stop:
		trail.emitting = false
		entry["life"] = float(entry["age"]) + trail.lifetime


func _burst(node: Node, kind: Kind, at: Vector3) -> void:
	var particles := node as GPUParticles3D
	particles.global_position = at
	particles.visible = true
	particles.restart()
	_active.append({"kind": kind, "node": particles, "age": 0.0, "life": particles.lifetime, "particles": particles.amount})


func _flash(entity: Node3D) -> void:
	var id: int = entity.get_instance_id()
	if _flashes.has(id):
		_flashes[id]["left"] = flash_seconds
		return
	var meshes: Array = []
	var visuals: Node = entity.get_node_or_null(^"Visuals")
	if visuals == null:
		return
	for child: Node in visuals.find_children("*", "GeometryInstance3D", true, false):
		var geometry := child as GeometryInstance3D
		if geometry is SpazVisual:
			(geometry as SpazVisual).set_flash(1.0)
			meshes.append(weakref(geometry))
		elif geometry.material_overlay == null and geometry.visible:
			geometry.material_overlay = HIT_FLASH
			meshes.append(weakref(geometry))
	if not meshes.is_empty():
		_flashes[id] = {"meshes": meshes, "left": flash_seconds}


func _end_flash(id: int) -> void:
	var flash: Dictionary = _flashes.get(id, {})
	_flashes.erase(id)
	for ref: WeakRef in flash.get("meshes", []):
		var geometry := ref.get_ref() as GeometryInstance3D
		if is_instance_valid(geometry) and geometry is SpazVisual:
			(geometry as SpazVisual).set_flash(0.0)
		elif is_instance_valid(geometry) and geometry.material_overlay == HIT_FLASH:
			geometry.material_overlay = null


## A pooled node of `kind` when its particles fit the budget, else null.
func _take_budgeted(kind: Kind) -> Node:
	var cost: int = _amount(kind)
	if active_particles() + cost > max_particles:
		return null
	return _take(kind)


## An idle node of `kind`, or the oldest active one stopped and reused.
func _take(kind: Kind) -> Node:
	var idle: Array = _idle.get(kind, [])
	while not idle.is_empty():
		var node: Node = idle.pop_back()
		if is_instance_valid(node):
			return node
	for entry: Dictionary in _active:
		if int(entry["kind"]) == kind:
			_release(entry)
			break
	while not idle.is_empty():
		var node: Node = idle.pop_back()
		if is_instance_valid(node):
			return node
	var fresh := _instantiate(kind)
	add_child(fresh)
	return fresh


func _release(entry: Dictionary) -> void:
	_active.erase(entry)
	var node: Node = entry["node"]
	if not is_instance_valid(node):
		return
	_park(node)
	(_idle[int(entry["kind"])] as Array).append(node)


func _park(node: Node) -> void:
	var spatial := node as Node3D
	spatial.visible = false
	if node is GPUParticles3D:
		(node as GPUParticles3D).emitting = false
	elif node is Trail3D:
		(node as Trail3D).emitting = false
		(node as Trail3D).clear()
	else:
		for path: NodePath in EMITTERS:
			var emitter := node.get_node_or_null(path) as GPUParticles3D
			if emitter != null:
				emitter.emitting = false


func _amount(kind: Kind) -> int:
	match kind:
		Kind.HIT_SPARK, Kind.ICE:
			var idle: Array = _idle.get(kind, [])
			for node: Node in idle:
				if node is GPUParticles3D:
					return (node as GPUParticles3D).amount
			return 20
	return 0


func _pool_size(kind: int) -> int:
	match kind:
		Kind.EXPLOSION:
			return explosion_pool
		Kind.HIT_SPARK:
			return spark_pool
		Kind.ICE:
			return ice_pool
	return trail_pool


func _instantiate(kind: int) -> Node:
	match kind:
		Kind.EXPLOSION:
			return EXPLOSION_SCENE.instantiate()
		Kind.HIT_SPARK:
			return HIT_SPARK_SCENE.instantiate()
		Kind.ICE:
			return ICE_SCENE.instantiate()
	return TRAIL_SCENE.instantiate()


func _new_frame() -> void:
	var frame: int = Engine.get_process_frames()
	if frame != _frame:
		_frame = frame
		_frame_blasts.clear()


static func _curve(keys: Array[Vector2], t: float) -> float:
	if t <= keys[0].x:
		return keys[0].y
	for i: int in range(1, keys.size()):
		if t <= keys[i].x:
			var a: Vector2 = keys[i - 1]
			var b: Vector2 = keys[i]
			return lerpf(a.y, b.y, (t - a.x) / maxf(b.x - a.x, 0.000001))
	return keys[-1].y


func _on_explosion(at: Vector3, radius: float) -> void:
	play_explosion(at, radius)


func _on_damaged(entity: Node3D, damage: float, _stun: float, _source: Node3D, _weapon: StringName) -> void:
	play_hit(entity, damage)


func _on_frozen(entity: Node3D, _seconds: float) -> void:
	if _usable(entity):
		play_ice(entity.global_position)


func _on_shattered(entity: Node3D) -> void:
	if is_instance_valid(entity) and entity is Node3D:
		play_ice(entity.global_position)


func _on_punch(attacker: Node3D) -> void:
	var fist: Node3D = attacker.get_node_or_null(^"Visuals/PunchFist") as Node3D if _usable(attacker) else null
	attach_trail(fist if _usable(fist) else attacker, punch_trail_seconds)


func _on_thrown(_thrower: Node3D, body: Node3D, _velocity: Vector3) -> void:
	if body is BombBase:
		attach_trail(body, bomb_trail_seconds, true)


func _connect(event: Signal, handler: Callable) -> void:
	if not event.is_connected(handler):
		event.connect(handler)


static func _usable(node: Node) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()
