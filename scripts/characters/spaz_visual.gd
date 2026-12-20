class_name SpazVisual
extends MeshInstance3D
## Draws all rigid parts of one character in a single draw call. The parts stay separate meshes with
## no skeleton or skin weights: they are joined at load, each vertex remembers its part, and the
## shader moves it with that part's rigid body (a 3 x 14 texel pose texture).

const SHADER: Shader = preload("res://assets/materials/spaz_parts.gdshader")
const BOUNDS: AABB = AABB(Vector3(-1.5, -1.5, -1.5), Vector3(3.0, 3.0, 3.0))

## Keeps showing the last pose (hitstop).
var hold: bool = false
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
	var at: int = 0
	for index: int in _bodies.size():
		var pose: Transform3D = _prev[index + 1].interpolate_with(_curr[index + 1], blend)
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
