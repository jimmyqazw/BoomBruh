class_name FlagCloth
extends Node3D
## The cloth of a flag: a grid of points tied to the pole, moved by gravity, a breeze, the flag's own motion, bodies that
## touch it and explosions. Only for the eye: it never pushes a body back, so carrying, throwing and rules do not change.
## The shader (flag_cloth.gdshader) lays the model's flat cloth on the points.

const SHADER: Shader = preload("res://assets/materials/flag_cloth.gdshader")
## Same as in the shader and in tools/blender/flag_build.py.
const COLUMNS: int = 8
const ROWS: int = 5
const COUNT: int = COLUMNS * ROWS
const SIZE: Vector2 = Vector2(1.0, 0.66667)
const BOTTOM: float = 0.79167

const STEP: float = 1.0 / 60.0
const PASSES: int = 2
## Below the world's own gravity: felt this large would hang like a wet towel and hide its colours.
const GRAVITY: float = 5.0
## How fast the air takes the cloth along: across its surface, and along it.
const DRAG_ACROSS: float = 7.0
const DRAG_ALONG: float = 1.6
const DAMPING: float = 0.985
## Blows along the arena, so the cloth shows its face to the camera.
const BREEZE: Vector3 = Vector3(3.4, 0.0, 0.0)
## Carried this fast there is no breeze left: the cloth streams behind the runner whichever way they go.
const STREAM_SPEED: float = 2.5
const MAX_SPEED: float = 15.0
## A jump longer than this in one step is a teleport: the cloth goes along instead of being dragged.
const JUMP: float = 0.8
const BLAST_SPEED: float = 15.0
const BLAST_REACH: float = 1.7
const TOUCH_MASK: int = 4 | 8 | 16 | 64
const MAX_TOUCH: int = 10
const CLOTH_MARGIN: float = 0.035

var _points: PackedVector3Array = PackedVector3Array()
var _before: PackedVector3Array = PackedVector3Array()
## Pairs of points held at a distance, and that distance. The last pairs only resist folding.
var _links: PackedInt32Array = PackedInt32Array()
var _lengths: PackedFloat32Array = PackedFloat32Array()
var _give: PackedFloat32Array = PackedFloat32Array()
var _material: ShaderMaterial
var _mesh: MeshInstance3D
var _skin: ModelSkin
var _query: PhysicsShapeQueryParameters3D
var _wait: float = 0.0
var _clock: float = 0.0
var _foot: Vector3 = Vector3.ZERO
## Of the pole, smoothed, metres per second.
var _speed: float = 0.0


func _ready() -> void:
	_clock = randf() * 20.0
	_link_points()
	reset()
	_query = PhysicsShapeQueryParameters3D.new()
	var reach: SphereShape3D = SphereShape3D.new()
	reach.radius = SIZE.x + 0.1
	_query.shape = reach
	_query.collision_mask = TOUCH_MASK
	var body: CollisionObject3D = get_parent() as CollisionObject3D
	if body != null:
		_query.exclude = [body.get_rid()]
	EventBus.explosion_occurred.connect(blast)
	_skin = get_parent().get_node_or_null(^"Model") as ModelSkin
	if _skin != null:
		_skin.shown.connect(_dress)
		_dress()


## Puts the shader on the model's cloth. Again after every change of quality.
func _dress() -> void:
	_mesh = _skin.find_child("Cloth", true, false) as MeshInstance3D
	if _mesh == null or _mesh.mesh == null:
		_mesh = null
		return
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter(&"cloth_size", Vector3(SIZE.x, SIZE.y, BOTTOM))
	var plain: BaseMaterial3D = _mesh.mesh.surface_get_material(0) as BaseMaterial3D
	if plain != null:
		_material.set_shader_parameter(&"albedo_map", plain.albedo_texture)
		if plain.normal_enabled:
			_material.set_shader_parameter(&"normal_map", plain.normal_texture)
	_mesh.material_override = _material
	_mesh.custom_aabb = AABB(Vector3(-1.4, BOTTOM - 1.3, -1.4), Vector3(2.8, SIZE.y + 2.6, 2.8))
	_draw()


func _physics_process(delta: float) -> void:
	_wait += delta
	if _wait < STEP * 0.99:
		return
	_wait = 0.0 if _wait > STEP * 2.0 else _wait - STEP
	advance()


## One step of the cloth, STEP seconds.
func advance() -> void:
	_clock += STEP
	var here: Vector3 = global_position
	if not here.is_finite():
		return
	var move: Vector3 = here - _foot
	if move.length_squared() > JUMP * JUMP:
		for i: int in COUNT:
			_points[i] += move
			_before[i] += move
		move = Vector3.ZERO
	_speed = lerpf(_speed, move.length() / STEP, 0.15)
	_foot = here
	_blow()
	var touching: Array[Vector4] = _bodies()
	for i: int in PASSES:
		_hold_together()
		_keep_out(touching)
	_pin()
	for point: Vector3 in _points:
		if not point.is_finite():
			reset()
			break
	_draw()


## Flat and still, as modelled.
func reset() -> void:
	_speed = 0.0
	_foot = global_position if is_inside_tree() and global_position.is_finite() else Vector3.ZERO
	_points.resize(COUNT)
	for i: int in COUNT:
		_points[i] = _foot + _lean() * _flat(i)
	_before = _points.duplicate()


## Throws the cloth away from an explosion.
func blast(at: Vector3, radius: float) -> void:
	if not at.is_finite() or not is_finite(radius) or radius <= 0.0:
		return
	var reach: float = minf(radius, 20.0) * BLAST_REACH
	for i: int in COUNT:
		var away: Vector3 = _points[i] - at
		var far: float = away.length()
		if far < reach:
			away = away / far if far > 0.01 else Vector3.UP
			_before[i] -= away * BLAST_SPEED * (1.0 - far / reach) * STEP


func points() -> PackedVector3Array:
	return _points


func _flat(i: int) -> Vector3:
	return Vector3(SIZE.x * (i % COLUMNS) / (COLUMNS - 1), BOTTOM + SIZE.y * floorf(i / float(COLUMNS)) / (ROWS - 1), 0.0)


func _link_points() -> void:
	# across, up, both diagonals, and every second one across and up against sharp folds
	for step: Array in [[1, 0, 1.0], [0, 1, 1.0], [1, 1, 0.5], [-1, 1, 0.5], [2, 0, 0.3], [0, 2, 0.5]]:
		for row: int in ROWS - int(step[1]):
			for column: int in COLUMNS:
				var other: int = column + int(step[0])
				if other < 0 or other >= COLUMNS or (step[0] == 0 and column == 0):
					continue
				var a: int = row * COLUMNS + column
				var b: int = (row + int(step[1])) * COLUMNS + other
				_links.append_array([a, b])
				_lengths.append(_flat(a).distance_to(_flat(b)))
				_give.append(step[2])


func _blow() -> void:
	# Gusts of different lengths that travel along the cloth, or it would hang still in an even wind.
	var gust: float = 1.0 + 0.30 * sin(_clock * 1.3) + 0.22 * sin(_clock * 3.1 + 1.0)
	gust *= 1.0 - clampf(_speed / STREAM_SPEED, 0.0, 1.0)
	var limit: float = MAX_SPEED * STEP
	for i: int in COUNT:
		var column: int = i % COLUMNS
		if column == 0:
			continue
		var at: Vector3 = _points[i]
		var step: Vector3 = at - _before[i]
		var row: int = i / COLUMNS
		var along: Vector3 = _points[i + 1 if column < COLUMNS - 1 else i] - _points[i - 1]
		var up: Vector3 = _points[i + COLUMNS if row < ROWS - 1 else i] - _points[i - COLUMNS if row > 0 else i]
		var face: Vector3 = along.cross(up)
		var wind: Vector3 = BREEZE * gust
		wind.z += 2.1 * sin(_clock * 7.0 - column * 1.05 + row * 0.35) + 0.9 * sin(_clock * 1.9 + row * 0.5)
		wind.y += 0.5 * sin(_clock * 4.3 - column * 0.6)
		wind -= step / STEP
		var push: Vector3 = wind * DRAG_ALONG
		var size: float = face.length_squared()
		if size > 1e-10:
			push += face * (face.dot(wind) / size * DRAG_ACROSS)
		push.y -= GRAVITY
		step = step * DAMPING + push * (STEP * STEP)
		_before[i] = at
		_points[i] = at + step.limit_length(limit)
	_pin()


## How the pole leans.
func _lean() -> Basis:
	var turn: Basis = global_basis if is_inside_tree() else Basis.IDENTITY
	return turn.orthonormalized() if turn.is_finite() and absf(turn.determinant()) > 0.001 else Basis.IDENTITY


## The hoist edge runs down the middle of the pole, inside its sleeve.
func _pin() -> void:
	var lean: Basis = _lean()
	for row: int in ROWS:
		var i: int = row * COLUMNS
		_points[i] = _foot + lean * _flat(i)
		_before[i] = _points[i]


func _hold_together() -> void:
	# Local arrays: reading members in this loop costs twice as much.
	var points_now: PackedVector3Array = _points
	var links: PackedInt32Array = _links
	var lengths: PackedFloat32Array = _lengths
	var give: PackedFloat32Array = _give
	_points = PackedVector3Array()
	for k: int in lengths.size():
		var a: int = links[k * 2]
		var b: int = links[k * 2 + 1]
		var gap: Vector3 = points_now[b] - points_now[a]
		var far: float = gap.length()
		if far < 1e-5:
			continue
		gap *= (far - lengths[k]) / far * give[k]
		if a % COLUMNS == 0:
			points_now[b] -= gap
		elif b % COLUMNS == 0:
			points_now[a] += gap
		else:
			gap *= 0.5
			points_now[a] += gap
			points_now[b] -= gap
	_points = points_now


## Bodies near the cloth as balls: position and radius.
func _bodies() -> Array[Vector4]:
	var found: Array[Vector4] = []
	var box: AABB = AABB(_points[0], Vector3.ZERO)
	for point: Vector3 in _points:
		box = box.expand(point)
	_query.transform = Transform3D(Basis.IDENTITY, _foot + _lean().y * (BOTTOM + SIZE.y * 0.5))
	for hit: Dictionary in get_world_3d().direct_space_state.intersect_shape(_query, MAX_TOUCH):
		var body: RigidBody3D = hit["collider"] as RigidBody3D
		if body == null or not body.global_position.is_finite():
			continue
		var shape: Shape3D = body.shape_owner_get_shape(body.shape_find_owner(hit["shape"]), 0) if body.get_shape_owners().size() > 0 else null
		var at: Vector3 = body.global_position
		if shape is SphereShape3D:
			found.append(Vector4(at.x, at.y, at.z, (shape as SphereShape3D).radius))
		elif shape is CapsuleShape3D:
			found.append(Vector4(at.x, at.y, at.z, (shape as CapsuleShape3D).radius))
		elif shape is BoxShape3D:
			found.append(Vector4(at.x, at.y, at.z, (shape as BoxShape3D).size.x * 0.55))
	return found.filter(func(ball: Vector4) -> bool: return box.grow(ball.w + CLOTH_MARGIN).has_point(Vector3(ball.x, ball.y, ball.z)))


func _keep_out(balls: Array[Vector4]) -> void:
	for ball: Vector4 in balls:
		var at: Vector3 = Vector3(ball.x, ball.y, ball.z)
		var radius: float = ball.w + CLOTH_MARGIN
		for i: int in COUNT:
			var away: Vector3 = _points[i] - at
			var far: float = away.length_squared()
			if far < radius * radius and far > 1e-8 and i % COLUMNS != 0:
				_points[i] = at + away * (radius / sqrt(far))


func _draw() -> void:
	if not is_instance_valid(_mesh) or not _mesh.is_inside_tree():
		return
	var to_mesh: Transform3D = _mesh.global_transform.affine_inverse()
	if to_mesh.is_finite():
		_material.set_shader_parameter(&"points", to_mesh * _points)
