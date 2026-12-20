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
const BOUNDS: AABB = AABB(Vector3(-1.5, -1.5, -1.5), Vector3(3.0, 3.0, 3.0))

## Keeps showing the last pose (hitstop).
var hold: bool = false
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
var pelvis_sway: float = 1.0
const SLICE: float = 0.05
const TRUNK_LOW: float = -0.35
const SLICES: int = 13
const PELVIS_STILL: float = 0.6  ## Radians
const ARM_THICKNESS: float = 0.06
const ARM_SUNK: float = 0.045
const ARM_TOP: float = 0.1  ## Height of the shoulder in the upper arm part
const ARM_TOP_LOWER: float = 0.25  ## and in the lower arm part (ragdoll_parts.py: 0.08 + upper_arm)
const ARM_REACH: float = 0.32  ## From the shoulder to HAND on a modelled arm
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


## 0 normal, 1 plain white (hit flash).
func set_flash(amount: float) -> void:
	if _paint != null:
		_paint.set_shader_parameter(&"flash", clampf(amount, 0.0, 1.0))


func _physics_process(_delta: float) -> void:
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
	_write_pose(Engine.get_physics_interpolation_fraction())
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


## Where a part is drawn, which is not always where its body is.
## A part's pose between the last two physics steps (see `_write_pose`), so the drawn limbs move as
## smoothly as the whole body. Before the first capture it reads the body directly.
func _at(index: int) -> Transform3D:
	if _curr.size() == _bodies.size() + 1 and _prev.size() == _curr.size():
		return _prev[index + 1].interpolate_with(_curr[index + 1], _blend)
	return _bodies[index].global_transform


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


## An arm is drawn as one straight limb from the shoulder to the hand body, beside the trunk: the modelled
## arms are one piece of cloth, and the arm bodies fold up inside the fat trunks.
func _draw_arm(index: int) -> Transform3D:
	var left: bool = index == SpazBody.Part.UPPER_ARM_L or index == SpazBody.Part.LOWER_ARM_L
	var upper: int = SpazBody.Part.UPPER_ARM_L if left else SpazBody.Part.UPPER_ARM_R
	var pose: Transform3D = _at(index)
	var chest: Transform3D = _at(SpazBody.Part.TORSO)
	var lower_at: Transform3D = _at(upper + 1)
	if not chest.is_finite() or not lower_at.is_finite() or not spans.has(upper):
		return pose
	var out: float = -1.0 if left else 1.0
	var into: Transform3D = chest.affine_inverse()
	# The round end of the arm sits inside the body.
	var shoulder: Vector3 = _clear((spans[upper] as Array)[1] as Vector3, out, 0.0) - Vector3(ARM_SUNK * out, 0.0, 0.0)
	var hand: Vector3 = _clear(into * (lower_at * HAND), out, ARM_THICKNESS)
	var middle: Vector3 = shoulder.lerp(hand, 0.6)
	hand.x += (_clear(middle, out, ARM_THICKNESS).x - middle.x) * 1.6  # the belly may bulge between them
	var along: Vector3 = hand - shoulder
	var reach: float = along.length()
	if reach < 0.02:
		return pose
	along /= reach
	# The flat side of the arm keeps facing the body while it swings.
	var across: Vector3 = Vector3.RIGHT - along * along.x
	if across.length_squared() < 0.01:
		across = Vector3.UP.cross(along)
	across = across.normalized()
	var stretch: float = clampf(reach / ARM_REACH, ARM_SHORTEST, ARM_LONGEST)
	var turned: Basis = Basis(across, -along.cross(across), -along * stretch)
	var top: float = ARM_TOP if index == upper else ARM_TOP_LOWER
	return chest * Transform3D(turned, shoulder + along * stretch * top)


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


## The modelled feet stand further apart than the foot bodies; the legs go with them.
func _over_foot(thigh: int) -> Vector3:
	var left: bool = thigh == SpazBody.Part.UPPER_LEG_L
	var foot: Transform3D = _at(SpazBody.Part.FOOT_L if left else SpazBody.Part.FOOT_R)
	return foot.basis.x * (-foot_out if left else foot_out) if foot.is_finite() else Vector3.ZERO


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
