class_name FloorGlow
extends MeshInstance3D
## A faint pool of light on the floor: a flag's base, the hill, the team of a character. Marks a place without covering
## the arena's own cloth. Only for the eye.

const SHADER: Shader = preload("res://assets/materials/floor_glow.gdshader")
const SPOKES: int = 28
const RINGS: int = 6
const LIFT: float = 0.025
## How far the floor may rise or fall under the glow before it counts as another floor.
const STEP_HEIGHT: float = 0.35

## The shader draws the round shape, so flat ground needs only a square.
static var _flat: ArrayMesh

var _paint: ShaderMaterial


## `strength` 0..1; `hollow` 0 fades from the middle outwards, 1 is only a soft ring.
static func create(radius: float, color: Color, strength: float, hollow: float) -> FloorGlow:
	var glow: FloorGlow = FloorGlow.new()
	if _flat == null:
		_flat = _square()
	glow.mesh = _flat
	var size: float = clampf(radius, 0.01, 50.0) if is_finite(radius) else 1.0
	glow.scale = Vector3(size, 1.0, size)
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow._paint = ShaderMaterial.new()
	glow._paint.shader = SHADER
	glow._paint.set_shader_parameter(&"strength", clampf(strength, 0.0, 1.0))
	glow._paint.set_shader_parameter(&"hollow", clampf(hollow, 0.0, 1.0))
	glow.material_override = glow._paint
	glow.set_color(color)
	return glow


func set_color(color: Color) -> void:
	_paint.set_shader_parameter(&"tint", color)


## A number or colour of its paint, as given to create().
func paint(what: StringName) -> Variant:
	return _paint.get_shader_parameter(what)


## Fits the glow to the floor around `at` once: it follows ramps and ends where the floor does. For places that stay.
func lay(at: Vector3) -> void:
	if not at.is_finite() or not is_inside_tree():
		return
	global_position = at + Vector3.UP * LIFT
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var heights: Array[float] = []
	for i: int in 1 + SPOKES * RINGS:
		var from: Vector3 = at + _point(i) * Vector3(scale.x, 0.0, scale.z) + Vector3.UP * STEP_HEIGHT
		var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * STEP_HEIGHT * 2.0, 1))
		heights.append((hit["position"] as Vector3).y - at.y if not hit.is_empty() else NAN)
	mesh = _disc(heights)


## Lies on a floor point, tilted with it. For things that move.
func follow(at: Vector3, normal: Vector3) -> void:
	var up: Vector3 = normal.normalized() if normal.is_finite() and normal.y > 0.2 else Vector3.UP
	var side: Vector3 = up.cross(Vector3.BACK).normalized()
	global_transform = Transform3D(Basis(side * scale.x, up, side.cross(up) * scale.x), at + up * LIFT)


static func _point(i: int) -> Vector3:
	if i == 0:
		return Vector3.ZERO
	var turn: float = TAU * ((i - 1) % SPOKES) / SPOKES
	return Vector3(cos(turn), 0.0, sin(turn)) * (floorf((i - 1) / float(SPOKES)) + 1.0) / RINGS


## Its UVs count from the middle, as those of `_disc`.
static func _square() -> ArrayMesh:
	var parts: Array = []
	parts.resize(Mesh.ARRAY_MAX)
	parts[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)])
	parts[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)])
	parts[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 2, 3])
	var square: ArrayMesh = ArrayMesh.new()
	square.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts)
	return square


## A round mesh of radius 1 with a height for every point; no light where the height is NAN.
static func _disc(heights: Array[float]) -> ArrayMesh:
	var places: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var colors: PackedColorArray = PackedColorArray()
	var corners: PackedInt32Array = PackedInt32Array()
	for i: int in 1 + SPOKES * RINGS:
		var at: Vector3 = _point(i)
		var height: float = heights[i] if i < heights.size() else 0.0
		uvs.append(Vector2(at.x, at.z))
		places.append(at + Vector3.UP * (height if is_finite(height) else 0.0))
		colors.append(Color(1, 1, 1, 1.0 if is_finite(height) else 0.0))
	for spoke: int in SPOKES:
		var next: int = (spoke + 1) % SPOKES
		corners.append_array([0, 1 + spoke, 1 + next])
		for ring: int in RINGS - 1:
			var a: int = 1 + ring * SPOKES
			corners.append_array([a + spoke, a + SPOKES + spoke, a + next, a + next, a + SPOKES + spoke, a + SPOKES + next])
	var parts: Array = []
	parts.resize(Mesh.ARRAY_MAX)
	parts[Mesh.ARRAY_VERTEX] = places
	parts[Mesh.ARRAY_TEX_UV] = uvs
	parts[Mesh.ARRAY_COLOR] = colors
	parts[Mesh.ARRAY_INDEX] = corners
	var disc: ArrayMesh = ArrayMesh.new()
	disc.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts)
	return disc
