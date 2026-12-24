class_name SpazVisual
extends MeshInstance3D
## Draws all rigid parts of one character in a single draw call. The parts stay separate meshes with
## no skeleton or skin weights: they are joined at load, each vertex remembers its part, and the
## shader moves it with that part's rigid body (a 3 x 14 texel pose texture).

const SHADER: Shader = preload("res://assets/materials/spaz_parts.gdshader")
const ARMS: Array[int] = [SpazBody.Part.UPPER_ARM_L, SpazBody.Part.LOWER_ARM_L, SpazBody.Part.UPPER_ARM_R, SpazBody.Part.LOWER_ARM_R]
const THIGHS: Array[int] = [SpazBody.Part.UPPER_LEG_L, SpazBody.Part.UPPER_LEG_R]
const HIP: Vector3 = Vector3(0.08, -0.19, 0.0)  ## From the torso, low inside the belly
const LEG_END: Vector3 = Vector3(0.0, 0.0, 0.05)  ## Either end of a leg part
const HAND: Vector3 = Vector3(0.0, 0.0, -0.07)  ## On the lower arm (P:655)
const NECK: Vector3 = Vector3(0.0, -0.25, 0.0)  ## On the head (SpazBody J_NECK)
const BOUNDS: AABB = AABB(Vector3(-1.5, -1.5, -1.5), Vector3(3.0, 3.0, 3.0))

## Keeps showing the last pose (hitstop).
var hold: bool = false
## The parts are placed for every picture, not by physics (NetPuppet): drawn exactly where they are now.
var live: bool = false
## How far the left (x) and right (y) arm is thrown out in front, 0..1, over what the body's own arm does, and how far
## the trunk ducks on its legs, in metres. A player's own character shows a press with these before the server answers.
var reach: Vector2 = Vector2.ZERO
var duck: float = 0.0
## Breathing: how much wider and deeper the trunk is drawn (0 = as modelled).
var swell: float = 0.0
## Upper limb -> its two joints (SpazBody._limb_spans). These limbs are drawn from joint to joint and
## stretch when the soft joints are pulled apart, so an arm never floats beside its shoulder.
var spans: Dictionary[int, Array] = {}
## The model's trunk, one slice per SLICE metres from TRUNK_LOW up, torso space: half width, depth in
## front, depth behind. The arm bodies lie inside the fat trunks, so drawn arms slide out along it.
var trunk: PackedVector3Array = []
var pelvis_rest: Transform3D = Transform3D.IDENTITY
## How far outside its body a modelled foot stands.
var foot_out: float = 0.0
## How far behind their bodies a model's legs and feet are drawn while it stands (developer 2026-12-22).
## The original's pelvis hangs forward of the ball, and under the plush models' big bellies the legs then
## look stuck out in front. Only the drawing moves: feet set under the ball would prop a knocked-out body up.
var leg_back: float = 0.05
## How large a model's head is drawn (developer 2026-12-22), shrunk toward the neck so it stays on the body.
## The head body and its hits keep their size.
var head_scale: float = 0.9
var pelvis_sway: float = 1.0
## A held character part. The drawn hands reach for its two sides and the arms stretch like springs
## when they are too short (the plush arms are much shorter than the original's).
var grip_body: RigidBody3D
## Half the width the hands grip grip_body at.
var grip_width: float = 0.0
## The middle between the hands, in grip_body's space. Off its centre (a flag's foot) the hands are
## always drawn on it, with the elbows bent out when it is near.
var grip_at: Vector3 = Vector3.ZERO
## A gripping arm is drawn straight to the grip once it needs this share of its length or more;
## closer than that it bends as the physics does.
const GRIP_STRAIGHT: float = 0.9
## How far into the held part's side the drawn hand closes, as a share of grip_width.
const GRIP_CLOSE: float = 0.85
const SLICE: float = 0.05
## From the shoulder to the elbow of an arm thrown out in front (chest space), half the way to the fist.
const REACH_OUT: Vector3 = Vector3(0.0, 0.05, -0.27)
const DUCKS: Array[int] = [SpazBody.Part.HEAD, SpazBody.Part.TORSO, SpazBody.Part.PELVIS, SpazBody.Part.UPPER_ARM_L, SpazBody.Part.LOWER_ARM_L,
	SpazBody.Part.UPPER_ARM_R, SpazBody.Part.LOWER_ARM_R]
const TRUNK_LOW: float = -0.35
const SLICES: int = 13
const PELVIS_STILL: float = 0.6  ## Radians
const ARM_THICKNESS: float = 0.015  ## Well under half the arm, so that no gap shows beside the body
const ARM_SUNK: float = 0.02
# The arm parts as cut by ragdoll_parts.py, along their own z axis.
const ARM_TOP: float = 0.1  ## Height of the shoulder in the upper arm part
const ELBOW_TOP: float = 0.08  ## Height of the elbow in the lower arm part
const UPPER_LENGTH: float = 0.17
const LOWER_LENGTH: float = 0.15  ## From the elbow to HAND
## How much less a hanging arm bends than the physics' elbow (radians). The original's elbows rest bent by
## nearly a right angle, which looks folded on short plush arms. A fixed amount, so the forearm swings as
## far as before. Raised arms bend as the physics does.
const ELBOW_OPEN: float = 0.7
const ELBOW_LEAST: float = 0.25  ## Share of the bend that always stays
const ARM_SHORTEST: float = 0.9
const ARM_LONGEST: float = 1.6  ## A punching or lifting arm body pulls out to more than twice its length
var _paint: ShaderMaterial
var _bodies: Array[RigidBody3D] = []
var _anchor: Node3D
var _floats: PackedFloat32Array = []
var _image: Image
var _pose: ImageTexture
## The last two physics states of the parts and the anchor: the screen refreshes at its own rate
## (often 144-165 Hz) while physics runs at 120 Hz, so each frame draws the pose in between instead
## of repeating or skipping a physics step, which looked like a fast shake when moving or falling.
var _prev: Array[Transform3D] = []
var _curr: Array[Transform3D] = []
## A part moving further than this in one step was teleported (respawn): no blending across it.
const SNAP_DISTANCE: float = 1.0
## Where `_at` reads between the two physics states: 0 the previous one, 1 the newest.
var _blend: float = 1.0


## Joins the parts into one mesh. Takes 10-20 ms, so callers keep the result for the next character.
## `pieces` holds [part index, Mesh, Transform3D relative to the body].
static func join(pieces: Array[Array]) -> ArrayMesh:
	var vertices: PackedVector3Array = []
	var normals: PackedVector3Array = []
	var uvs: PackedVector2Array = []
	var owners: PackedFloat32Array = []
	var indices: PackedInt32Array = []
	for piece: Array in pieces:
		var shape: Mesh = piece[1]
		var local: Transform3D = piece[2]
		for surface: int in shape.get_surface_count():
			var arrays: Array = shape.surface_get_arrays(surface)
			var offset: int = vertices.size()
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var facing: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var has_uv: bool = arrays[Mesh.ARRAY_TEX_UV] != null
			for index: int in points.size():
				vertices.append(local * points[index])
				normals.append((local.basis * facing[index]).normalized())
				uvs.append((arrays[Mesh.ARRAY_TEX_UV] as PackedVector2Array)[index] if has_uv else Vector2.ZERO)
				owners.append(float(piece[0] as int))
			for index: int in arrays[Mesh.ARRAY_INDEX] as PackedInt32Array:
				indices.append(offset + index)
	var joined: ArrayMesh = ArrayMesh.new()
	if vertices.is_empty():
		return joined
	var merged: Array = []
	merged.resize(Mesh.ARRAY_MAX)
	merged[Mesh.ARRAY_VERTEX] = vertices
	merged[Mesh.ARRAY_NORMAL] = normals
	merged[Mesh.ARRAY_TEX_UV] = uvs
	merged[Mesh.ARRAY_CUSTOM0] = owners
	merged[Mesh.ARRAY_INDEX] = indices
	joined.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, merged, [], {},
		Mesh.ARRAY_CUSTOM_R_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return joined


static func measure_trunk(pieces: Array[Array], pelvis: Transform3D) -> PackedVector3Array:
	var slices: PackedVector3Array = []
	slices.resize(SLICES)
	for piece: Array in pieces:
		var part: int = piece[0]
		if part != SpazBody.Part.TORSO and part != SpazBody.Part.PELVIS:
			continue
		var place: Transform3D = (pelvis if part == SpazBody.Part.PELVIS else Transform3D.IDENTITY) * (piece[2] as Transform3D)
		var faces: PackedVector3Array = (piece[1] as Mesh).get_faces()
		for corner: int in faces.size():
			# Corners and edge middles, so slices between two rings of vertices are not missed.
			var next: int = corner + 1 if corner % 3 < 2 else corner - 2
			for point: Vector3 in [place * faces[corner], place * ((faces[corner] + faces[next]) * 0.5)]:
				var at: int = clampi(roundi((point.y - TRUNK_LOW) / SLICE), 0, SLICES - 1)
				var slice: Vector3 = slices[at]
				slices[at] = Vector3(maxf(slice.x, absf(point.x)), maxf(slice.y, -point.z), maxf(slice.z, point.z))
	for at: int in SLICES:
		slices[at].z = minf(slices[at].z, slices[at].x * 1.2)  # not the tail
	return slices


## 1 normally; shrinks to 0 at the end of the dead look.
var death_scale: float = 1.0
var _burnt: float = 0.0
## Paint multipliers on the way from alive to burnt out.
const EMBER: Vector3 = Vector3(0.7, 0.35, 0.25)
const CHARCOAL: Vector3 = Vector3(0.12, 0.11, 0.1)


func setup(bodies: Array[RigidBody3D], anchor: Node3D, joined: ArrayMesh, color: Color, albedo: Texture2D = null) -> void:
	_bodies = bodies
	_anchor = anchor
	_floats.resize(bodies.size() * 12)
	_capture()
	_prev = _curr.duplicate()
	mesh = joined
	top_level = true
	custom_aabb = BOUNDS
	_write_pose()
	_image = Image.create_from_data(3, bodies.size(), false, Image.FORMAT_RGBAF, _floats.to_byte_array())
	_pose = ImageTexture.create_from_image(_image)
	var paint: ShaderMaterial = ShaderMaterial.new()
	_paint = paint
	paint.shader = SHADER
	paint.set_shader_parameter(&"pose", _pose)
	paint.set_shader_parameter(&"tint", color)
	if albedo != null:
		paint.set_shader_parameter(&"albedo_map", albedo)
	material_override = paint


func set_tint(color: Color) -> void:
	if _paint != null:
		_paint.set_shader_parameter(&"tint", color)


## The look of a theme on the model at `path`; null for the model's own colours.
func set_theme(theme: ThemeConfig, path: String) -> void:
	if _paint != null:
		ThemeManager.paint(_paint, theme, path)


## 0 normal, 1 plain white (hit flash).
func set_flash(amount: float) -> void:
	if _paint != null:
		_paint.set_shader_parameter(&"flash", clampf(amount, 0.0, 1.0))


## The dead look: the pieces scatter, then burn through reddish embers to charcoal black and go
## matte by 0.8 s (PO 2026-12-23; the original fades to a dark red over 2 s, N:4740-4760, 5320-5330); from 1.75 s
## every piece shrinks away, gone at 2 s as in the original. `age` < 0 is alive. A frozen body
## keeps its colour.
func set_dead_look(age: float, frozen: bool) -> void:
	var scale: float = 1.0
	var burnt: float = 0.0
	if age >= 0.0:
		scale = clampf(1.0 - (age - 1.75) / 0.25, 0.0, 1.0)
		if not frozen:
			burnt = smoothstep(0.05, 0.8, age)
	death_scale = scale
	if _paint != null and burnt != _burnt:
		_burnt = burnt
		var tint: Vector3 = EMBER.lerp(CHARCOAL, (burnt - 0.5) * 2.0) if burnt > 0.5 else Vector3.ONE.lerp(EMBER, burnt * 2.0)
		# EMBER and CHARCOAL are as seen on screen; the shader multiplies in linear light.
		_paint.set_shader_parameter(&"death_tint", Vector3(pow(tint.x, 2.2), pow(tint.y, 2.2), pow(tint.z, 2.2)))
		_paint.set_shader_parameter(&"char_amount", burnt)


## Colour added on top of the paint (black for none).
func set_glow(color: Color) -> void:
	if _paint != null:
		_paint.set_shader_parameter(&"glow", Vector3(color.r, color.g, color.b))


func _physics_process(_delta: float) -> void:
	if not live:
		_capture()


## Keeps the newest physics state and the one before it. A part that jumped (respawn) snaps.
func _capture() -> void:
	if not is_instance_valid(_anchor):
		return
	var latest: Array[Transform3D] = [_anchor.global_transform]
	for body: RigidBody3D in _bodies:
		latest.append(body.global_transform if is_instance_valid(body) else Transform3D.IDENTITY)
	_prev = _curr if _curr.size() == latest.size() else latest.duplicate()
	_curr = latest
	for index: int in _curr.size():
		if _prev[index].origin.distance_to(_curr[index].origin) > SNAP_DISTANCE:
			_prev[index] = _curr[index]


func _process(_delta: float) -> void:
	if hold or _pose == null or not is_instance_valid(_anchor):
		return
	if live:
		_capture()
	_write_pose(1.0 if live else Engine.get_physics_interpolation_fraction())
	_image.set_data(3, _bodies.size(), false, Image.FORMAT_RGBAF, _floats.to_byte_array())
	_pose.update(_image)


## `blend` 0 draws the previous physics state, 1 the newest (setup draws the newest).
func _write_pose(blend: float = 1.0) -> void:
	if _curr.size() != _bodies.size() + 1:
		_capture()
		_prev = _curr.duplicate()
	var origin: Vector3 = _prev[0].origin.lerp(_curr[0].origin, blend)
	global_transform = Transform3D(Basis.IDENTITY, origin)
	_blend = blend
	var at: int = 0
	for index: int in _bodies.size():
		var pose: Transform3D = drawn(index)
		if death_scale < 1.0:
			pose.basis = pose.basis * Basis.from_scale(Vector3.ONE * maxf(death_scale, 0.0001))
		var x: Vector3 = pose.basis.x
		var y: Vector3 = pose.basis.y
		var z: Vector3 = pose.basis.z
		var p: Vector3 = pose.origin - origin
		_floats[at] = x.x
		_floats[at + 1] = y.x
		_floats[at + 2] = z.x
		_floats[at + 3] = p.x
		_floats[at + 4] = x.y
		_floats[at + 5] = y.y
		_floats[at + 6] = z.y
		_floats[at + 7] = p.y
		_floats[at + 8] = x.z
		_floats[at + 9] = y.z
		_floats[at + 10] = z.z
		_floats[at + 11] = p.z
		at += 12


## A part's pose between the last two physics steps (see `_write_pose`), so the drawn limbs move as
## smoothly as the whole body. Before the first capture it reads the body directly.
func _at(index: int) -> Transform3D:
	var pose: Transform3D
	if _curr.size() == _bodies.size() + 1 and _prev.size() == _curr.size():
		pose = _curr[index + 1] if _blend >= 1.0 else _prev[index + 1].interpolate_with(_curr[index + 1], _blend)
	else:
		pose = _bodies[index].global_transform
	if duck > 0.0 and index in DUCKS:
		pose.origin.y -= duck
	return pose


## Where a part is drawn, which is not always where its body is.
func drawn(index: int) -> Transform3D:
	var pose: Transform3D = _at(index)
	if not trunk.is_empty() and index in ARMS:
		pose = _draw_arm(index)
	elif not trunk.is_empty() and index == SpazBody.Part.PELVIS:
		pose = _draw_pelvis(pose)
	elif not trunk.is_empty() and index in THIGHS:
		pose = _draw_thigh(index)
	elif not trunk.is_empty() and index - 1 in THIGHS:
		pose.origin += _over_foot(index - 1)
	elif not trunk.is_empty() and (index == SpazBody.Part.FOOT_L or index == SpazBody.Part.FOOT_R):
		pose.origin += _behind()
	elif not trunk.is_empty() and index == SpazBody.Part.HEAD and head_scale != 1.0:
		pose.origin += pose.basis * (NECK * (1.0 - head_scale))
		pose.basis = pose.basis * Basis.from_scale(Vector3.ONE * head_scale)
	elif spans.has(index):
		pose = _spanned(pose, spans[index])
	if swell != 0.0 and (index == SpazBody.Part.TORSO or (index == SpazBody.Part.PELVIS and trunk.is_empty())):
		pose.basis = pose.basis * Basis.from_scale(_breathing())
	return pose


func _draw_pelvis(pose: Transform3D) -> Transform3D:
	var chest: Transform3D = _at(SpazBody.Part.TORSO)
	# Breathes with the chest, so the waist stays closed.
	var steady: Transform3D = chest * Transform3D(Basis.from_scale(_breathing())) * pelvis_rest
	if not pose.is_finite() or not steady.is_finite():
		return pose
	# A walking pelvis rocks within this angle; only a body thrown about folds at the waist.
	var bend: float = pose.basis.get_rotation_quaternion().angle_to((chest * pelvis_rest).basis.get_rotation_quaternion())
	var share: float = pelvis_sway * smoothstep(PELVIS_STILL, PELVIS_STILL * 2.0, bend)
	return steady if share <= 0.0 else steady.interpolate_with(pose, share)


func _breathing() -> Vector3:
	return Vector3(1.0 + swell * 0.6, 1.0, 1.0 + swell)


## Upper and lower arm point where their bodies point, so the elbow bends and swings as the physics does.
## They hang from the modelled shoulder, at the side of the trunk, and are kept outside it: the bodies
## themselves lie inside the fat trunks.
func _draw_arm(index: int) -> Transform3D:
	var left: bool = index == SpazBody.Part.UPPER_ARM_L or index == SpazBody.Part.LOWER_ARM_L
	var upper: int = SpazBody.Part.UPPER_ARM_L if left else SpazBody.Part.UPPER_ARM_R
	var pose: Transform3D = _at(index)
	var chest: Transform3D = _at(SpazBody.Part.TORSO)
	var lower_at: Transform3D = _at(upper + 1)
	if not chest.is_finite() or not lower_at.is_finite() or not spans.has(upper):
		return pose
	var span: Array = spans[upper]
	var out: float = -1.0 if left else 1.0
	var into: Transform3D = chest.affine_inverse()
	var joint: Vector3 = span[1]
	var bend: Vector3 = into * (lower_at * (span[3] as Vector3))
	var fist: Vector3 = into * (lower_at * HAND)
	var thrown: float = reach.x if left else reach.y
	if thrown > 0.0:
		bend = bend.lerp(joint + REACH_OUT, thrown)
		fist = fist.lerp(joint + REACH_OUT * 2.0, thrown)
	# The round end of the arm sits inside the body.
	var shoulder: Vector3 = _clear(joint, out, 0.0) - Vector3(ARM_SUNK * out, 0.0, 0.0)
	var reach: Vector3 = _grip(into, out) - shoulder
	if is_instance_valid(grip_body) and reach.length() >= (UPPER_LENGTH + LOWER_LENGTH) * GRIP_STRAIGHT:
		# A straight arm from the shoulder to the grip, stretched as far as it takes.
		var spring: float = reach.length() / (UPPER_LENGTH + LOWER_LENGTH)
		var line: Vector3 = reach.normalized()
		if index == upper:
			return chest * Transform3D(_arm_basis(line, spring), shoulder + line * spring * ARM_TOP)
		return chest * Transform3D(_arm_basis(line, spring), shoulder + line * spring * (UPPER_LENGTH + ELBOW_TOP))
	if is_instance_valid(grip_body) and grip_at != Vector3.ZERO and reach.length() > 0.01:
		var far: float = maxf(reach.length(), absf(UPPER_LENGTH - LOWER_LENGTH) + 0.01)
		var line: Vector3 = reach.normalized()
		var before: float = (UPPER_LENGTH * UPPER_LENGTH - LOWER_LENGTH * LOWER_LENGTH + far * far) / (2.0 * far)
		var aside: Vector3 = Vector3(out, -0.6, 0.0).slide(line).normalized()
		var elbow_at: Vector3 = shoulder + line * before + aside * sqrt(maxf(UPPER_LENGTH * UPPER_LENGTH - before * before, 0.0))
		var way: Vector3 = (elbow_at - shoulder).normalized()
		if index == upper:
			return chest * Transform3D(_arm_basis(way, 1.0), shoulder + way * ARM_TOP)
		way = shoulder + reach - elbow_at
		var length: float = way.length() / LOWER_LENGTH
		way = way.normalized()
		return chest * Transform3D(_arm_basis(way, length), elbow_at + way * length * ELBOW_TOP)
	var pull: float = (bend - joint).length() / maxf((span[5] as Vector3).distance_to(span[4] as Vector3), 0.01)
	var elbow: Vector3 = _clear(shoulder + (bend - joint).normalized() * UPPER_LENGTH * _reach(pull), out, ARM_THICKNESS)
	var along: Vector3 = elbow - shoulder
	if along.length_squared() < 0.0004:
		return pose
	var stretch: float = _reach(along.length() / UPPER_LENGTH)
	along = along.normalized()
	if index == upper:
		return chest * Transform3D(_arm_basis(along, stretch), shoulder + along * stretch * ARM_TOP)
	elbow = shoulder + along * stretch * UPPER_LENGTH
	pull = (fist - bend).length() / maxf((span[3] as Vector3).distance_to(HAND), 0.01)
	var forearm: Vector3 = _open_elbow(along, (fist - bend).normalized())
	var hand: Vector3 = _clear(elbow + forearm * LOWER_LENGTH * _reach(pull), out, ARM_THICKNESS)
	along = hand - elbow
	if along.length_squared() < 0.0004:
		return pose
	stretch = _reach(along.length() / LOWER_LENGTH)
	along = along.normalized()
	return chest * Transform3D(_arm_basis(along, stretch), elbow + along * stretch * ELBOW_TOP)


## The forearm's direction with the elbow opened, for an upper arm along `upper` (both unit, chest space).
func _open_elbow(upper: Vector3, forearm: Vector3) -> Vector3:
	var axis: Vector3 = upper.cross(forearm)
	if axis.length_squared() < 0.0001:
		return forearm
	var bend: float = upper.angle_to(forearm)
	var opened: float = maxf(bend - ELBOW_OPEN, bend * ELBOW_LEAST)
	return upper.rotated(axis.normalized(), lerpf(bend, opened, smoothstep(0.2, 0.7, -upper.y)))


## Where this side's hand holds grip_body, in chest space: on the held part's side toward this arm.
func _grip(into: Transform3D, out: float) -> Vector3:
	if not is_instance_valid(grip_body):
		return Vector3.ZERO
	var middle: Vector3 = grip_body.global_position if grip_at == Vector3.ZERO \
		else grip_body.get_global_transform_interpolated() * grip_at
	return into * middle + Vector3(grip_width * GRIP_CLOSE * out, 0.0, 0.0)


func _reach(pull: float) -> float:
	return clampf(pull, ARM_SHORTEST, ARM_LONGEST)


## The arms as drawn for this pose of all parts, without bodies.
static func arms_at(pose: Array[Transform3D], limb_spans: Dictionary[int, Array], slices: PackedVector3Array) -> Dictionary[int, Transform3D]:
	var arms: Dictionary[int, Transform3D] = {}
	var drawer: SpazVisual = SpazVisual.new()
	drawer.spans = limb_spans
	drawer.trunk = slices
	drawer._bodies.resize(pose.size())
	drawer._curr = [pose[SpazBody.Part.TORSO]]
	drawer._curr.append_array(pose)
	drawer._prev = drawer._curr.duplicate()
	for index: int in ARMS:
		arms[index] = drawer._draw_arm(index)
	drawer.free()
	return arms


## The flat side of the arm keeps facing the body while it swings.
func _arm_basis(along: Vector3, stretch: float) -> Basis:
	var across: Vector3 = Vector3.RIGHT - along * along.x
	if across.length_squared() < 0.01:
		across = Vector3.UP.cross(along)
	across = across.normalized()
	return Basis(across, -along.cross(across), -along * stretch)


## The thigh bodies swing up inside the fat bellies and would come out in front. A drawn thigh runs from
## under the belly straight to the knee.
func _draw_thigh(index: int) -> Transform3D:
	var pose: Transform3D = _at(index)
	var chest: Transform3D = _at(SpazBody.Part.TORSO)
	var shin: Transform3D = _at(index + 1)
	if not spans.has(index) or not chest.is_finite() or not shin.is_finite():
		return pose
	var out: float = -1.0 if index == SpazBody.Part.UPPER_LEG_L else 1.0
	return _stretched(pose, chest * (HIP * Vector3(out, 1.0, 1.0)) + _over_foot(index), shin * LEG_END + _over_foot(index), LEG_END, -LEG_END)


## The modelled feet stand further apart than the foot bodies, and further back (leg_back); the legs go with them.
func _over_foot(thigh: int) -> Vector3:
	var left: bool = thigh == SpazBody.Part.UPPER_LEG_L
	var foot: Transform3D = _at(SpazBody.Part.FOOT_L if left else SpazBody.Part.FOOT_R)
	return (foot.basis.x * (-foot_out if left else foot_out) if foot.is_finite() else Vector3.ZERO) + _behind()


## leg_back toward the trunk's back, fading out as the body tips over, so lying feet do not sink into the floor.
func _behind() -> Vector3:
	var chest: Transform3D = _at(SpazBody.Part.TORSO)
	if leg_back == 0.0 or not chest.is_finite():
		return Vector3.ZERO
	var upright: float = clampf(chest.basis.y.normalized().dot(Vector3.UP), 0.0, 1.0)
	return chest.basis.z.normalized() * leg_back * upright


## A point in torso space, moved sideways out of the trunk if it lies inside.
func _clear(at: Vector3, out: float, room: float) -> Vector3:
	var row: float = (at.y - TRUNK_LOW) / SLICE
	if not at.is_finite() or row < 0.0 or row > SLICES - 1:
		return at
	var below: int = mini(floori(row), SLICES - 2)
	var slice: Vector3 = trunk[below].lerp(trunk[below + 1], row - below)
	if slice.x < 0.02:
		return at
	var half: Vector2 = Vector2(slice.x, slice.y if at.z < 0.0 else slice.z) + Vector2(room, room)
	var flat: Vector2 = Vector2(at.x, at.z) / half
	if flat.length_squared() >= 1.0:
		return at
	# Sideways only, so the arm keeps its swing.
	return Vector3(out * half.x * sqrt(1.0 - flat.y * flat.y), at.y, at.z)


func _spanned(pose: Transform3D, span: Array) -> Transform3D:
	return _stretched(pose, _at(span[0] as int) * (span[1] as Vector3),
		_at(span[2] as int) * (span[3] as Vector3), span[4] as Vector3, span[5] as Vector3)


## Turns and stretches a limb so that its two own points land on `from` and `to`.
func _stretched(pose: Transform3D, from: Vector3, to: Vector3, inner: Vector3, outer: Vector3) -> Transform3D:
	var now: Vector3 = pose.basis * (outer - inner)
	var want: Vector3 = to - from
	var rest: float = now.length()
	var length: float = want.length()
	if rest < 0.01 or length < 0.02 or not want.is_finite():
		return pose
	var along: Vector3 = want / length
	var turned: Basis = pose.basis
	if absf(along.dot(now / rest)) < 0.9999:
		turned = Basis(Quaternion(now / rest, along)) * turned
	# Longer or shorter along the limb only.
	var extra: float = clampf(length / rest, 0.6, 4.0) - 1.0
	for axis: int in 3:
		turned[axis] += along * along.dot(turned[axis]) * extra
	return Transform3D(turned, from - turned * inner)
