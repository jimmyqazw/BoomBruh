class_name ModelAnimator
extends Node
## Procedural animation for the 9-bone character models (Torso, Torso_Spine, Torso_Chest, Head,
## Head_Top, Hand_L/R as one arm bone turning at the shoulder, Foot_L/R). A line-for-line port of the
## floppy play page (tools/prototype/floppy/build.py: standStep, stepMass, swing, poseSkin) so the
## game moves like the page with its 原版風 preset:
##   - the torso is an inverted pendulum on a spring, the head and arms are point masses on springs
##     that sag under gravity, and Torso_Spine / Torso_Chest / Head_Top wobble on their own springs;
##   - the feet are planted on the ground and step when they fall behind; the gait follows the steps;
##   - walk and run are two gaits blended by speed; the punch is body driven with alternating arms.
## It only poses bones: movement, hits and timing stay with the components, and the state is read
## from them (body velocity and floor, PunchComponent, CarryComponent). The punch is drawn
## `punch_slowdown` times slower than the real hit, as on the page (出拳慢 1.8×).
## Child of the model; `body` is the CharacterBody3D, `skeleton` the model's Skeleton3D.

const FEEL: FeelConfig = preload("res://config/feel_config.tres")
## Body centre height above the feet (half the 1.18 m standing height).
const FEET_Y_OFFSET: float = 0.59
const GRAVITY: float = 20.0
const SUBSTEP: float = 1.0 / 240.0
const L: int = 0
const R: int = 1
const BONE_ORDER: Array[StringName] = [&"Torso", &"Torso_Spine", &"Torso_Chest", &"Head", &"Head_Top",
	&"Hand_L", &"Hand_R", &"Foot_L", &"Foot_R"]
const SWING_BONES: Array[StringName] = [&"Torso_Spine", &"Torso_Chest", &"Head_Top"]
## The 8-bone plush rig (BLENDER_PIPELINE §2 option C) under the same names. It has no spine or head-top
## bones; it has elbows, its legs turn at the hip, and its rest arms are held out further than it stands.
const PLUSH_BONES: Dictionary[StringName, StringName] = {
	&"Torso": &"Body", &"Head": &"Head", &"Hand_L": &"UpperArm_L", &"Hand_R": &"UpperArm_R",
	&"Foot_L": &"Leg_L", &"Foot_R": &"Leg_R",
}
const PLUSH_ELBOWS: Array[StringName] = [&"LowerArm_L", &"LowerArm_R"]
const PLUSH_FOREARM: float = 0.188

@export var body: CharacterBody3D
@export var skeleton: Skeleton3D
## The sliders of this character (config/motion_<character>.tres). Empty or broken = the defaults.
@export var motion: ModelMotion:
	set(value):
		motion = value if is_instance_valid(value) and value.is_valid() else ModelMotion.new()


## A spring point mass: x and v in world space; rest (direction) and anchor in model space.
class Mass:
	var x: Vector3 = Vector3.ZERO
	var v: Vector3 = Vector3.ZERO
	var length: float = 0.3
	var rest: Vector3 = Vector3.UP
	var anchor: Vector3 = Vector3.ZERO
	var lim: float = 0.0
	var extra: Vector3 = Vector3.ZERO
	var side: float = 0.0


## A stepping foot: plant / from / to in world space, home (the foot bone's rest head) in model space.
class Foot:
	var home: Vector3 = Vector3.ZERO
	var plant: Vector3 = Vector3.ZERO
	var from: Vector3 = Vector3.ZERO
	var to: Vector3 = Vector3.ZERO
	var t: float = 1.0
	var yaw: float = 0.0
	var from_yaw: float = 0.0


## A secondary wobble spring on a bone's tip (world space).
class Swing:
	var x: Vector3 = Vector3.ZERO
	var v: Vector3 = Vector3.ZERO
	var length: float = 0.12
	var init: bool = false
	var has_prev: bool = false
	var prev_anchor: Vector3 = Vector3.ZERO


var _bones: Dictionary[StringName, int] = {}
var _ok: bool = false
## Read through a variable: `FEEL.walk_speed` would be fixed when the script is compiled.
var _feel: FeelConfig = FEEL
var _plush: bool = false
var _elbows: Array[int] = [-1, -1]
var _elbow_bend: Array[float] = [0.0, 0.0]
var _punch: PunchComponent
var _ragdoll: RagdollComponent
var _carry: CarryComponent
## Ragdoll parts by name, and where they sit (ragdoll-local) at the moment it starts.
var _parts: Dictionary[StringName, RigidBody3D] = {}
var _part_rest: Dictionary[StringName, Vector3] = {}
## The model's place under the body when standing.
var _model_rest: Transform3D = Transform3D.IDENTITY
var _was_ragdoll: bool = false

## Rest pose in model space (the model's own frame, feet at y 0, front -Z).
var _rest_head: Dictionary[StringName, Vector3] = {}
var _rest_q: Dictionary[StringName, Quaternion] = {}
var _rest_local: Dictionary[StringName, Transform3D] = {}
var _masses: Dictionary[StringName, Mass] = {}
var _feet: Array[Foot] = [Foot.new(), Foot.new()]
var _swings: Dictionary[StringName, Swing] = {}
var _fresh: bool = true

## Gait and pose state (the page's C.*).
var _gph: float = 0.0
var _gw: float = 0.0
var _gr: float = 0.0
var _g_tw: float = 0.0
var _g_roll: float = 0.0
var _g_bob: float = 0.0
var _g_arm: float = 0.0
var _g_sway: float = 0.0
var _twist: float = 0.0
var _roll: float = 0.0
var _air: bool = false
var _prev_vel: Vector3 = Vector3.ZERO
var _torso_pos: Vector3 = Vector3.ZERO
var _torso_q: Quaternion = Quaternion.IDENTITY
var _punch_age: float = -1.0
var _punch_side: float = 1.0
var _was_punching: bool = false
var _carry_env: float = 0.0
var _throw_age: float = -1.0
var _held: bool = false


func _ready() -> void:
	if motion == null:
		motion = ModelMotion.new()
	if not is_instance_valid(body) or not is_instance_valid(skeleton):
		push_warning("ModelAnimator: body or skeleton missing, no animation")
		return
	_plush = skeleton.find_bone(&"Torso") < 0 and skeleton.find_bone(&"Body") >= 0
	if _plush:
		for side: int in [L, R]:
			_elbows[side] = skeleton.find_bone(PLUSH_ELBOWS[side])
			if _elbows[side] < 0:
				push_warning("ModelAnimator: bone %s missing, no animation" % PLUSH_ELBOWS[side])
				return
	for bone: StringName in BONE_ORDER:
		if _plush and not PLUSH_BONES.has(bone):
			continue
		var index: int = skeleton.find_bone(PLUSH_BONES[bone] if _plush else bone)
		if index < 0:
			push_warning("ModelAnimator: bone %s missing, no animation" % bone)
			return
		_bones[bone] = index
	_punch = body.get_node_or_null("Punch") as PunchComponent
	_carry = body.get_node_or_null("Carry") as CarryComponent
	_ragdoll = body.get_node_or_null("Ragdoll") as RagdollComponent
	if is_instance_valid(_ragdoll):
		var rest: Variant = _ragdoll.get("_rest_positions")
		var index: int = 0
		for child: Node in _ragdoll.get_children():
			if child is RigidBody3D:
				_parts[StringName(child.name)] = child as RigidBody3D
				if rest is Array and index < (rest as Array).size():
					_part_rest[StringName(child.name)] = (rest as Array)[index]
				index += 1
	var model := get_parent() as Node3D
	if model == null:
		push_warning("ModelAnimator: not under a model node, no animation")
		return
	_model_rest = model.transform
	_read_rest(model)
	_ok = true
	if not EventBus.entity_damaged.is_connected(_on_damaged):
		EventBus.entity_damaged.connect(_on_damaged)


func _exit_tree() -> void:
	if EventBus.entity_damaged.is_connected(_on_damaged):
		EventBus.entity_damaged.disconnect(_on_damaged)


## Rest pose and spring sizes, measured on this model (the page measured the same on its six-part
## model): the arm and foot masses sit at the farthest skin vertex their bone moves.
func _read_rest(model: Node3D) -> void:
	var skel_in_model: Transform3D = model.global_transform.affine_inverse() * skeleton.global_transform
	if not model.is_inside_tree() or not skeleton.is_inside_tree():
		skel_in_model = Transform3D.IDENTITY
	for bone: StringName in BONE_ORDER:
		if not _bones.has(bone):
			continue
		var g: Transform3D = skel_in_model * skeleton.get_bone_global_rest(_bones[bone])
		_rest_head[bone] = g.origin
		_rest_q[bone] = g.basis.orthonormalized().get_rotation_quaternion()
		_rest_local[bone] = skeleton.get_bone_rest(_bones[bone])
	var tips: Dictionary[StringName, Vector3] = _farthest_skin(skel_in_model, [&"Hand_L", &"Hand_R", &"Foot_L", &"Foot_R"])
	var torso := Mass.new()
	torso.length = 0.62
	_masses[&"Torso"] = torso
	var head := Mass.new()
	head.length = 0.3
	head.anchor = _rest_head[&"Head"]
	head.lim = 0.38
	_masses[&"Head"] = head
	for side: int in [L, R]:
		var s: String = "L" if side == L else "R"
		var hand := Mass.new()
		var hb := StringName("Hand_" + s)
		hand.anchor = _rest_head[hb]
		var tip: Vector3 = tips.get(hb, hand.anchor + Vector3(-0.35 if side == L else 0.35, -0.15, 0.0)) - hand.anchor
		if _plush:
			var fore: Transform3D = skel_in_model * skeleton.get_bone_global_rest(_elbows[side])
			tip = fore.origin + fore.basis.y.normalized() * PLUSH_FOREARM - hand.anchor
		hand.length = maxf(0.1, tip.length())
		hand.rest = tip.normalized()
		hand.side = -1.0 if side == L else 1.0
		hand.lim = 1.0
		_masses[hb] = hand
		var fb := StringName("Foot_" + s)
		var foot := Mass.new()
		foot.anchor = _rest_head[fb]
		var ftip: Vector3 = tips.get(fb, foot.anchor + Vector3(0.0, -0.08, -0.12)) - foot.anchor
		if _plush:
			ftip = Vector3(0.0, -foot.anchor.y, 0.0)
		foot.length = maxf(0.05, ftip.length())
		foot.rest = ftip.normalized()
		foot.lim = 0.55
		_masses[fb] = foot
		_feet[side].home = _rest_head[fb]
	for bone: StringName in SWING_BONES:
		if not _bones.has(bone):
			continue
		var sw := Swing.new()
		var child: StringName = {&"Torso_Spine": &"Torso_Chest", &"Torso_Chest": &"Head"}.get(bone, &"")
		sw.length = _rest_head[child].distance_to(_rest_head[bone]) if child != &"" else 0.12
		sw.length = maxf(0.05, sw.length)
		_swings[bone] = sw


## Farthest vertex (model space) mostly weighted to each of `wanted`, from that bone's rest head.
func _farthest_skin(skel_in_model: Transform3D, wanted: Array[StringName]) -> Dictionary[StringName, Vector3]:
	var out: Dictionary[StringName, Vector3] = {}
	var best: Dictionary[StringName, float] = {}
	for node: Node in skeleton.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null or mi.skin == null:
			continue
		var to_model: Transform3D = skel_in_model * (skeleton.global_transform.affine_inverse() * mi.global_transform) \
			if mi.is_inside_tree() and skeleton.is_inside_tree() else skel_in_model
		var bind_bone: Array[StringName] = []
		for i: int in mi.skin.get_bind_count():
			var bone_name: StringName = mi.skin.get_bind_name(i)
			if bone_name == &"":
				bone_name = StringName(skeleton.get_bone_name(mi.skin.get_bind_bone(i)))
			bind_bone.append(bone_name)
		for surface: int in mi.mesh.get_surface_count():
			var arrays: Array = mi.mesh.surface_get_arrays(surface)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: Variant = arrays[Mesh.ARRAY_BONES]
			var weights: Variant = arrays[Mesh.ARRAY_WEIGHTS]
			if not (bones is PackedInt32Array) or not (weights is PackedFloat32Array) or verts.is_empty():
				continue
			var per: int = (bones as PackedInt32Array).size() / verts.size()
			for i: int in verts.size():
				for j: int in per:
					var w: float = (weights as PackedFloat32Array)[i * per + j]
					if w <= 0.5:
						continue
					var b: int = (bones as PackedInt32Array)[i * per + j]
					if b < 0 or b >= bind_bone.size() or not wanted.has(bind_bone[b]):
						continue
					var p: Vector3 = to_model * verts[i]
					var d: float = p.distance_squared_to(_rest_head[bind_bone[b]])
					if d > best.get(bind_bone[b], -1.0):
						best[bind_bone[b]] = d
						out[bind_bone[b]] = p
	return out


## A hit throws the victim's soft parts away from the attacker, harder for bigger hits.
func _on_damaged(entity: Node3D, damage: float, _stun: float, source: Node3D, _weapon_id: StringName) -> void:
	if not _ok or entity != body or not is_finite(damage) or not is_instance_valid(body):
		return
	var away: Vector3 = -_fwd(_yaw())
	if is_instance_valid(source) and source.is_inside_tree():
		var d: Vector3 = body.global_position - source.global_position
		d.y = 0.0
		if d.length() > 0.01:
			away = d.normalized()
	var strength: float = clampf(damage / 60.0, 0.25, 1.5) * motion.flinch_strength
	for n: StringName in _masses:
		_masses[n].v += away * strength + Vector3.UP * strength * 0.3


func _process(delta: float) -> void:
	if not _ok or not is_instance_valid(body) or not is_instance_valid(skeleton) or not body.is_inside_tree():
		return
	var dt: float = clampf(delta, 0.0, 0.05)
	if dt <= 0.0:
		return
	if _ragdoll_active():
		_follow_ragdoll()
		return
	if _was_ragdoll:
		_leave_ragdoll()
	if _fresh:
		_reset_masses()
		_fresh = false
	_stand_step(dt)
	_pose_skin(dt)


func _ragdoll_active() -> bool:
	return is_instance_valid(_ragdoll) and _ragdoll.get_physics_body() != null and _parts.has(&"Torso")


# ---- the page's spring maths --------------------------------------------------------------------

func _k(v: float) -> float:
	return 8.0 * pow(1.055, v)  # 0..100 -> stiffness 8..1700


func _zeta() -> float:
	return 1.0 - motion.bounce / 100.0 * 0.92


func _frame() -> Transform3D:
	return (get_parent() as Node3D).global_transform


func _yaw() -> float:
	var f: Vector3 = -_frame().basis.z
	return atan2(-f.x, -f.z)


static func _fwd(yaw: float) -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


static func _q_yaw(yaw: float) -> Quaternion:
	return Quaternion(Vector3.UP, yaw)


static func _arc(from: Vector3, to: Vector3) -> Quaternion:
	var a: Vector3 = from.normalized()
	var b: Vector3 = to.normalized()
	if a.dot(b) > 0.999999:
		return Quaternion.IDENTITY
	if a.dot(b) < -0.999999:
		var axis: Vector3 = a.cross(Vector3.RIGHT)
		if axis.length_squared() < 1e-6:
			axis = a.cross(Vector3.UP)
		return Quaternion(axis.normalized(), PI)
	return Quaternion(a, b)


func _anchor_world(m: Mass) -> Vector3:
	return _torso_pos + _torso_q * (m.anchor + m.extra)


func _reset_masses() -> void:
	var yaw: float = _yaw()
	_torso_pos = _frame().origin
	_torso_q = _q_yaw(yaw)
	for n: StringName in _masses:
		var m: Mass = _masses[n]
		var a: Vector3 = _torso_pos if n == &"Torso" else _anchor_world(m)
		m.x = a + _torso_q * m.rest * m.length
		m.v = Vector3.ZERO
	for side: int in [L, R]:
		var f: Foot = _feet[side]
		f.plant = _torso_pos + _q_yaw(yaw) * Vector3(f.home.x, 0.0, f.home.z)
		f.t = 1.0
		f.yaw = yaw
	for n: StringName in _swings:
		_swings[n].init = false
		_swings[n].has_prev = false
	_prev_vel = Vector3.ZERO


## stepMass: a damped spring towards `target`, gravity pulling by `sag`, kept `length` from the anchor,
## within `lim` of its rest direction (a soft socket) and above the ground. Run at 240 Hz.
func _step_mass(m: Mass, anchor: Vector3, target: Vector3, kk: float, dt: float, sag: float, ground_y: float) -> void:
	var c: float = 2.0 * _zeta() * sqrt(kk)
	var steps: int = clampi(ceili(dt / SUBSTEP), 1, 20)
	var h: float = dt / steps
	for _i: int in steps:
		var a: Vector3 = (target - m.x) * kk - m.v * c
		a.y -= GRAVITY * sag
		m.v += a * h
		m.x += m.v * h
		var d: Vector3 = m.x - anchor
		var len: float = d.length()
		if len > 1e-6:
			d /= len
			m.x = anchor + d * m.length
			m.v -= d * m.v.dot(d)
		if m.lim > 0.0:
			var rest_w: Vector3 = (_torso_q * m.rest).normalized()
			var dir: Vector3 = (m.x - anchor).normalized()
			var ang: float = rest_w.angle_to(dir)
			if ang > m.lim:
				var ax: Vector3 = rest_w.cross(dir)
				if ax.length_squared() < 1e-10:
					ax = _torso_q * Vector3.RIGHT
				ax = ax.normalized()
				dir = rest_w.rotated(ax, m.lim)
				m.x = anchor + dir * m.length
				var out: float = m.v.dot(ax.cross(rest_w).normalized())
				if out > 0.0:
					m.v *= 0.4
		if m.x.y < ground_y + 0.03:
			m.x.y = ground_y + 0.03
			if m.v.y < 0.0:
				m.v.y = 0.0
			m.v.x *= 0.9
			m.v.z *= 0.9
	if not m.x.is_finite() or not m.v.is_finite():
		m.x = anchor + _torso_q * m.rest * m.length
		m.v = Vector3.ZERO


# ---- standStep --------------------------------------------------------------------------------

func _stand_step(dt: float) -> void:
	var frame: Transform3D = _frame()
	var pos: Vector3 = frame.origin
	var yaw: float = _yaw()
	var vel: Vector3 = body.velocity if body.velocity.is_finite() else Vector3.ZERO
	var hv := Vector3(vel.x, 0.0, vel.z)
	var sp: float = minf(hv.length(), 30.0)
	var air: bool = not body.is_on_floor()
	# Jumping throws the soft parts down; landing drops them and pitches the body forward.
	if air and not _air:
		for n: StringName in _masses:
			_masses[n].v.y -= 1.5
	elif _air and not air:
		for n: StringName in _masses:
			if n != &"Torso":
				_masses[n].v.y -= 2.5
		_masses[&"Torso"].v += _fwd(yaw) * 0.8
	_air = air
	var walk: float = maxf(0.1, _feel.walk_speed)
	var run: float = maxf(walk + 0.1, _feel.run_speed)

	# Gait from the real footsteps: 0..pi while the left foot swings, pi..2pi while the right one does.
	var fl: Foot = _feet[L]
	var fr: Foot = _feet[R]
	if fl.t < 1.0 and (fr.t >= 1.0 or fl.t <= fr.t):
		_gph = PI * fl.t
	elif fr.t < 1.0:
		_gph = PI + PI * fr.t
	var on_ground: float = 0.0 if air else 1.0
	var gr: float = on_ground * _ease((sp - walk) / (run - walk))
	var gw: float = on_ground * minf(1.0, sp / walk) * (1.0 - gr)
	_gw = gw
	_gr = gr
	var sm: float = minf(1.0, dt * 35.0)
	_g_tw += (-cos(_gph) * (0.07 * gw + 0.3 * gr) * motion.body_sway - _g_tw) * sm
	_g_roll += (-sin(_gph) * (0.1 * gw + 0.05 * gr) * motion.body_sway - _g_roll) * sm
	_g_bob += (absf(sin(_gph)) * (0.014 * gw + 0.05 * gr) * motion.body_bob - _g_bob) * sm
	_g_arm += (cos(_gph) * (0.32 * gw + 0.95 * gr) * motion.arm_swing - _g_arm) * sm
	_g_sway += (sin(_gph) * 0.025 * gw * motion.body_sway - _g_sway) * sm
	_update_punch(dt)
	var ps: Dictionary = _punch_shape(_punch_age)
	var env: float = float(ps.env)
	_twist = _punch_side * float(ps.tw) + _g_tw * (1.0 - env)
	_roll = _g_roll * (1.0 - env)
	_update_carry(dt)

	# Torso: an inverted pendulum from the feet, leaning a little into the run.
	var fwd: Vector3 = _fwd(yaw)
	var prev_pos: Vector3 = _torso_pos
	_torso_pos = pos + fwd * float(ps.reach) * 0.5 + Vector3(cos(yaw), 0.0, -sin(yaw)) * _g_sway + Vector3.UP * _g_bob
	# The parts travel with the body; only braking and turning throw them, never backward while running.
	var dl: Vector3 = _torso_pos - prev_pos
	var acc: Vector3 = (hv - _prev_vel) / dt
	_prev_vel = hv
	var kick: Vector3 = acc * (-dt * 0.5)
	var back: float = kick.dot(fwd)
	if back < 0.0:
		kick -= fwd * back
	if dl.length_squared() < 0.25:
		for n: StringName in [&"Torso", &"Head", &"Hand_L", &"Hand_R"]:
			_masses[n].x += dl
			_masses[n].v += kick
	var ground_y: float = pos.y
	var t_mass: Mass = _masses[&"Torso"]
	var lean: Vector3 = fwd * ((gw * 0.03 + gr * 0.24) * motion.run_lean + float(ps.lean))
	var t_target: Vector3 = _torso_pos + (Vector3.UP + lean).normalized() * t_mass.length
	_step_mass(t_mass, _torso_pos, t_target, _k(motion.body_stiffness), dt, 0.0, ground_y - 10.0)
	var tdir: Vector3 = (t_mass.x - _torso_pos).normalized()
	if tdir.y < 0.64:  # never folds past ~50 degrees
		tdir.y = 0.64
		tdir = tdir.normalized()
		t_mass.x = _torso_pos + tdir * t_mass.length
	if sp > 0.5:  # never leans back while moving
		var b: float = tdir.dot(fwd)
		if b < 0.0:
			tdir = (tdir - fwd * b).normalized()
			t_mass.x = _torso_pos + tdir * t_mass.length
			var vb: float = t_mass.v.dot(fwd)
			if vb < 0.0:
				t_mass.v -= fwd * vb
	_torso_q = (_arc(Vector3.UP, tdir) * _q_yaw(yaw + _twist) * Quaternion(Vector3.BACK, _roll)).normalized()

	# Head: up from the neck, sagging a little.
	var hm: Mass = _masses[&"Head"]
	var ha: Vector3 = _anchor_world(hm)
	_step_mass(hm, ha, ha + _torso_q * Vector3.UP * hm.length, _k(motion.head_stiffness), dt, motion.droop / 100.0 * 0.5, ground_y)

	# Arms: keep the model's own pose standing, swing opposite the feet, punch forward.
	for side: int in [L, R]:
		_step_hand(side, dt, ps, gw, gr, ground_y)

	# Feet: planted on the ground, step when they fall behind; dangle in the air.
	for side: int in [L, R]:
		_step_foot(side, dt, pos, yaw, hv, sp, ground_y)


func _step_hand(side: int, dt: float, ps: Dictionary, gw: float, gr: float, ground_y: float) -> void:
	var n: StringName = &"Hand_L" if side == L else &"Hand_R"
	var m: Mass = _masses[n]
	var s: float = m.side
	var a: Vector3 = _anchor_world(m)
	var hang: Vector3 = m.rest.rotated(Vector3.BACK, -s * deg_to_rad(motion.arm_hang)) if _plush else m.rest
	var t: Vector3 = Quaternion(Vector3.RIGHT, (1.0 if s < 0.0 else -1.0) * _g_arm) * hang
	if _air:
		t = Quaternion(Vector3.BACK, s * 0.8) * t
	var kk: float = _k(motion.arm_stiffness) * (1.0 + gw + gr * 3.0)
	var env: float = float(ps.env)
	var mine: bool = _punch_age >= 0.0 and (s < 0.0) == (_punch_side < 0.0)
	if _punch_age >= 0.0:
		var aim: Vector3
		if mine:  # chambered by the chest, then thrown straight ahead
			var cock := Vector3(s * 0.15, -0.4, -0.55).normalized()
			var jab := Vector3(s * 0.1, -0.06, -1.0).normalized()
			aim = cock.lerp(jab, _ease((float(ps.r) + 1.0) * 0.5)).normalized()
		else:  # the other arm comes up as a guard
			aim = Vector3(s * 0.2, -0.7, -0.4).normalized()
		t = t.normalized().lerp(aim, env).normalized()
		if mine:
			kk = maxf(kk, 2500.0)
			m.lim = 2.6
		else:
			kk *= 1.5
	if not mine:
		m.lim = 2.6 if _plush and _carry_env > 0.05 else 1.5
	if _plush:
		_bend_elbow(side, dt, ps, gr, mine)
	# Carrying (game only): both arms over the head; letting go throws them forward.
	var up := Vector3(s * 0.25, 1.0, -0.2).normalized()
	t = t.normalized().slerp(up, _carry_env)
	if _throw_age >= 0.0:
		t = up.slerp(Vector3(s * 0.1, -0.1, -1.0).normalized(), _ease(_throw_age / 0.25))
	var target: Vector3 = _torso_q * t.normalized() * m.length + a
	# The punching shoulder moves forward with the reach.
	m.extra = Vector3(0.0, 0.0, -float(ps.reach) * 0.6) if mine else Vector3.ZERO
	var a2: Vector3 = _anchor_world(m)
	target += a2 - a
	target.y += GRAVITY * (motion.droop / 100.0) / kk  # aim up by the sag, so at rest the arm keeps the model's angle
	_step_mass(m, a2, target, kk, dt, motion.droop / 100.0, ground_y)
	if mine:  # the body carries the punching arm: no lag, no whip
		m.x = m.x.lerp(target, env)
		m.x = a2 + (m.x - a2).normalized() * m.length
		m.v *= 1.0 - env


## Plush elbows: loose when standing, folded when running, cocked before a punch and straight when it lands.
func _bend_elbow(side: int, dt: float, ps: Dictionary, gr: float, mine: bool) -> void:
	var bend: float = deg_to_rad(lerpf(motion.elbow_idle, motion.elbow_run, gr))
	if _air:
		bend = 0.5
	if _punch_age >= 0.0:
		var punch: float = lerpf(deg_to_rad(motion.elbow_punch), 0.0, _ease((float(ps.r) + 1.0) * 0.5)) if mine else 1.5
		bend = lerpf(bend, punch, float(ps.env))
	bend = lerpf(bend, 0.25, _carry_env)
	if _throw_age >= 0.0:
		bend = 0.1
	_elbow_bend[side] += (bend - _elbow_bend[side]) * minf(1.0, dt * (45.0 if mine else 16.0))


func _step_foot(side: int, dt: float, pos: Vector3, yaw: float, hv: Vector3, sp: float, ground_y: float) -> void:
	var f: Foot = _feet[side]
	var m: Mass = _masses[&"Foot_L" if side == L else &"Foot_R"]
	var home: Vector3 = pos + _q_yaw(yaw) * Vector3(f.home.x, 0.0, f.home.z) + hv * 0.05
	home.y = ground_y
	if _air:
		var a: Vector3 = _anchor_world(m)
		_step_mass(m, a, a + _torso_q * m.rest * m.length, _k(motion.arm_stiffness), dt, motion.droop / 100.0, ground_y - 10.0)
		f.plant = m.x
		f.t = 1.0
		f.yaw = yaw
		return
	var other: Foot = _feet[R if side == L else L]
	var step_time: float = (0.2 - _gr * 0.07) * motion.step_time
	var lift: float = (0.04 + _gr * 0.07) * motion.step_height
	var gap: float = Vector3(f.plant.x, ground_y, f.plant.z).distance_to(home)
	# A planted foot never trails too far: it slides after the body instead of detaching.
	var max_trail: float = 0.3 + _gr * 0.18
	if f.t >= 1.0 and gap > max_trail:
		f.plant = home + (Vector3(f.plant.x, ground_y, f.plant.z) - home).normalized() * max_trail
		gap = max_trail
	var thr: float = 0.05 if sp < 0.5 else 0.16 + _gw * 0.04 + _gr * 0.14 + (0.0 if side == L else 0.02)
	if f.t >= 1.0 and ((other.t >= 1.0 and gap > thr) or gap > 0.28 + _gr * 0.2):
		f.from = Vector3(f.plant.x, ground_y, f.plant.z)
		f.to = home
		f.t = 0.0
		f.from_yaw = f.yaw
	if f.t < 1.0:
		f.to = f.to.lerp(home, 0.2)
		f.t = minf(1.0, f.t + dt / step_time)
		var e: float = f.t * f.t * (3.0 - 2.0 * f.t)
		f.plant = f.from.lerp(f.to, e)
		f.plant.y = ground_y + sin(PI * f.t) * lift
		f.yaw = f.from_yaw + angle_difference(f.from_yaw, yaw) * e
	else:
		f.plant.y = ground_y


func _update_punch(dt: float) -> void:
	var punching: bool = is_instance_valid(_punch) and _punch.is_punching()
	if punching and not _was_punching:
		_punch_age = 0.0
		_punch_side = -_punch_side
	_was_punching = punching
	if _punch_age >= 0.0:
		_punch_age += dt
		if _punch_age > maxf(0.05, _feel.punch_duration_seconds) * motion.punch_slowdown:
			_punch_age = -1.0


func _update_carry(dt: float) -> void:
	var holding: bool = is_instance_valid(_carry) and is_instance_valid(_carry.held_body())
	if _held and not holding:
		_throw_age = 0.0
	_held = holding
	_carry_env += ((1.0 if holding else 0.0) - _carry_env) * minf(1.0, dt * 14.0)
	if _throw_age >= 0.0:
		_throw_age += dt
		if _throw_age > 0.25:
			_throw_age = -1.0


## The page's punchShape: tw body turn (+ = punching shoulder forward), r arm reach (-1 back, +1
## thrown), env how much the punch overrides the gait, lean and reach in metres.
func _punch_shape(t: float) -> Dictionary:
	if t < 0.0:
		return {"tw": 0.0, "r": 0.0, "env": 0.0, "lean": 0.0, "reach": 0.0}
	var a: float = motion.punch_size
	var w: float = maxf(0.01, _feel.punch_windup_seconds) * motion.punch_slowdown
	var strike_end: float = w + maxf(0.01, _feel.punch_hit_seconds) * motion.punch_slowdown
	var total: float = maxf(strike_end + 0.01, _feel.punch_duration_seconds * motion.punch_slowdown)
	if t < w:
		var e: float = _ease(t / w)
		return {"tw": -a * e, "r": -e, "env": e, "lean": -0.06 * a * e, "reach": -0.03 * a * e}
	if t < strike_end:
		var e: float = _ease((t - w) / (strike_end - w))
		return {"tw": -a + 1.9 * a * e, "r": -1.0 + 2.0 * e, "env": 1.0, "lean": -0.06 * a + 0.3 * a * e,
			"reach": -0.03 * a + 0.17 * a * e}
	var e: float = _ease((t - strike_end) / (total - strike_end))
	var h: float = minf(1.0, e * 1.6)  # hold the extended pose a moment
	return {"tw": 0.9 * a * (1.0 - e), "r": 1.0 - e * 0.4, "env": 1.0 - e, "lean": 0.24 * a * (1.0 - e),
		"reach": 0.14 * a * (1.0 - h * h)}


# ---- poseSkin: world transforms for every bone, then local poses ------------------------------

## The page's `orient`: turn a part so its rest tip direction (under `base`) points at its mass.
func _orient(m: Mass, anchor: Vector3, base: Quaternion) -> Quaternion:
	var rest_w: Vector3 = base * m.rest
	return (_arc(rest_w, m.x - anchor) * base).normalized()


func _pose_skin(dt: float) -> void:
	var world: Dictionary[StringName, Transform3D] = {}
	var delta: Dictionary[StringName, Quaternion] = {}
	for n: StringName in BONE_ORDER:
		if not _bones.has(n):
			continue
		var pos: Vector3
		var q: Quaternion
		var parent: StringName = _parent_of(n)
		match n:
			&"Torso":
				q = _torso_q * _rest_q[n]
				pos = _torso_pos + _torso_q * _rest_head[n]
			&"Foot_L", &"Foot_R":
				var side: int = L if n == &"Foot_L" else R
				var f: Foot = _feet[side]
				var m: Mass = _masses[n]
				if _air:
					var a: Vector3 = _anchor_world(m)
					q = _orient(m, a, _torso_q) * _rest_q[n]
					pos = a
				elif _plush:
					# A short leg turns at the hip towards its footprint; the rest of the stride slides a little.
					var hip: Vector3 = world[parent] * _rest_local[n].origin
					var to: Vector3 = Vector3(f.plant.x - hip.x, 0.0, f.plant.z - hip.z)
					# Footprints trail the body; centre the stride under the hip so the legs scissor.
					var going := Vector3(_prev_vel.x, 0.0, _prev_vel.z)
					if going.length() > 0.5:
						to += going.normalized() * (0.12 * _gw + 0.24 * _gr)
					var out: float = to.length()
					var turn: float = minf(atan2(out, f.home.y), deg_to_rad(motion.leg_swing))
					var swing := Quaternion.IDENTITY
					if out > 0.001:
						swing = Quaternion(Vector3.DOWN.cross(to / out).normalized(), turn)
					q = swing * _q_yaw(f.yaw) * _rest_q[n]
					pos = hip + to.limit_length(clampf(out - f.home.y * tan(turn), 0.0, 0.05))
					pos.y = lerpf(hip.y, f.plant.y + f.home.y, 0.6) + sin(turn) * 0.04
				else:
					q = _q_yaw(f.yaw) * _rest_q[n]
					pos = Vector3(f.plant.x, f.plant.y + f.home.y, f.plant.z)
			&"Head", &"Hand_L", &"Hand_R":
				var m: Mass = _masses[n]
				pos = world[parent] * _rest_local[n].origin
				if m.extra != Vector3.ZERO:
					pos += _torso_q * m.extra
				var base: Quaternion = _torso_q
				if n == &"Head":
					base = _q_yaw(-_twist * 0.6) * _torso_q
				q = _orient(m, _anchor_world(m), base) * _rest_q[n]
				if delta.has(parent):
					q = delta[parent] * q
				if _plush and n != &"Head":
					# Half of the elbow's bend goes back into the shoulder, so the paw stays on its path.
					var elbow: int = L if n == &"Hand_L" else R
					var hinge: Vector3 = skeleton.get_bone_rest(_elbows[elbow]).basis.x.normalized()
					q = q.normalized() * Quaternion(hinge, -0.45 * _elbow_bend[elbow])
			_:  # Torso_Spine, Torso_Chest, Head_Top: ride the parent and wobble on their own spring
				var w: Transform3D = world[parent] * _rest_local[n]
				pos = w.origin
				q = w.basis.orthonormalized().get_rotation_quaternion()
				var held: bool = false
				var d: Quaternion = _swing(n, pos, q, dt) if not held else Quaternion.IDENTITY
				q = d * q
				delta[n] = d * delta.get(parent, Quaternion.IDENTITY)
		world[n] = Transform3D(Basis(q.normalized()), pos)
	var skel_inv: Transform3D = skeleton.global_transform.affine_inverse()
	for n: StringName in BONE_ORDER:
		if not _bones.has(n):
			continue
		var parent: StringName = _parent_of(n)
		var local: Transform3D = (skel_inv * world[n]) if parent == &"" else world[parent].affine_inverse() * world[n]
		if not local.is_finite():
			continue
		skeleton.set_bone_pose_position(_bones[n], local.origin)
		skeleton.set_bone_pose_rotation(_bones[n], local.basis.orthonormalized().get_rotation_quaternion())
	if _plush:
		_pose_elbows()


func _pose_elbows() -> void:
	for side: int in [L, R]:
		var rest: Quaternion = skeleton.get_bone_rest(_elbows[side]).basis.get_rotation_quaternion()
		skeleton.set_bone_pose_rotation(_elbows[side], (rest * Quaternion(Vector3.RIGHT, _elbow_bend[side])).normalized())


func _parent_of(n: StringName) -> StringName:
	if _plush:
		return &"" if n == &"Torso" else &"Torso"
	match n:
		&"Torso":
			return &""
		&"Torso_Spine", &"Foot_L", &"Foot_R":
			return &"Torso"
		&"Torso_Chest":
			return &"Torso_Spine"
		&"Head", &"Hand_L", &"Hand_R":
			return &"Torso_Chest"
		&"Head_Top":
			return &"Head"
	return &""


## The page's `swing`: a spring on the bone's tip that lags its motion; returns the turn to add
## (at most 0.6 rad). Torso bones are stiffer than the head's.
func _swing(n: StringName, anchor: Vector3, q: Quaternion, dt: float) -> Quaternion:
	var sp: Swing = _swings[n]
	var tip: Vector3 = anchor + q * Vector3(0.0, sp.length, 0.0)
	if not sp.init:
		sp.x = tip
		sp.v = Vector3.ZERO
		sp.init = true
	elif sp.has_prev:
		var dl: Vector3 = anchor - sp.prev_anchor
		if dl.length_squared() < 0.25:
			sp.x += dl
	sp.prev_anchor = anchor
	sp.has_prev = true
	var kk: float = _k(motion.body_stiffness) * 2.5 if n != &"Head_Top" else _k(motion.head_stiffness) * 1.5
	var c: float = 2.0 * _zeta() * sqrt(kk)
	var steps: int = clampi(ceili(dt / SUBSTEP), 1, 120)
	var h: float = dt / steps
	for _i: int in steps:
		var a: Vector3 = (tip - sp.x) * kk - sp.v * c
		sp.v += a * h
		sp.x += sp.v * h
		var d: Vector3 = sp.x - anchor
		var len: float = d.length()
		if len > 1e-6:
			d /= len
			sp.x = anchor + d * sp.length
			sp.v -= d * sp.v.dot(d)
	if not sp.x.is_finite():
		sp.init = false
		return Quaternion.IDENTITY
	var rd: Vector3 = (tip - anchor).normalized()
	var cd: Vector3 = (sp.x - anchor).normalized()
	var full: Quaternion = _arc(rd, cd)
	var ang: float = rd.angle_to(cd)
	return Quaternion.IDENTITY.slerp(full, 0.6 / ang) if ang > 0.6 else full


# ---- knocked down: ride the ragdoll (unchanged) -------------------------------------------------

## Knocked down: the whole model rides the ragdoll's torso, and head, arms and feet take the
## turns of their ragdoll parts, so the character itself is seen flying and tumbling.
func _follow_ragdoll() -> void:
	var model := get_parent() as Node3D
	var pelvis: RigidBody3D = _parts[&"Torso"]
	if model == null or not is_instance_valid(pelvis) or not pelvis.global_transform.is_finite():
		return
	if not _was_ragdoll:
		_was_ragdoll = true
		model.top_level = true
		_punch_age = -1.0
	var pelvis_rest: Vector3 = _part_rest.get(&"Torso", Vector3.ZERO)
	# Ragdoll-local rest space -> model space: the model stands on its feet, 0.59 m below the body centre.
	model.global_transform = pelvis.global_transform * Transform3D(Basis.IDENTITY, -pelvis_rest + Vector3(0.0, -FEET_Y_OFFSET, 0.0))
	var inv: Quaternion = pelvis.global_basis.orthonormalized().get_rotation_quaternion().inverse()
	_pose(&"Torso", Vector3.ZERO, Quaternion.IDENTITY)
	for bone_name: StringName in SWING_BONES:
		if _bones.has(bone_name):
			_pose(bone_name, Vector3.ZERO, Quaternion.IDENTITY)
	if _plush:
		_elbow_bend = [0.4, 0.4]
		_pose_elbows()
	_pose(&"Head", Vector3.ZERO, _relative(inv, &"Head"))
	_apply(_hand(L), Vector3.ZERO, _relative(inv, &"LeftArm"))
	_apply(_hand(R), Vector3.ZERO, _relative(inv, &"RightArm"))
	for side: int in [L, R]:
		var leg: StringName = &"LeftLeg" if side == L else &"RightLeg"
		var bone: int = _bones[&"Foot_L" if side == L else &"Foot_R"]
		if _plush:  # the bone starts at the hip
			_apply(bone, Vector3.ZERO, _relative(inv, leg))
			continue
		var foot: Vector3 = skeleton.get_bone_global_rest(bone).origin
		# The leg turns about its hip joint (ragdoll_comp: 0.18 of the height below the centre).
		var hip := Vector3(foot.x, FEET_Y_OFFSET - 0.18 * 1.18, foot.z)
		var moved: Vector3 = hip + _relative(inv, leg) * (foot - hip)
		_apply(bone, moved - foot, Quaternion.IDENTITY)


func _relative(pelvis_inverse: Quaternion, part_name: StringName) -> Quaternion:
	var part: RigidBody3D = _parts.get(part_name)
	if not is_instance_valid(part):
		return Quaternion.IDENTITY
	return (pelvis_inverse * part.global_basis.orthonormalized().get_rotation_quaternion()).normalized()


func _leave_ragdoll() -> void:
	_was_ragdoll = false
	var model := get_parent() as Node3D
	if model != null:
		model.top_level = false
		model.transform = _model_rest
	_fresh = true


func _pose(bone_name: StringName, offset: Vector3, rotation: Quaternion) -> void:
	_apply(_bones[bone_name], offset, rotation)


## Moves a bone by `offset` and turns it by `rotation` about its own joint, both given in model
## space (front -Z, up +Y), whatever the bone's rest orientation is.
func _apply(bone: int, offset: Vector3, rotation: Quaternion) -> void:
	var rest: Transform3D = skeleton.get_bone_rest(bone)
	var parent: int = skeleton.get_bone_parent(bone)
	var frame: Quaternion = Quaternion.IDENTITY
	if parent >= 0:
		frame = skeleton.get_bone_global_rest(parent).basis.get_rotation_quaternion()
	var to_parent: Quaternion = frame.inverse()
	skeleton.set_bone_pose_position(bone, rest.origin + to_parent * offset)
	var turn: Quaternion = (to_parent * rotation * frame).normalized()
	skeleton.set_bone_pose_rotation(bone, (turn * rest.basis.get_rotation_quaternion()).normalized())


func _hand(side: int) -> int:
	return _bones[&"Hand_L" if side == L else &"Hand_R"]


static func _ease(x: float) -> float:
	var v: float = clampf(x, 0.0, 1.0)
	return v * v * (3.0 - 2.0 * v)
