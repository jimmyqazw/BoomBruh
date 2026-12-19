extends Node3D
## T-502a: the teddy bear model, skin and collision proxies in the game's Jolt physics.
## Run: GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_teddy_ragdoll.tscn
## Pictures (needs a window): godot --fixed-fps 60 --path . res://tests/test_teddy_ragdoll.tscn -- --shots=/some/folder
## Optional: -- --only=model|limp|stand|pose|knockdown|bomb|fuzz|lifecycle|arena|load

const Rig: GDScript = preload("res://tests/teddy_ragdoll_rig.gd")
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const ARENA: PackedScene = preload("res://scenes/arenas/arena_crag.tscn")
## Bombs give every body they touch the full impulse, so the eight parts average 1 kg each, like the capsule.
const Audit: GDScript = preload("res://tests/perf_audit.gd")
const MASS: float = 8.0
const GAP_OK: float = 0.02
const GAP_HIT: float = 0.06

var _checks: int = 0
var _failures: int = 0
var _world: Node3D
var _floor: StaticBody3D
var _shots: String = ""
var _camera: Camera3D


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var only: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.substr(7)
		elif arg.begins_with("--shots="):
			_shots = arg.substr(8)
	_world = Node3D.new()
	add_child(_world)
	_build_floor()
	if _shots != "":
		_build_stage()
	var groups: Dictionary[String, Callable] = {
		"model": _model, "limp": _limp, "stand": _stand, "pose": _pose, "knockdown": _knockdown, "bomb": _bomb,
		"fuzz": _fuzz, "lifecycle": _lifecycle, "arena": _arena, "load": _load,
	}
	for key: String in groups:
		if only == "" or only == key:
			print("-- ", key)
			await groups[key].call()
			await _clear()
	print("T-502a TEDDY %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(0 if _failures == 0 else 1)


# ------------------------------------------------------------------ the imported file
func _model() -> void:
	var bear: Rig = await _spawn(Vector3.ZERO)
	if bear == null:
		return
	var meshes: Array[Node] = bear.skeleton.find_children("*", "MeshInstance3D", true, false)
	var mesh: MeshInstance3D = meshes[0] as MeshInstance3D if meshes.size() == 1 else null
	_check(mesh != null, "one skinned mesh under the skeleton")
	_check(bear.skeleton.get_bone_count() == 8, "8 bones")
	if mesh != null:
		var triangles: int = 0
		for surface: int in mesh.mesh.get_surface_count():
			triangles += (mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		_check(triangles <= 2000 and mesh.mesh.get_surface_count() == 2, "%d triangles in 2 surfaces" % triangles)
		var dome: BaseMaterial3D = null
		for surface: int in mesh.mesh.get_surface_count():
			var material: BaseMaterial3D = mesh.mesh.surface_get_material(surface) as BaseMaterial3D
			if material != null and material.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				dome = material
			elif material != null:
				_check(material.albedo_texture != null and material.normal_texture != null, "colour and normal maps arrived")
		_check(dome != null and dome.albedo_color.a < 0.3, "the eye dome is transparent")
		for surface: int in mesh.mesh.get_surface_count():
			if mesh.mesh.surface_get_material(surface) == dome:
				var middle: Vector3 = Vector3.ZERO
				var corners: PackedVector3Array = mesh.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
				for corner: Vector3 in corners:
					middle += corner / float(corners.size())
				_check(middle.z < -0.1, "the eyes look to -Z (%.2f m)" % middle.z)
		var box: AABB = mesh.mesh.get_aabb()
		_check(absf(box.size.y - 1.18) < 0.02, "height %.3f m" % box.size.y)
	_check(bear.record_error < 0.001, "collider record agrees with the skeleton (%.5f m)" % bear.record_error)
	_check(bear.parts[&"UpperArm_L"].global_position.x < 0.0 and bear.parts[&"Leg_R"].global_position.x > 0.0, "left is -X, right is +X")
	_check(bear.joint_gap() < 0.001, "joints start closed")
	_check(absf(bear.lowest_point()) < 0.01, "soles at the floor (%.4f m)" % bear.lowest_point())


# ------------------------------------------------------------------ falls without muscles
func _limp() -> void:
	var bear: Rig = await _spawn(Vector3(0.0, 1.5, 0.0))
	bear.parts[&"Body"].angular_velocity = Vector3(3.0, 1.0, 2.0)
	var gap: float = 0.0
	var low: float = INF
	var deep: int = 0
	for frame: int in 300:
		await _steps(1)
		gap = maxf(gap, bear.joint_gap())
		low = minf(low, bear.lowest_point())
		if bear.lowest_point() < -0.03:
			deep += 1
			print("    frame %d: %s %.1f mm in the floor" % [frame, bear.lowest_part(), -bear.lowest_point() * 1000.0])
		if frame == 40:
			await _shot("limp_falling", bear)
	_check(bear.is_sane(), "limp drop stays finite")
	_check(gap < GAP_HIT, "limp drop: worst joint gap %.1f mm" % (gap * 1000.0))
	_check(low > -0.08 and deep <= 6, "limp drop: deepest into the floor %.1f mm, over 30 mm for %d steps" % [-low * 1000.0, deep])
	_check(bear.lowest_point() > -0.02, "limp drop: rests %.1f mm in the floor" % (-bear.lowest_point() * 1000.0))
	_check(bear.speed() < 0.15, "limp bear comes to rest (%.3f m/s)" % bear.speed())
	_check(bear.head_height() < 0.55, "limp bear lies down (head at %.2f m)" % bear.head_height())
	bear.sync_skin()
	_check(bear.skin_error() < 0.001, "skin follows the bodies (%.2f mm)" % (bear.skin_error() * 1000.0))
	await _shot("limp_rest", bear)


# ------------------------------------------------------------------ standing
func _stand() -> void:
	var bear: Rig = await _spawn(Vector3(0.0, 0.02, 0.0), Rig.Mode.STAND)
	await _steps(60)
	var start: Vector3 = bear.parts[&"Body"].global_position
	var tilt: float = 0.0
	var shake: float = 0.0
	for _frame: int in 600:
		await _steps(1)
		tilt = maxf(tilt, bear.tilt_degrees())
		shake = maxf(shake, bear.speed())
	_check(tilt < 8.0, "stands 10 s, worst tilt %.2f deg" % tilt)
	_check(shake < 0.25, "stands still, fastest part %.3f m/s" % shake)
	_check(start.distance_to(bear.parts[&"Body"].global_position) < 0.05, "does not drift (%.1f mm)" % (start.distance_to(bear.parts[&"Body"].global_position) * 1000.0))
	_check(absf(bear.head_height() - bear.rest_head_height()) < 0.04, "full height (%.1f mm off)" % ((bear.head_height() - bear.rest_head_height()) * 1000.0))
	_check(absf(bear.lowest_point()) < 0.02, "feet on the floor (%.1f mm)" % (bear.lowest_point() * 1000.0))
	await _shot("stand", bear)
	# A shove should rock it, not floor it.
	var before: Vector3 = bear.parts[&"Head"].global_position
	bear.parts[&"Body"].apply_central_impulse(Vector3(1.5, 0.0, 0.0) * MASS)
	var sway: float = 0.0
	for _frame: int in 120:
		await _steps(1)
		sway = maxf(sway, before.distance_to(bear.parts[&"Head"].global_position))
	_check(sway > 0.03 and bear.tilt_degrees() < 8.0 and bear.speed() < 0.25, "a shove moves the head %.0f mm and it settles (tilt %.1f deg)" % [sway * 1000.0, bear.tilt_degrees()])


# ------------------------------------------------------------------ joints reach their poses and respect their limits
func _pose() -> void:
	var bear: Rig = await _spawn(Vector3(0.0, 0.02, 0.0), Rig.Mode.STAND)
	await _steps(60)
	for label: String in ["L", "R"]:
		var elbow: StringName = StringName("LowerArm_" + label)
		var rest_hand: float = bear.bone_point(elbow, 0.2).z
		bear.pose[elbow] = Quaternion(_hinge(bear, elbow), deg_to_rad(90.0))
		await _steps(60)
		_check(bear.pose_error(elbow) < 12.0, "elbow %s bends 90 deg (off by %.1f)" % [label, bear.pose_error(elbow)])
		_check(bear.bone_point(elbow, 0.2).z < rest_hand - 0.08, "elbow %s folds to the front" % label)
	await _shot("elbows_90", bear)
	for label: String in ["L", "R"]:
		var elbow: StringName = StringName("LowerArm_" + label)
		bear.pose[elbow] = Quaternion(_hinge(bear, elbow), deg_to_rad(-80.0))
	await _steps(60)
	_check(bear.bend(&"LowerArm_L") < 15.0 and bear.bend(&"LowerArm_R") < 15.0,
		"elbows do not bend backwards (%.1f / %.1f deg)" % [bear.bend(&"LowerArm_L"), bear.bend(&"LowerArm_R")])
	bear.stand_pose()
	for side: int in [-1, 1]:
		var arm: StringName = &"UpperArm_L" if side < 0 else &"UpperArm_R"
		bear.pose[arm] = Quaternion(Vector3.BACK, deg_to_rad(side * 75.0))
	await _steps(60)
	_check(bear.pose_error(&"UpperArm_L") < 15.0 and bear.pose_error(&"UpperArm_R") < 15.0,
		"both arms rise sideways (off by %.1f / %.1f deg)" % [bear.pose_error(&"UpperArm_L"), bear.pose_error(&"UpperArm_R")])
	_check(bear.bone_point(&"LowerArm_L", 0.2).y > bear.parts[&"UpperArm_L"].global_position.y, "hands end above the shoulders")
	await _shot("arms_up", bear)
	bear.stand_pose()
	for arm: StringName in [&"UpperArm_L", &"UpperArm_R"]:
		bear.pose[arm] = Quaternion(Vector3.RIGHT, deg_to_rad(75.0))
	bear.pose[&"Head"] = Quaternion(Vector3.UP, deg_to_rad(35.0))
	await _steps(60)
	_check(bear.pose_error(&"UpperArm_L") < 18.0 and bear.pose_error(&"Head") < 10.0,
		"arms reach forward and the head turns (off by %.1f / %.1f deg)" % [bear.pose_error(&"UpperArm_L"), bear.pose_error(&"Head")])
	_check(bear.tilt_degrees() < 10.0, "still standing (tilt %.1f deg)" % bear.tilt_degrees())
	await _shot("grab_pose", bear)
	_check(bear.joint_gap() < GAP_OK, "joint gap after all poses %.1f mm" % (bear.joint_gap() * 1000.0))
	await _clear()
	# Legs swing against each other for three seconds. The torso hangs in the air: a planted foot cannot swing.
	bear = await _spawn(Vector3(0.0, 0.5, 0.0), Rig.Mode.LIMP, false)
	bear.parts[&"Body"].freeze = true
	bear.set_mode(Rig.Mode.STAND)
	await _steps(30)
	var swing: float = 0.0
	for frame: int in 180:
		var phase: float = sin(frame * TAU / 30.0) * 28.0
		bear.pose[&"Leg_L"] = Quaternion(Vector3.RIGHT, deg_to_rad(phase))
		bear.pose[&"Leg_R"] = Quaternion(Vector3.RIGHT, deg_to_rad(-phase))
		await _steps(1)
		swing = maxf(swing, bear.bend(&"Leg_L"))
		if frame == 98:
			await _shot("legs_swing", bear)
	_check(swing > 20.0 and swing < 45.0, "hanging legs swing %.0f deg (target 28, limit 42)" % swing)
	_check(bear.joint_gap() < GAP_OK, "joint gap while swinging %.1f mm" % (bear.joint_gap() * 1000.0))


# ------------------------------------------------------------------ knocked over, then up again
func _knockdown() -> void:
	var worst: float = 0.0
	var directions: Array[Vector3] = [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]
	for direction: Vector3 in directions:
		var bear: Rig = await _spawn(Vector3(0.0, 0.02, 0.0), Rig.Mode.STAND)
		await _steps(40)
		bear.set_mode(Rig.Mode.LIMP)
		bear.set_velocity(direction * 4.0 + Vector3.UP * 2.0)
		bear.parts[&"Head"].apply_central_impulse(direction * 4.0)
		var gap: float = 0.0
		for _frame: int in 60:
			await _steps(1)
			gap = maxf(gap, bear.joint_gap())
		var down: float = bear.tilt_degrees()
		if direction == Vector3.LEFT:
			await _shot("knocked_down", bear)
		bear.set_mode(Rig.Mode.STAND)
		var up_after: int = -1
		for frame: int in 240:
			await _steps(1)
			gap = maxf(gap, bear.joint_gap())
			if direction == Vector3.LEFT and frame == 12:
				await _shot("getting_up", bear)
			if bear.tilt_degrees() < 10.0 and bear.head_height() > bear.rest_head_height() - 0.06:
				up_after = frame + 1
				break
		await _steps(60)
		worst = maxf(worst, gap)
		_check(down > 45.0, "knocked %v: lies down (tilt %.0f deg)" % [direction, down])
		_check(up_after > 0 and bear.tilt_degrees() < 10.0, "knocked %v: up again after %.2f s" % [direction, up_after / 60.0])
		await _clear()
	_check(worst < GAP_HIT, "knockdowns: worst joint gap %.1f mm" % (worst * 1000.0))


# ------------------------------------------------------------------ the game's own bomb
func _bomb() -> void:
	for spot: Vector3 in [Vector3(1.0, 0.3, 0.0), Vector3(0.0, 0.3, -0.8), Vector3(-0.5, 0.3, 0.5)]:
		var bear: Rig = await _spawn(Vector3(0.0, 0.02, 0.0), Rig.Mode.STAND)
		await _steps(30)
		var from: Vector3 = bear.parts[&"Body"].global_position
		bear.set_mode(Rig.Mode.LIMP)
		_explode(spot, null)
		var gap: float = 0.0
		var late_gap: float = 0.0
		var low: float = INF
		var top: float = 0.0
		for frame: int in 240:
			await _steps(1)
			gap = maxf(gap, bear.joint_gap())
			if frame > 6:
				late_gap = maxf(late_gap, bear.joint_gap())
			low = minf(low, bear.lowest_point())
			top = maxf(top, bear.parts[&"Body"].global_position.y)
			if frame == 10 and spot.x == 1.0:
				await _shot("bomb_flight", bear)
		var moved: Vector3 = bear.parts[&"Body"].global_position - from
		moved.y = 0.0
		var away: Vector3 = Vector3(from.x - spot.x, 0.0, from.z - spot.z).normalized()
		_check(bear.is_sane() and moved.dot(away) > 0.5, "bomb at %v throws it %.1f m away, %.1f m high" % [spot, moved.length(), top])
		_check(gap < 0.35 and late_gap < GAP_HIT * 2.0 and bear.joint_gap() < GAP_OK,
			"bomb at %v: joints open %.0f mm in the blast, %.0f mm in flight, %.1f mm after" % [spot, gap * 1000.0, late_gap * 1000.0, bear.joint_gap() * 1000.0])
		_check(low > -0.08, "bomb at %v: deepest into the floor %.0f mm" % [spot, -low * 1000.0])
		bear.set_mode(Rig.Mode.STAND)
		await _steps(150)
		_check(bear.tilt_degrees() < 10.0, "bomb at %v: stands up again (tilt %.1f deg)" % [spot, bear.tilt_degrees()])
		await _clear()


# ------------------------------------------------------------------ REVIEW_POLICY section 2
func _fuzz() -> void:
	for power: float in [0.0, -500.0, 999999.0]:
		var bear: Rig = await _spawn(Vector3(0.0, 0.02, 0.0), Rig.Mode.STAND)
		var weapon: WeaponResource = _weapon()
		weapon.explosion_impulse = power
		_explode(Vector3(0.6, 0.3, 0.0), weapon)
		await _steps(180)
		_check(bear.is_sane() and bear.joint_gap() < GAP_OK and bear.lowest_point() > -0.05, "impulse %d: finite, joints %.1f mm, floor holds" % [int(power), bear.joint_gap() * 1000.0])
		await _clear()
	var same: Rig = await _spawn(Vector3(0.0, 0.02, 0.0))
	_explode(same.parts[&"Body"].global_position, null)
	await _steps(180)
	_check(same.is_sane() and same.joint_gap() < GAP_OK, "bomb exactly inside the torso: finite, joints %.1f mm" % (same.joint_gap() * 1000.0))
	await _clear()
	var crowd: Rig = await _spawn(Vector3(0.0, 0.02, 0.0))
	for index: int in 100:
		_explode(Vector3(cos(index) * 0.01 * index, 0.3, sin(index) * 0.01 * index), null)
	await _steps(300)
	_check(crowd.is_sane() and crowd.joint_gap() < GAP_OK and crowd.lowest_point() > -0.05, "100 bombs in one frame: finite, joints %.1f mm, floor holds" % (crowd.joint_gap() * 1000.0))
	await _clear()
	# A frame of half a second, both standing and flying down fast.
	var ticks: int = Engine.physics_ticks_per_second
	for velocity: Vector3 in [Vector3.ZERO, Vector3(0.0, -60.0, 0.0), Vector3(40.0, -120.0, 10.0)]:
		var bear: Rig = await _spawn(Vector3(0.0, 0.02 if velocity == Vector3.ZERO else 3.0, 0.0), Rig.Mode.STAND)
		await _steps(5)
		bear.set_velocity(velocity)
		Engine.physics_ticks_per_second = 2
		await _steps(3)
		Engine.physics_ticks_per_second = ticks
		await _steps(240)
		_check(bear.is_sane() and bear.lowest_point() > -0.05, "0.5 s frames at %v: finite and above the floor (%.0f mm)" % [velocity, bear.lowest_point() * 1000.0])
		_check(bear.joint_gap() < GAP_OK and bear.tilt_degrees() < 12.0, "0.5 s frames at %v: recovers (tilt %.1f deg)" % [velocity, bear.tilt_degrees()])
		await _clear()
	# Removed in the very frame it is hit.
	var gone: Rig = await _spawn(Vector3(0.0, 0.02, 0.0))
	var remove: Callable = func(_entity: Node3D, _damage: float, _stun: float) -> void:
		if is_instance_valid(gone) and not gone.is_queued_for_deletion():
			gone.queue_free()
	EventBus.entity_hit.connect(remove)
	_explode(Vector3(0.5, 0.3, 0.0), null)
	await _steps(5)
	EventBus.entity_hit.disconnect(remove)
	_check(not is_instance_valid(gone), "removed while being hit without an error")
	var odd: Rig = Rig.new() as Rig
	_world.add_child(odd)
	_check(odd.build(NAN) and odd.total_mass == 1.0, "a NaN mass falls back to 1 kg")
	odd.set_velocity(Vector3(INF, NAN, 0.0))
	await _steps(5)
	_check(odd.is_sane(), "an infinite velocity is refused")


func _lifecycle() -> void:
	await _steps(3)
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for _round: int in 50:
		var bear: Rig = await _spawn(Vector3(0.0, 0.5, 0.0), Rig.Mode.STAND)
		bear.set_velocity(Vector3(1.0, 1.0, 0.0))
		await _steps(2)
		bear.queue_free()
	await _steps(3)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - before
	_check(orphans == 0, "50 spawns leave %d orphan nodes" % orphans)
	_check(int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) == nodes, "node count returns to %d" % nodes)


# ------------------------------------------------------------------ a real arena
func _arena() -> void:
	_floor.process_mode = Node.PROCESS_MODE_DISABLED
	_floor.hide()
	_floor.get_child(0).set("disabled", true)
	var arena: Node3D = ARENA.instantiate() as Node3D
	_world.add_child(arena)
	await _steps(3)
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(3.0, 20.0, 2.0), Vector3(3.0, -20.0, 2.0), 1)
	var ground: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
	_check(not ground.is_empty(), "arena_crag has ground under the test spot")
	if not ground.is_empty():
		var at: Vector3 = ground["position"]
		var bear: Rig = await _spawn(at + Vector3(0.0, 1.0, 0.0))
		bear.parts[&"Body"].angular_velocity = Vector3(4.0, 0.0, 3.0)
		await _steps(90)
		bear.set_mode(Rig.Mode.STAND)
		await _steps(180)
		_check(bear.is_sane() and bear.tilt_degrees() < 12.0, "dropped into arena_crag, it gets up (tilt %.1f deg)" % bear.tilt_degrees())
		var body_at: Vector3 = bear.parts[&"Body"].global_position
		ray = PhysicsRayQueryParameters3D.create(body_at, body_at + Vector3.DOWN * 2.0, 1)
		ground = get_world_3d().direct_space_state.intersect_ray(ray)
		var off: float = bear.lowest_point() - (ground["position"] as Vector3).y if not ground.is_empty() else INF
		_check(absf(off) < 0.05, "stands on the arena floor (%.0f mm)" % (off * 1000.0))
		await _shot("arena", bear)
	await _clear()
	_floor.process_mode = Node.PROCESS_MODE_INHERIT
	_floor.show()
	_floor.get_child(0).set("disabled", false)


# ------------------------------------------------------------------ eight bears at once
func _load() -> void:
	var bears: Array[Rig] = []
	for index: int in 8:
		bears.append(await _spawn(Vector3((index % 4) * 1.4 - 2.1, 0.02, (index / 4) * 1.6 - 0.8), Rig.Mode.STAND, false))
	await _steps(60)
	var active: int = 0
	for bear: Rig in bears:
		for part: RigidBody3D in bear.parts.values():
			active += 0 if part.sleeping else 1
	var meter: Audit.PhysicsStepMeter = Audit.PhysicsStepMeter.new()
	meter.start(get_tree())
	for frame: int in 240:
		if frame == 60:
			for bear: Rig in bears:
				bear.set_mode(Rig.Mode.LIMP)
			_explode(Vector3(0.0, 0.3, 0.0), null)
		if frame == 80:
			await _shot("eight_bears", bears[0], Vector3(0.0, 2.2, -6.5))
		await _steps(1)
	meter.stop()
	var sane: bool = true
	for bear: Rig in bears:
		sane = sane and bear.is_sane() and bear.joint_gap() < GAP_OK
	_check(sane, "eight bears survive a shared blast")
	_check(active <= 80, "%d active bodies (budget 80)" % active)
	_check(meter.mean_ms() <= 1.5, "physics step %.2f ms on average, %.2f ms at worst (budget 1.5 average)" % [meter.mean_ms(), meter.max_ms()])


# ------------------------------------------------------------------ helpers
func _spawn(at: Vector3, mode: int = Rig.Mode.LIMP, settle: bool = true) -> Rig:
	var bear: Rig = Rig.new() as Rig
	bear.position = at
	_world.add_child(bear)
	if not bear.build(MASS):
		_check(false, "the bear could be built")
		return null
	if mode == Rig.Mode.STAND:
		bear.set_mode(Rig.Mode.STAND)
	if settle:
		await get_tree().process_frame
	return bear


func _hinge(bear: Rig, id: StringName) -> Vector3:
	return bear._rest[id].basis.x.normalized()


func _weapon() -> WeaponResource:
	return (load("res://config/weapon_resource.tres") as WeaponResource).duplicate() as WeaponResource


func _explode(at: Vector3, weapon: WeaponResource) -> void:
	var bomb: BombBase = BOMB.instantiate() as BombBase
	if weapon != null:
		bomb.weapon = weapon
	bomb.freeze = true
	bomb.position = at
	_world.add_child(bomb)
	bomb.request_explosion()


func _build_floor() -> void:
	_floor = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(400.0, 2.0, 400.0)
	shape.shape = box
	_floor.add_child(shape)
	_floor.position.y = -1.0
	add_child(_floor)


func _clear() -> void:
	for child: Node in _world.get_children():
		child.queue_free()
	await _steps(2)


func _steps(count: int) -> void:
	for _index: int in count:
		await get_tree().physics_frame


func _check(passed: bool, label: String) -> void:
	_checks += 1
	if not passed:
		_failures += 1
	print("  %s %s" % ["PASS" if passed else "FAIL", label])


# ------------------------------------------------------------------ pictures
func _build_stage() -> void:
	var tiles: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(60.0, 60.0)
	var ground: StandardMaterial3D = StandardMaterial3D.new()
	ground.albedo_color = Color(0.62, 0.68, 0.60)
	plane.material = ground
	tiles.mesh = plane
	tiles.position.y = 1.0
	_floor.add_child(tiles)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, 150.0, 0.0)
	sun.shadow_enabled = true
	sun.light_energy = 1.1
	add_child(sun)
	var world: WorldEnvironment = WorldEnvironment.new()
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.78, 0.86, 0.93)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.9, 0.92, 1.0)
	environment.ambient_light_energy = 0.55
	world.environment = environment
	add_child(world)
	_camera = Camera3D.new()
	_camera.fov = 38.0
	add_child(_camera)
	_camera.make_current()


func _shot(label: String, bear: Rig, offset: Vector3 = Vector3(-1.7, 1.0, -2.6)) -> void:
	if _shots == "" or not is_instance_valid(bear):
		return
	var at: Vector3 = bear.parts[&"Body"].global_position
	if offset.z < -5.0:
		at = Vector3(0.0, 0.8, 0.0)
	_camera.global_position = at + offset
	_camera.look_at(at + Vector3(0.0, 0.12, 0.0))
	bear.sync_skin()
	# Wait in ordinary frames: going on from frame_post_draw ran the next physics calls inside the draw phase.
	for _index: int in 3:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png(_shots.path_join("godot_%s.png" % label))
