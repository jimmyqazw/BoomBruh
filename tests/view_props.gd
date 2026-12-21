extends Node3D
## Gallery and check of the bombs, powerup boxes, ball and puck models (T-503). Each model rides on the game's own scene
## and rigid body and is dropped from the air, so it falls, bounces and rolls by the real physics.
##   godot --path . res://tests/view_props.tscn -- [--quality=low|medium|high]
##   godot --headless --path . res://tests/view_props.tscn -- --check   (every quality; exit code 1 on a failure)
## Space drops them again, F6 changes the quality, F2 shows the collision look (graybox).
## The check holds each model against the collision shape in its scene: it may not stand out of it (details listed in
## STANDS_OUT excepted) and must reach it everywhere, be closed, and be one mesh with one material.

const MODELS: String = "res://assets/models/"
const POWERUPS: Array[String] = ["triple_bombs", "ice_bombs", "gloves", "impact_bombs", "sticky_bombs", "land_mines", "shield", "health", "curse", "speed"]
const BOX: PackedScene = preload("res://scenes/items/powerup_box.tscn")
const FACE_LIMIT: Dictionary[String, int] = {"weapons": 1000, "items": 1500}
## How far (m) details may stand out of the collision shape: eyes, buttons, sockets. Fuses are left out of the count.
const STANDS_OUT: float = 0.045
## How far the surface may stay inside the shape: dents, flat sides between vertices, and the rounded corners of cushions.
const STAYS_IN: Dictionary[String, float] = {"SphereShape3D": 0.025, "CylinderShape3D": 0.035, "BoxShape3D": 0.075, "ConvexPolygonShape3D": 0.025}
const FUSE_WIDTH: float = 0.16

var _dropped: Array[RigidBody3D] = []
var _show_models: bool = true
var _hint: Label


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--quality="):
			ModelQuality.level = ModelQuality.from_id(StringName(arg.trim_prefix("--quality=")))
	if OS.get_cmdline_user_args().has("--check"):
		get_tree().quit(0 if _check() else 1)
		return
	_build_stage()
	_drop()


## The game's scenes that have a new model, not yet in the tree.
static func _all() -> Array[RigidBody3D]:
	var things: Array[RigidBody3D] = []
	for id: String in ["bomb_ice", "bomb_sticky", "bomb_impact", "bomb_mine"]:
		things.append((load("res://scenes/weapons/%s.tscn" % id) as PackedScene).instantiate() as RigidBody3D)
	for id: String in ["sport_ball", "sport_puck"]:
		things.append((load("res://scenes/items/%s.tscn" % id) as PackedScene).instantiate() as RigidBody3D)
	for id: String in POWERUPS:
		var box: PowerupBox = BOX.instantiate() as PowerupBox
		box.powerup = load("res://config/powerups/%s.tres" % id) as PowerupResource
		box.lifetime_seconds = 3600.0
		box.flash_at_seconds = 3600.0
		things.append(box)
	return things


func _drop() -> void:
	for body: RigidBody3D in _dropped:
		if is_instance_valid(body):
			body.queue_free()
	_dropped = _all()
	for index: int in _dropped.size():
		var body: RigidBody3D = _dropped[index]
		body.position = Vector3((index % 6) * 1.0 - 2.5, 1.0 + 0.1 * index, floorf(index / 6.0) * 1.35 - 1.3)
		if index >= 12:
			body.position.x += 1.0
		body.rotation.y = PI + 0.4
		add_child(body)
		if body is BombBase:
			body.set_physics_process(false)  # no fuse and no trigger in the gallery
	_hint.text = "道具模型：%s（F2 切換模型／灰盒）　畫質：%s（F6 切換）　空白鍵 重新丟下" % ["顯示模型" if _show_models else "顯示灰盒", ["低", "中", "高"][ModelQuality.level]]


func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo or not key.keycode in [KEY_SPACE, KEY_F2, KEY_F6]:
		return
	if key.keycode == KEY_F2:
		_show_models = not _show_models
		ModelSkin.shapes_only = not _show_models
	elif key.keycode == KEY_F6:
		ModelQuality.level = wrapi(ModelQuality.level + 1, 0, ModelQuality.SUFFIXES.size()) as ModelQuality.Level
	ModelSkin.refresh_all(get_tree())
	_drop()


func _build_stage() -> void:
	var ground: StaticBody3D = StaticBody3D.new()
	ground.collision_layer = 1
	var shape: CollisionShape3D = CollisionShape3D.new()
	var slab: BoxShape3D = BoxShape3D.new()
	slab.size = Vector3(40.0, 1.0, 40.0)
	shape.shape = slab
	var look: MeshInstance3D = MeshInstance3D.new()
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = slab.size
	var paint: StandardMaterial3D = StandardMaterial3D.new()
	paint.albedo_color = Color(0.50, 0.70, 0.50)
	mesh.material = paint
	look.mesh = mesh
	ground.add_child(shape)
	ground.add_child(look)
	ground.position.y = -0.5
	add_child(ground)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50.0, -35.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.70, 0.84, 0.92)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.85, 0.90, 1.0)
	world.environment.ambient_light_energy = 0.55
	add_child(world)
	var camera: Camera3D = Camera3D.new()
	camera.fov = 40.0
	add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 4.4, 4.6), Vector3(0.0, 0.0, 0.1))
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	_hint = Label.new()
	_hint.position = Vector2(12, 12)
	_hint.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_hint.add_theme_constant_override(&"outline_size", 4)
	layer.add_child(_hint)


# ---- check ------------------------------------------------------------------------------------------------

func _check() -> bool:
	var passed: int = 0
	var total: int = 0
	for body: RigidBody3D in _all():
		if body is PowerupBox:
			(body as PowerupBox).dress()
		var skin: ModelSkin = body.get_node(^"Model") as ModelSkin
		var shape: Shape3D = (body.get_node(^"Collision") as CollisionShape3D).shape
		for level: int in ModelQuality.SUFFIXES.size():
			var path: String = ModelQuality.path_at(skin.path, level as ModelQuality.Level)
			var problems: PackedStringArray = _problems(path, level, shape, skin.offset)
			total += 1
			if problems.is_empty():
				passed += 1
			else:
				print("FAIL %s: %s" % [path.get_file(), "; ".join(problems)])
		body.free()
	print("T-503 PROPS %d/%d models passed" % [passed, total])
	return passed == total and total > 0


func _problems(path: String, level: int, shape: Shape3D, offset: Vector3) -> PackedStringArray:
	var problems: PackedStringArray = []
	if not path.get_basename().ends_with(ModelQuality.SUFFIXES[level]) or not ResourceLoader.exists(path):
		return PackedStringArray(["missing in quality %s" % ModelQuality.IDS[level]])
	var model: Node3D = (load(path) as PackedScene).instantiate() as Node3D
	var meshes: Array[Node] = model.find_children("*", "MeshInstance3D", true, false)
	if model is MeshInstance3D:
		meshes.append(model)
	if meshes.size() != 1 or (meshes[0] as MeshInstance3D).mesh.get_surface_count() != 1:
		model.free()
		return PackedStringArray(["not one mesh with one material"])
	var instance: MeshInstance3D = meshes[0]
	var place: Transform3D = Transform3D(Basis.IDENTITY, offset)
	if instance != model:
		place *= model.transform.affine_inverse() * instance.transform if instance.get_parent() == model else Transform3D.IDENTITY
	if not place.basis.is_equal_approx(Basis.IDENTITY):
		problems.append("turned or scaled")
	var faces: PackedVector3Array = place * instance.mesh.get_faces()
	model.free()
	var limit: int = FACE_LIMIT[path.trim_prefix(MODELS).get_slice("/", 0)] * int(pow(2.0, level))
	if faces.size() / 3 > limit:
		problems.append("%d triangles, over %d" % [faces.size() / 3, limit])
	var edges: Dictionary[String, int] = {}
	for corner: int in faces.size():
		var a: Vector3i = Vector3i((faces[corner] * 20000.0).round())
		var b: Vector3i = Vector3i((faces[corner + 1 if corner % 3 < 2 else corner - 2] * 20000.0).round())
		if a != b:
			var key: String = "%s%s" % [a, b] if a < b else "%s%s" % [b, a]
			edges[key] = edges.get(key, 0) + 1
	var open: int = 0
	for count: int in edges.values():
		open += count % 2
	if open > 0:
		problems.append("%d open edges" % open)
	var most_out: float = -INF
	var sides: PackedVector3Array = _directions() if shape is ConvexPolygonShape3D else PackedVector3Array()
	for toward: Vector3 in sides:
		var edge: float = _reach(shape, toward)
		for point: Vector3 in faces:
			most_out = maxf(most_out, point.dot(toward) - edge)
	for point: Vector3 in faces:
		if sides.is_empty() and (point.y < 0.3 or Vector2(point.x, point.z).length() > FUSE_WIDTH or not shape is SphereShape3D):
			most_out = maxf(most_out, _outside(shape, point))
	if most_out > STANDS_OUT:
		problems.append("stands %.3f m out of its collision shape" % most_out)
	var most_in: float = 0.0
	for toward: Vector3 in _directions():
		var reach: float = -INF
		for point: Vector3 in faces:
			reach = maxf(reach, point.dot(toward))
		most_in = maxf(most_in, _reach(shape, toward) - reach)
	if most_in > STAYS_IN[shape.get_class()]:
		problems.append("stays %.3f m inside its collision shape" % most_in)
	return problems


## 400 directions spread evenly.
func _directions() -> PackedVector3Array:
	var list: PackedVector3Array = []
	for step: int in 400:
		var height: float = 1.0 - 2.0 * (step + 0.5) / 400.0
		var turn: float = step * 2.399963
		list.append(Vector3(cos(turn) * sqrt(1.0 - height * height), height, sin(turn) * sqrt(1.0 - height * height)))
	return list


## Distance from the shape's surface, negative inside.
func _outside(shape: Shape3D, point: Vector3) -> float:
	if shape is SphereShape3D:
		return point.length() - (shape as SphereShape3D).radius
	if shape is CylinderShape3D:
		return maxf(Vector2(point.x, point.z).length() - (shape as CylinderShape3D).radius, absf(point.y) - (shape as CylinderShape3D).height * 0.5)
	var over: Vector3 = point.abs() - (shape as BoxShape3D).size * 0.5
	return maxf(over.x, maxf(over.y, over.z))


## How far the shape reaches in a direction.
func _reach(shape: Shape3D, toward: Vector3) -> float:
	if shape is SphereShape3D:
		return (shape as SphereShape3D).radius
	if shape is CylinderShape3D:
		return Vector2(toward.x, toward.z).length() * (shape as CylinderShape3D).radius + absf(toward.y) * (shape as CylinderShape3D).height * 0.5
	if shape is ConvexPolygonShape3D:
		var most: float = -INF
		for corner: Vector3 in (shape as ConvexPolygonShape3D).points:
			most = maxf(most, corner.dot(toward))
		return most
	return toward.abs().dot((shape as BoxShape3D).size * 0.5)
