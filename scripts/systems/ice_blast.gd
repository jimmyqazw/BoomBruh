class_name IceBlast
extends Node3D
## The ice bomb's own blast (T-728), pooled and driven by VfxPool on top of the flash and light every blast has:
## a little cold mist over the ground and a few short ice crystals that come up from the floor, stand a moment and
## sink back. Kept plain on purpose (PO 2026-12-24). Two draw calls.
## Flying ice splinters are BlastDebris', the frost left on the ground is VfxPool's scorch mark.

const MIST: Shader = preload("res://assets/materials/vfx/ice_mist.gdshader")
const CRYSTAL: Shader = preload("res://assets/materials/vfx/ice_crystal.gdshader")
const SECONDS: float = 1.3
const MIST_SECONDS: float = 0.8
const CRYSTALS: int = 8
const GROW_SECONDS: float = 0.11
const SINK_AT: float = 0.7
const SINK_SECONDS: float = 0.4
const WORLD_MASK: int = 1
## The blast freezes the ground only this close below it.
const FLOOR_REACH: float = 1.6
## Render layer of the crystals: marks on the ground are not drawn onto them.
const LAYER: int = 1 << 19

var _mist: MeshInstance3D
var _crystals: MultiMeshInstance3D
var _reach: float = 2.0
## Per crystal: [foot in this node's space, basis with its size, seconds until it shoots up].
var _spots: Array[Array] = []
static var _meshes: Dictionary[StringName, Mesh] = {}


func _init() -> void:
	name = &"IceBlast"
	visible = false
	_make_meshes()
	_mist = _piece(&"mist")
	_crystals = MultiMeshInstance3D.new()
	_crystals.multimesh = MultiMesh.new()
	_crystals.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_crystals.multimesh.mesh = _meshes[&"crystal"]
	_crystals.multimesh.instance_count = CRYSTALS
	_crystals.multimesh.visible_instance_count = 0
	_crystals.layers = LAYER
	_crystals.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_crystals.custom_aabb = AABB(Vector3(-6, -4, -6), Vector3(12, 8, 12))
	add_child(_crystals)


func _piece(mesh: StringName) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = _meshes[mesh]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


## Starts a blast at `at` that reaches `reach` metres. `few` halves the crystals (low quality).
func start(at: Vector3, reach: float, rng: RandomNumberGenerator, few: bool = false) -> void:
	_reach = clampf(reach, 0.1, 20.0)
	global_position = at
	visible = true
	_mist.set_instance_shader_parameter(&"seed", rng.randf_range(0.0, 50.0))
	_spots.clear()
	var floor_y: float = _floor_under(at)
	_mist.visible = is_finite(floor_y)
	if is_finite(floor_y):
		_mist.position = Vector3(0.0, floor_y - at.y + 0.06, 0.0)
		_plant(at, rng, CRYSTALS / 2 if few else CRYSTALS)
	show_age(0.0)


## Two uneven rings: tall crystals near the middle, short ones further out, all leaning away from it.
func _plant(at: Vector3, rng: RandomNumberGenerator, count: int) -> void:
	var inner: int = count / 3
	for i: int in count:
		var near: bool = i < inner
		var ring: int = inner if near else count - inner
		var turn: float = TAU * (float(i if near else i - inner) + rng.randf_range(-0.3, 0.3)) / maxf(ring, 1.0)
		var away: float = _reach * (rng.randf_range(0.14, 0.26) if near else rng.randf_range(0.32, 0.55))
		var out := Vector3(cos(turn), 0.0, sin(turn))
		var spot: Vector3 = at + out * away
		var ground: float = _floor_under(spot)
		if not is_finite(ground):
			continue  # Over an edge.
		var up: Vector3 = (Vector3.UP + out * (rng.randf_range(0.25, 0.5) if near else rng.randf_range(0.6, 1.1))).normalized()
		var tall: float = _reach * (rng.randf_range(0.20, 0.27) if near else rng.randf_range(0.11, 0.19))
		var wide: float = tall * rng.randf_range(0.26, 0.38)
		var aside: Vector3 = up.cross(Vector3(-out.z, 0.0, out.x)).normalized()
		var basis_at := Basis(aside, up, aside.cross(up)) * Basis(Vector3.UP, rng.randf() * TAU)
		_spots.append([Vector3(spot.x, ground - 0.04, spot.z) - at, basis_at * Basis.from_scale(Vector3(wide, tall, wide)),
			0.02 + 0.09 * away / _reach])


## Draws the blast as it is `age` seconds after it went off.
func show_age(age: float) -> void:
	var t: float = clampf(age / MIST_SECONDS, 0.0, 1.0)
	var size: float = _reach * (0.35 + 0.5 * (1.0 - pow(1.0 - t, 2.5)))
	_mist.scale = Vector3(size, 1.0, size)
	_mist.set_instance_shader_parameter(&"age", t)
	var multi: MultiMesh = _crystals.multimesh
	multi.visible_instance_count = _spots.size()
	for i: int in _spots.size():
		var spot: Array = _spots[i]
		var up: float = clampf((age - float(spot[2])) / GROW_SECONDS, 0.0, 1.0) - 1.0
		var high: float = 1.0 + 2.9 * up * up * up + 1.9 * up * up  # a small overshoot
		var gone: float = smoothstep(0.0, 1.0, (age - SINK_AT - float(spot[2]) * 2.0) / SINK_SECONDS)
		high = maxf(high * (1.0 - gone), 0.001)
		var thin: float = maxf(1.0 - 0.6 * gone, 0.001) * minf(high * 1.5, 1.0)
		multi.set_instance_transform(i, Transform3D((spot[1] as Basis) * Basis.from_scale(Vector3(thin, high, thin)), spot[0]))


func crystal_count() -> int:
	return _spots.size()


## Height of the floor below `at`, INF without one near.
func _floor_under(at: Vector3) -> float:
	if not is_inside_tree():
		return INF
	var query := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.4, at + Vector3.DOWN * FLOOR_REACH, WORLD_MASK)
	query.collide_with_areas = false
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit["collider"] is RigidBody3D or (hit["normal"] as Vector3).y < 0.5:
		return INF
	return (hit["position"] as Vector3).y


static func _make_meshes() -> void:
	if not _meshes.is_empty():
		return
	var disc := PlaneMesh.new()
	disc.size = Vector2(2.0, 2.0)
	disc.material = _skin(MIST, 1)
	_meshes[&"mist"] = disc
	_meshes[&"crystal"] = crystal_mesh(_skin(CRYSTAL, 0))


static func _skin(shader: Shader, order: int) -> ShaderMaterial:
	var skin := ShaderMaterial.new()
	skin.shader = shader
	skin.render_priority = order
	return skin


## A six-sided crystal standing on the origin, 1 high and 1 wide, with flat faces and an uneven point.
static func crystal_mesh(skin: Material) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tip := Vector3(0.07, 1.0, 0.04)
	for i: int in 6:
		var a: float = TAU * i / 6.0
		var b: float = TAU * (i + 1) / 6.0
		var low_a := Vector3(cos(a) * 0.36, 0.0, sin(a) * 0.36)
		var low_b := Vector3(cos(b) * 0.36, 0.0, sin(b) * 0.36)
		var top_a := Vector3(cos(a) * 0.5, 0.62 + 0.09 * sin(i * 2.4), sin(a) * 0.5)
		var top_b := Vector3(cos(b) * 0.5, 0.62 + 0.09 * sin(((i + 1) % 6) * 2.4), sin(b) * 0.5)
		for face: Array in [[low_a, low_b, top_b], [low_a, top_b, top_a], [top_a, top_b, tip]]:
			var normal: Vector3 = (face[1] - face[0]).cross(face[2] - face[0]).normalized()
			var middle: Vector3 = (face[0] + face[1] + face[2]) / 3.0
			if normal.dot(Vector3(middle.x, 0.0, middle.z)) < 0.0:
				normal = -normal
			else:
				# Godot's front faces run clockwise.
				face.reverse()
			for corner: Vector3 in face:
				tool.set_normal(normal)
				tool.add_vertex(corner)
	var mesh: ArrayMesh = tool.commit()
	mesh.surface_set_material(0, skin)
	return mesh
