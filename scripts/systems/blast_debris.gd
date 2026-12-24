class_name BlastDebris
extends Node3D
## The original blast's background dynamics (ballistica bg_dynamics_world_server.cc, bomb.py Blast),
## rebuilt with our own looks: smoke tendrils that shoot out of the blast and hang in the air, rock
## chunks that fly and bounce, sparks that fly, burn out and sometimes trail thin smoke, and sparks
## that stick to the ground around the blast ('stickers'). Counts, speeds, sizes, lifespans and the
## quality caps are the original's; the textures are ours. Nothing is created during play: tendrils
## draw into one ImmediateMesh per kind, chunks into fixed MultiMeshes.
## Times in the original are per 8 ms step; the simulation runs on that step.

const STEP: float = 0.008
const GRAVITY: float = 20.0
const WORLD_MASK: int = 1
## The original's caps at high quality (×0.75 / ×0.6 of the raw 200 / 20 / 14) and at low.
const CHUNK_MAX: int = 150
const CHUNK_MAX_LOW: int = 100
const THICK_MAX: int = 12
const THIN_MAX: int = 8
const SPAN: float = 0.5
const BOUNCE: float = 0.4
const BOUNCE_VEL: float = 0.1
const FRICTION: float = 0.5
const REST_SPEED: float = 0.6
## The blast light lights tendrils within 9 × its radius (the original UpdateGlow).
const GLOW_REACH: float = 9.0
## Original light units to our tendril glow (the shader multiplies glow by 7).
const GLOW_GAIN: float = 0.035
## Smoke stays this far above the floor under its blast (the original sinks a little, and its
## smoke would otherwise slide into the ground).
const FLOOR_CLEARANCE: float = 0.15
const TENDRIL_SHADER: Shader = preload("res://assets/materials/vfx/blast_tendril.gdshader")

enum Chunk { ROCK, SPARK, ICE }
enum Smoke { THICK, THIN, ICE }

## Low quality: 35% of everything, no tendrils, fewer chunks (the original's kLow).
@export var low_quality: bool = false
## Spark smoke trails are only added while fewer than this many tendrils and chunks are alive.
var budget: int = 400

## Blast lights for the tendrils' glow: [{"at": Vector3, "radius": float, "color": Color,
## "intensity": float (original units)}], set by VfxPool every step.
var lights: Array[Dictionary] = []
var _tendrils: Array[Dictionary] = []
var _chunks: Array[Dictionary] = []
var _pending: Array[Dictionary] = []
var _clock: float = 0.0
var _left: float = 0.0
var _rng := RandomNumberGenerator.new()
var _smoke: MeshInstance3D
var _ice_smoke: MeshInstance3D
var _rocks: MultiMeshInstance3D
var _sparks: MultiMeshInstance3D
var _ice: MultiMeshInstance3D


func _init() -> void:
	name = &"BlastDebris"


func _ready() -> void:
	_smoke = _ribbons(Color(1, 1, 1))
	_ice_smoke = _ribbons(Color(0.45, 0.8, 1.35))
	var rock := StandardMaterial3D.new()
	rock.albedo_color = Color(0.22, 0.19, 0.17)
	rock.roughness = 1.0
	_rocks = _chunk_mesh(rock, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	var spark := StandardMaterial3D.new()
	spark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark.albedo_color = Color(3.2, 1.6, 0.6)
	_sparks = _chunk_mesh(spark, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var ice := ShaderMaterial.new()
	ice.shader = IceBlast.CRYSTAL
	_ice = _chunk_mesh(ice, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	_ice.multimesh.mesh = IceBlast.crystal_mesh(ice)


func _ribbons(tint: Color) -> MeshInstance3D:
	var mat := ShaderMaterial.new()
	mat.shader = TENDRIL_SHADER
	mat.set_shader_parameter(&"tint", Vector3(tint.r, tint.g, tint.b))
	mat.render_priority = 1
	var node := MeshInstance3D.new()
	node.mesh = ImmediateMesh.new()
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-500, -500, -500), Vector3(1000, 1000, 1000))
	add_child(node)
	return node


func _chunk_mesh(material: Material, shadows: GeometryInstance3D.ShadowCastingSetting) -> MultiMeshInstance3D:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	box.material = material
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = box
	multi.instance_count = CHUNK_MAX
	multi.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.cast_shadow = shadows
	node.custom_aabb = AABB(Vector3(-500, -500, -500), Vector3(1000, 1000, 1000))
	add_child(node)
	return node


## Tendrils and chunks alive now, plus those planned for the next few hundredths of a second.
func active() -> int:
	var total: int = _tendrils.size() + _chunks.size()
	for step: Dictionary in _pending:
		total += int(step["count"])
	return total


func tendril_count() -> int:
	return _tendrils.size()


func chunk_count(kind: int = -1) -> int:
	if kind < 0:
		return _chunks.size()
	var count: int = 0
	for c: Dictionary in _chunks:
		count += 1 if int(c["kind"]) == kind else 0
	return count


func clear() -> void:
	_tendrils.clear()
	_chunks.clear()
	_pending.clear()
	lights.clear()
	_draw()


## The original Blast's smoke and shrapnel for a blast at `at`. `room` caps how many tendrils and
## chunks may be added (the particle budget). Returns how many were planned.
func emit(at: Vector3, tnt: bool, ice: bool, room: int) -> int:
	if not at.is_finite() or room <= 0:
		return 0
	var planned: int = 0
	var plan: Array[Dictionary] = []
	if not ice:
		plan.append({"t": 0.0, "kind": "tendrils", "smoke": Smoke.THIN, "count": int(1.0 + _rng.randf() * 4.0)})
	plan.append({"t": 0.0, "kind": "tendrils", "smoke": Smoke.ICE if ice else Smoke.THICK, "count": int((2.0 if ice else 4.0) + _rng.randf() * (2.0 if ice else 4.0))})
	if ice:
		# Splinters fly off and bounce, a few stick around the middle (T-728).
		plan.append({"t": 0.02, "kind": "chunks", "chunk": Chunk.ICE, "count": int(10.0 + _rng.randf() * 5.0), "scale": 0.7, "spread": 0.6})
		plan.append({"t": 0.05, "kind": "stickers", "chunk": Chunk.ICE, "count": 8, "scale": 0.45, "spread": 2.0})
	else:
		if not tnt:
			plan.append({"t": 0.05, "kind": "chunks", "chunk": Chunk.ROCK, "count": int(4.0 + _rng.randf() * 8.0), "scale": 1.0, "spread": 1.0})
			plan.append({"t": 0.05, "kind": "chunks", "chunk": Chunk.ROCK, "count": int(4.0 + _rng.randf() * 8.0), "scale": 0.5, "spread": 1.0})
		plan.append({"t": 0.05, "kind": "stickers", "chunk": Chunk.SPARK, "count": 30, "scale": 1.0 if tnt else 0.7, "spread": 1.0})
		plan.append({"t": 0.05, "kind": "chunks", "chunk": Chunk.SPARK, "count": int(18.0 + _rng.randf() * 20.0), "scale": 1.0 if tnt else 0.8, "spread": 1.5})
		if tnt:
			# TNT's splintery chunks (ours are rock-coloured).
			plan.append({"t": 0.06, "kind": "chunks", "chunk": Chunk.ROCK, "count": int(20.0 + _rng.randf() * 25.0), "scale": 0.8, "spread": 1.0, "splinter": true})
		if tnt or _rng.randf() < 0.1:
			plan.append({"t": 0.07, "kind": "chunks", "chunk": Chunk.SPARK, "count": int(10.0 + _rng.randf() * 20.0), "scale": 0.8, "spread": 1.5})
	for step: Dictionary in plan:
		var count: int = _scaled(step, mini(int(step["count"]), room - planned))
		if count <= 0:
			continue
		step["count"] = count
		step["at"] = at
		step["due"] = _clock + float(step["t"])
		planned += count
		_pending.append(step)
	_release_due()
	return planned


## One step of `seconds` game time (VfxPool drives it; public for tests).
func advance(seconds: float) -> void:
	if not is_finite(seconds) or seconds <= 0.0:
		return
	_left += seconds
	var steps: int = 0
	while _left >= STEP and steps < 64:
		_left -= STEP
		steps += 1
		_clock += STEP
		_release_due()
		_step_chunks()
		_step_tendrils()
	_draw()


# --- emission ------------------------------------------------------------------------------------

## The original's count scaling: quality first, then the soft caps.
func _scaled(step: Dictionary, count: int) -> int:
	count = int(count * (0.35 if low_quality else 0.8))
	if str(step["kind"]) == "tendrils":
		var thin: bool = int(step["smoke"]) == Smoke.THIN
		var limit: int = 0 if low_quality else (THIN_MAX if thin else THICK_MAX)
		var have: int = 0
		for t: Dictionary in _tendrils:
			have += 1 if bool(t["thin"]) == thin else 0
		var soft: int = limit / 3
		if have >= limit:
			return 0
		if have > soft:
			count = int(count * (1.0 - float(have - soft) / float(limit - soft)))
		return count
	var cap: int = CHUNK_MAX_LOW if low_quality else CHUNK_MAX
	if _chunks.size() >= cap:
		return 0
	if _chunks.size() > 50:
		count = int(count * (1.0 - float(_chunks.size() - 50) / float(cap - 50)))
	return mini(count, cap - _chunks.size())


func _release_due() -> void:
	for step: Dictionary in _pending.duplicate():
		if float(step["due"]) > _clock + 0.0001:
			continue
		_pending.erase(step)
		match str(step["kind"]):
			"tendrils":
				_emit_tendrils(step)
			"chunks":
				_emit_chunks(step)
			"stickers":
				_emit_stickers(step)


func _sphrand(scale: float = 1.0) -> Vector3:
	while true:
		var v := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1))
		if v.length_squared() <= 1.0:
			return v * scale
	return Vector3.ZERO


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	if not is_inside_tree():
		return {}
	var query := PhysicsRayQueryParameters3D.create(from, to, WORLD_MASK)
	query.collide_with_areas = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and hit["collider"] is RigidBody3D:
		return {}
	return hit


## The original's push away from a nearby surface: a ray mostly downward; closer is stronger.
func _surface_bias(at: Vector3) -> Vector3:
	var dir := Vector3(0.0, -_rng.randf() * 10.0, 0.0)
	if dir.length_squared() < 0.0001:
		return Vector3.ZERO
	var hit: Dictionary = _ray(at, at + dir.normalized() * 2.0)
	if hit.is_empty():
		return Vector3.ZERO
	var length: float = ((hit["position"] as Vector3) - at).length()
	var closeness: float = 1.0 - clampf((length - 0.2) / 1.8, 0.0, 1.0)
	return (hit["normal"] as Vector3) * _rng.randf() * 6.0 * closeness


## Height of the floor under `at` (−INF when there is none within 4 m).
func _floor_under(at: Vector3) -> float:
	var hit: Dictionary = _ray(at + Vector3.UP * 0.5, at + Vector3.DOWN * 4.0)
	return (hit["position"] as Vector3).y if not hit.is_empty() else -INF


func _camera_at(at: Vector3) -> Vector3:
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	return camera.global_position if camera != null else at + Vector3(0.0, 8.0, 10.0)


func _emit_tendrils(step: Dictionary) -> void:
	var at: Vector3 = step["at"]
	var bias: Vector3 = _surface_bias(at)
	var cam: Vector3 = _camera_at(at)
	var smoke: int = int(step["smoke"])
	var ground: float = _floor_under(at)
	for i: int in int(step["count"]):
		var dir: Vector3 = (_sphrand() + bias * 0.5).normalized()
		var hit: Dictionary = _ray(at + Vector3.UP * 0.3, at + Vector3.UP * 0.3 + dir * 1.5)
		var pos: Vector3
		var vel: Vector3
		if not hit.is_empty():
			pos = hit["position"]
			vel = dir.bounce(hit["normal"] as Vector3)
			vel.y += _rng.randf()
		else:
			pos = at + bias * _rng.randf() * -0.3
			vel = dir
		var to_cam: Vector3 = (cam - pos).normalized()
		vel -= 0.8 * to_cam * vel.dot(to_cam)
		pos += to_cam * 0.8
		vel = vel.normalized() * (10.0 + _rng.randf() * 30.0)
		var t := _new_tendril(smoke)
		t["floor"] = ground
		t["p"] = pos
		t["prev"] = pos
		t["v"] = vel
		t["flip"] = vel.x > 0.0
		_tendrils.append(t)


func _new_tendril(smoke: int) -> Dictionary:
	var t: Dictionary = {"thin": smoke == Smoke.THIN, "ice": smoke == Smoke.ICE, "emitting": true,
		"emit": 0.8 + 0.4 * _rng.randf(), "radius": 0.1 + _rng.randf() * 0.1, "tex": _rng.randf(),
		"erode": 0.1, "spread": 4.0, "side": 1.0, "point_rand": 1.0, "slice_rand": 1.0, "tex_rate": 1.0,
		"falloff": 1.0, "b_max": 0.9, "b_min": 0.3, "b_rand": 0.5, "fade_scale": 1.0, "glow": 1.0,
		"wind": 0.4 + _rng.randf() * 1.6, "flip": false, "updated": false, "slices": [], "cur": [],
		"p": Vector3.ZERO, "prev": Vector3.ZERO, "v": Vector3.ZERO, "chunk": null, "floor": -INF}
	if smoke == Smoke.THIN:
		t["radius"] = float(t["radius"]) * 0.2
		t["side"] = 0.3
		t["point_rand"] = 0.3
		t["tex_rate"] = 1.0 + _rng.randf() * 2.0
		t["falloff"] = 0.45 + _rng.randf() * 0.2
		t["b_max"] = 0.82
		t["b_min"] = 0.8
		t["b_rand"] = 0.1
		t["fade_scale"] = 0.1 + _rng.randf() * 0.2
		t["glow"] = 0.15
	else:
		t["radius"] = float(t["radius"]) * (0.7 + _rng.randf() * 0.2)
		t["side"] = 0.2 + 4.0 * _rng.randf()
		t["falloff"] = 0.9 + _rng.randf() * 0.6
	return t


func _emit_chunks(step: Dictionary) -> void:
	var at: Vector3 = step["at"]
	var bias: Vector3 = _surface_bias(at)
	var kind: int = int(step["chunk"])
	var splinter: bool = bool(step.get("splinter", false))
	var ground: float = _floor_under(at)
	if splinter:
		bias *= 0.3
	for i: int in int(step["count"]):
		var c := _new_chunk(kind, float(step["scale"]), splinter)
		c["p"] = at
		var push: Vector3 = bias if _rng.randf() < 0.8 else Vector3.ZERO
		c["v"] = (_sphrand() + push).normalized() * _rng.randf() * 40.0 * float(step["spread"])
		c["spin"] = Vector3(_rng.randf() - 0.5, _rng.randf() - 0.5, _rng.randf() - 0.5) * 5.0
		c["dynamic"] = true
		_chunks.append(c)
		# Some sparks (and splinters) trail thin smoke.
		var trail: bool = (kind == Chunk.SPARK and _rng.randf() < 0.13) or (splinter and _rng.randf() < 0.2)
		if trail and not low_quality and active() + (int(step["count"]) - i - 1) < budget:
			var t := _new_tendril(Smoke.THIN)
			t["radius"] = (0.1 + _rng.randf() * 0.1) * 0.15
			t["side"] = 0.3
			t["point_rand"] = 0.5
			t["slice_rand"] = 0.5
			t["tex_rate"] = 1.5 + _rng.randf() * 2.0
			t["falloff"] = 0.2 + _rng.randf() * 0.6
			t["b_max"] = 0.92
			t["b_min"] = 0.9
			t["b_rand"] = 0.1
			t["fade_scale"] = 0.15 + _rng.randf() * 0.2
			t["glow"] = 1.0
			t["flip"] = false
			t["floor"] = ground
			t["p"] = at
			t["prev"] = at
			t["v"] = c["v"]
			t["chunk"] = c
			c["tendril"] = t
			_tendrils.append(t)


func _emit_stickers(step: Dictionary) -> void:
	var at: Vector3 = step["at"]
	var spread: float = float(step["spread"])
	for i: int in int(step["count"]):
		var dir: Vector3 = _sphrand(spread)
		dir.y -= spread * 2.5 * _rng.randf()
		if dir.length_squared() < 0.0001:
			continue
		var from: Vector3 = at + Vector3.UP * 0.5
		var hit: Dictionary = _ray(from, from + dir.normalized() * 4.0)
		if hit.is_empty():
			continue
		var c := _new_chunk(int(step["chunk"]), float(step["scale"]), false)
		c["p"] = hit["position"]
		c["dynamic"] = false
		_chunks.append(c)


func _new_chunk(kind: int, scale: float, splinter: bool) -> Dictionary:
	var size := Vector3(0.3 + 0.7 * _rng.randf(), 0.3 + 0.7 * _rng.randf(), 0.3 + 0.7 * _rng.randf()) * scale * 0.15
	if splinter:
		size = Vector3(0.4 + 0.6 * _rng.randf(), 0.4 + 0.6 * _rng.randf(), (0.4 + 0.6 * _rng.randf()) * 5.0) * scale * 0.15
	var life: float = 10.0
	if kind == Chunk.SPARK:
		life = 0.5 + _rng.randf() * 1.5
		if _rng.randf() < 0.1:
			life *= 3.0
	elif kind == Chunk.ICE:
		life = 1.6 + _rng.randf() * 2.0
		size *= Vector3(0.8, 2.6, 0.8)
	var fs: float = _rng.randf()
	var axis: Vector3 = _sphrand().normalized()
	if not axis.is_normalized():
		axis = Vector3.UP
	return {"kind": kind, "size": size, "life": life, "age": 0.0, "basis": Basis(axis, _rng.randf() * TAU),
		"spin": Vector3.ZERO, "v": Vector3.ZERO,
		"p": Vector3.ZERO, "dynamic": false, "resting": false, "flicker": 1.0, "flicker_scale": 1.0 - fs * fs,
		"tendril": null}


# --- simulation ----------------------------------------------------------------------------------

func _step_chunks() -> void:
	for c: Dictionary in _chunks.duplicate():
		c["age"] = float(c["age"]) + STEP
		if float(c["age"]) >= float(c["life"]) or not (c["p"] as Vector3).is_finite() or (c["p"] as Vector3).y < -60.0:
			_chunks.erase(c)
			_detach(c)
			continue
		if int(c["kind"]) == Chunk.SPARK:
			var fs: float = float(c["flicker_scale"])
			c["flicker"] = fs * _rng.randf() + (1.0 - fs) * 0.8
		if not bool(c["dynamic"]) or bool(c["resting"]):
			continue
		var v: Vector3 = c["v"]
		v.y -= GRAVITY * STEP
		var from: Vector3 = c["p"]
		var to: Vector3 = from + v * STEP
		var hit: Dictionary = _ray(from, to + v.normalized() * 0.02) if v.length_squared() > 0.0 else {}
		if not hit.is_empty():
			var n: Vector3 = hit["normal"]
			var size: Vector3 = c["size"]
			to = (hit["position"] as Vector3) + n * (size.x + size.y + size.z) / 6.0
			var into: float = v.dot(n)
			var slide: Vector3 = (v - n * into) * (1.0 - FRICTION * 0.5)
			v = slide + (n * -into * BOUNCE if -into > BOUNCE_VEL else Vector3.ZERO)
			c["spin"] = (c["spin"] as Vector3) * 0.7
			if v.length() < REST_SPEED:
				v = Vector3.ZERO
				c["resting"] = true
		c["p"] = to
		c["v"] = v
		var spin: Vector3 = c["spin"]
		if spin.length_squared() > 0.0001:
			c["basis"] = (c["basis"] as Basis).rotated(spin.normalized(), spin.length() * STEP).orthonormalized()
		var t: Variant = c["tendril"]
		if t != null:
			var tendril: Dictionary = t
			tendril["prev"] = tendril["p"]
			tendril["p"] = to
			tendril["v"] = v


## A dying chunk lets its smoke trail go: it stops emitting and drifts on its own.
func _detach(c: Dictionary) -> void:
	var t: Variant = c["tendril"]
	if t != null:
		var tendril: Dictionary = t
		tendril["chunk"] = null
		tendril["emit"] = 0.0
	c["tendril"] = null


func _new_point(at: Vector3, vel: Vector3, u: float, tex: float, erode: float, density: float,
		bright: float, b_rand: float, fade: float) -> Dictionary:
	return {"p": at, "v": vel, "u": u, "tex": tex, "erode": erode,
		"erode_rate": maxf(0.0, density + 0.5 * (_rng.randf() - 0.5)), "age": 0.0,
		"buoy": 0.3 + 0.2 * _rng.randf(), "bright": maxf(0.0, bright + (_rng.randf() - 0.5) * b_rand),
		"fade": fade, "fade_rate": 1.0 + 2.0 * _rng.randf()}


func _update_point(pt: Dictionary, wind: float, ground: float) -> void:
	var v: Vector3 = pt["v"]
	var at: Vector3 = (pt["p"] as Vector3) + v * STEP
	if at.y < ground + FLOOR_CLEARANCE:
		at.y = ground + FLOOR_CLEARANCE
		v.y = maxf(v.y, 0.0)
	pt["p"] = at
	pt["age"] = float(pt["age"]) + STEP * 1000.0
	v *= 0.992
	v.y -= 0.003 * float(pt["buoy"])
	v.x += 0.005 * wind
	pt["v"] = v
	pt["erode"] = float(pt["erode"]) * (1.0 - 0.06 * float(pt["erode_rate"]))
	if float(pt["age"]) > 750.0 * float(pt["fade_rate"]):
		pt["fade"] = float(pt["fade"]) * (1.0 - 0.0085 * float(pt["fade_rate"]))


func _step_tendrils() -> void:
	for t: Dictionary in _tendrils.duplicate():
		var slices: Array = t["slices"]
		if not bool(t["emitting"]) and slices.size() < 2:
			_tendrils.erase(t)
			continue
		_prune(slices)
		var wind: float = float(t["wind"])
		var ground: float = float(t["floor"])
		for s: Array in slices:
			_update_point(s[0], wind, ground)
			_update_point(s[1], wind, ground)
			var diff: Vector3 = (s[0]["p"] as Vector3) - (s[1]["p"] as Vector3)
			if diff.length_squared() > 2.5:
				s[0]["v"] = (s[0]["v"] as Vector3) - diff * 0.1
				s[1]["v"] = (s[1]["v"] as Vector3) + diff * 0.1
		if t["chunk"] == null:
			t["prev"] = t["p"]
			t["v"] = (t["v"] as Vector3) + Vector3(0.0, -0.1, 0.0)
			t["p"] = (t["p"] as Vector3) + (t["v"] as Vector3) * STEP
		if bool(t["emitting"]):
			_march(t)


## Lays slices from the last one to the head, one per 0.5 m (the original's span march).
func _march(t: Dictionary) -> void:
	var slices: Array = t["slices"]
	var p: Vector3
	var tex: float
	var emit: float
	var erode: float
	var spread: float
	if not slices.is_empty():
		var last: Array = slices.back()
		p = ((last[0]["p"] as Vector3) + (last[1]["p"] as Vector3)) * 0.5
		tex = float(last[0]["tex"])
		emit = float(last[0].get("emit", t["emit"]))
		erode = float(last[0].get("start_erode", t["erode"]))
		spread = float(last[0].get("start_spread", t["spread"]))
	else:
		p = t["prev"]
		tex = float(t["tex"])
		emit = float(t["emit"])
		erode = float(t["erode"])
		spread = float(t["spread"])
	var head: Vector3 = t["p"]
	var march: Vector3 = head - p
	var dist: float = march.length()
	if dist <= 0.001:
		return
	var flip: bool = bool(t["flip"])
	var b1: float = float(t["b_max"]) if flip else float(t["b_min"])
	var b2: float = float(t["b_min"]) if flip else float(t["b_max"])
	var b_rand: float = float(t["b_rand"])
	var radius: float = float(t["radius"])
	var side_rate: float = float(t["side"])
	var vel: Vector3 = t["v"]
	march = march.normalized() * SPAN
	var side: Vector3 = march.cross(_camera_at(p) - p).normalized()
	if not side.is_finite() or side.length_squared() < 0.5:
		side = Vector3.RIGHT
	var tex_rate: float = 0.18 * float(t["tex_rate"])
	var emit_rate: float = -0.4 * float(t["falloff"])
	if not bool(t["updated"]):
		var density: float = 1.0 if emit > 0.1 else emit / 0.1
		var r: Vector3 = _sphrand(0.2 * float(t["slice_rand"]))
		var base: Vector3 = vel * 0.015 * 0.1 + r
		var a := _new_point(p - side * radius * spread, base - side * radius * side_rate + _sphrand(0.13 * float(t["point_rand"])),
			0.0, tex, erode, density, b1, b_rand, 0.0)
		var b := _new_point(p + side * radius * spread, base + side * radius * side_rate + _sphrand(0.13 * float(t["point_rand"])),
			1.0, tex, erode, density, b2, b_rand, 0.0)
		a["emit"] = emit
		a["start_erode"] = erode
		a["start_spread"] = spread
		slices.append([a, b])
		t["updated"] = true
	while dist > SPAN:
		dist -= SPAN
		p += march
		tex += SPAN * tex_rate
		emit = maxf(0.0, emit + SPAN * emit_rate)
		erode = minf(1.0, erode + SPAN)
		spread = maxf(1.0, spread - SPAN * 0.35)
		var density: float = 1.0 if emit > 0.1 else emit / 0.1
		var fade: float = density * float(t["fade_scale"])
		var r: Vector3 = _sphrand(0.2 * float(t["slice_rand"]))
		var base: Vector3 = vel * 0.015 + r
		var a := _new_point(p - side * radius * spread, base - side * radius * side_rate + _sphrand(0.2 * float(t["point_rand"])),
			0.0, tex, erode, density, b1, b_rand, fade)
		var b := _new_point(p + side * radius * spread, base + side * radius * side_rate + _sphrand(0.2 * float(t["point_rand"])),
			1.0, tex, erode, density, b2, b_rand, fade)
		a["emit"] = emit
		a["start_erode"] = erode
		a["start_spread"] = spread
		slices.append([a, b])
		if float(t["emit"]) <= 0.001:
			t["emitting"] = false
			break
	t["tex"] = tex + dist * tex_rate
	t["emit"] = emit + dist * emit_rate
	t["erode"] = erode + dist
	t["spread"] = maxf(1.0, spread - dist * 0.35)
	# The slice at the head, redrawn every step until the head moves on.
	var dens: float = 1.0 if float(t["emit"]) > 0.1 else maxf(float(t["emit"]), 0.0) / 0.1
	var hs: float = float(t["spread"])
	# Its fade is 0 (ours, not the original's) so the leading edge melts in instead of showing a
	# flat card while the first slices are laid.
	t["cur"] = [
		_new_point(head - side * radius * hs, Vector3.ZERO, 0.0, float(t["tex"]), float(t["erode"]), dens, b1, 0.0, 0.0),
		_new_point(head + side * radius * hs, Vector3.ZERO, 1.0, float(t["tex"]), float(t["erode"]), dens, b2, 0.0, 0.0)]


func _prune(slices: Array) -> void:
	while slices.size() >= 2 and _clear(slices[0]) and _clear(slices[1]):
		slices.pop_front()
	while slices.size() >= 2 and _clear(slices[-1]) and _clear(slices[-2]):
		slices.pop_back()


func _clear(s: Array) -> bool:
	return float(s[0]["fade"]) < 0.01 and float(s[1]["fade"]) < 0.01


# --- drawing -------------------------------------------------------------------------------------

func _glow(at: Vector3, scale: float) -> Color:
	var glow := Color(0, 0, 0, 0)
	for light: Dictionary in lights:
		var reach: float = float(light["radius"]) * GLOW_REACH
		if reach <= 0.0:
			continue
		var dist: float = ((light["at"] as Vector3) - at).length()
		if dist >= reach:
			continue
		var val: float = 1.0 - dist / reach
		val *= val * float(light["intensity"]) * GLOW_GAIN * scale
		var color: Color = light["color"]
		glow.r += val * color.r
		glow.g += val * color.g
		glow.b += val * color.b
	return glow


func _draw() -> void:
	if _smoke == null:
		return
	for pair: Array in [[_smoke, false], [_ice_smoke, true]]:
		var mesh := (pair[0] as MeshInstance3D).mesh as ImmediateMesh
		mesh.clear_surfaces()
		var began: bool = false
		for t: Dictionary in _tendrils:
			if bool(t["ice"]) != bool(pair[1]):
				continue
			var rows: Array = (t["slices"] as Array).duplicate()
			if bool(t["emitting"]) and not (t["cur"] as Array).is_empty():
				rows.append(t["cur"])
			if rows.size() < 2:
				continue
			if not began:
				mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
				began = true
			var glow_scale: float = float(t["glow"])
			for i: int in rows.size() - 1:
				var s0: Array = rows[i]
				var s1: Array = rows[i + 1]
				for pt: Dictionary in [s0[0], s0[1], s1[0], s1[1], s0[1], s1[0]]:
					var glow: Color = _glow(pt["p"], glow_scale)
					mesh.surface_set_color(Color(glow.r, glow.g, glow.b, float(pt["bright"])))
					mesh.surface_set_uv(Vector2(float(pt["u"]), float(pt["tex"])))
					mesh.surface_set_uv2(Vector2(float(pt["fade"]), float(pt["erode"])))
					mesh.surface_add_vertex(pt["p"])
		if began:
			mesh.surface_end()
	var counts: Dictionary = {Chunk.ROCK: 0, Chunk.SPARK: 0, Chunk.ICE: 0}
	var targets: Dictionary = {Chunk.ROCK: _rocks.multimesh, Chunk.SPARK: _sparks.multimesh, Chunk.ICE: _ice.multimesh}
	for c: Dictionary in _chunks:
		var kind: int = int(c["kind"])
		var multi: MultiMesh = targets[kind]
		var index: int = int(counts[kind])
		if index >= multi.instance_count:
			continue
		var life: float = clampf(float(c["age"]) / float(c["life"]), 0.0, 1.0)
		var shrink: float = (1.0 - life) * (float(c["flicker"]) if kind == Chunk.SPARK else 1.0)
		var size: Vector3 = (c["size"] as Vector3) * maxf(shrink, 0.001)
		multi.set_instance_transform(index, Transform3D((c["basis"] as Basis).scaled_local(size), c["p"]))
		counts[kind] = index + 1
	for kind: int in targets:
		(targets[kind] as MultiMesh).visible_instance_count = int(counts[kind])
