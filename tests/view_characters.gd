extends Node3D
## T-518: every character model on its real ragdoll body.
## Look: godot --path . res://tests/view_characters.tscn   (all six; they idle, walk, punch, fall and get up in turn)
## Check: godot --headless --path . res://tests/view_characters.tscn -- --check
##   Parts, closed surfaces, triangles, no skin, and that linked parts stay inside each other while moving.
## Finer versions: add --quality=medium or --quality=high
## Pictures (needs a window): -- --shots=/some/folder

const CHARACTERS: Array[String] = ["teddy_bear", "plush_penguin", "plush_dog", "plush_cow", "plush_cat", "plush_raccoon", "tabby_cat", "chubby_penguin", "googly_penguin"]
const PATH: String = "res://assets/models/characters/%s/%s.glb"
const BODY: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const SPACING: float = 1.6
const PARENT_OF: Dictionary[StringName, StringName] = {
	&"Head": &"Torso", &"Pelvis": &"Torso", &"UpperArm_L": &"Torso", &"UpperArm_R": &"Torso",
	&"LowerArm_L": &"UpperArm_L", &"LowerArm_R": &"UpperArm_R", &"UpperLeg_L": &"Pelvis", &"UpperLeg_R": &"Pelvis",
	&"LowerLeg_L": &"UpperLeg_L", &"LowerLeg_R": &"UpperLeg_R", &"Foot_L": &"LowerLeg_L", &"Foot_R": &"LowerLeg_R"}
## A punch throws the fist 0.7 m out on a 0.3 m arm, so the arm leaves the shoulder, as in the original.
## Joints pulled apart further than this are counted apart from the bending check.
const STRETCHED: float = 0.05
const ACTS: Array[String] = ["stand", "walk", "run", "punch", "fall", "getup"]

var _actors: Array[SpazBody] = []
var _keys: Array[ScriptedControlSource] = []
var _failures: int = 0
var _checks: int = 0
var _shapes: Array[Dictionary] = []
var _links: Dictionary[StringName, Array] = {}
var _stretched: Dictionary[String, int] = {}
var _gaps: Dictionary[String, int] = {}
var _samples: Dictionary[String, int] = {}


func _ready() -> void:
	# The punching hand is drawn at random as in the original; the same draw every run keeps the checks repeatable.
	seed(518)
	_run.call_deferred()


func _run() -> void:
	var check: bool = false
	var shots: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--quality="):
			ModelQuality.level = ModelQuality.from_id(StringName(arg.trim_prefix("--quality=")))
		check = check or arg == "--check"
		if arg.begins_with("--shots="):
			shots = arg.substr(8)
	_stage()
	for index: int in CHARACTERS.size():
		_actors.append(_spawn(CHARACTERS[index], Vector3((index - (CHARACTERS.size() - 1) * 0.5) * SPACING, SpazBody.STAND_HEIGHT, 0.0)))
	if check:
		for index: int in CHARACTERS.size():
			_check_file(index)
	while true:
		for act: String in ACTS:
			await _act(act, check)
			if shots != "":
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(shots.path_join(act + ".png"))
		if check or shots != "":
			break
	if check:
		for key: String in _samples:
			var share: float = float(_gaps.get(key, 0)) / float(_samples[key])
			_check(share <= 0.0, "%s: joints closed (%d of %d samples open)" % [key, _gaps.get(key, 0), _samples[key]])
		print("Open because the joint itself was pulled apart over %.2f m: %s of %d samples" % [STRETCHED, _stretched, _samples.size() * 16])
		print("T-518 CHARACTERS %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _act(act: String, check: bool) -> void:
	for index: int in _actors.size():
		var actor: SpazBody = _actors[index]
		_keys[index].set_move(Vector2.ZERO)
		_keys[index].set_run(0.0)
		match act:
			"walk", "run":
				_keys[index].set_run(1.0 if act == "run" else 0.0)
			"fall":
				actor.knock_out(1.2)
				actor.velocity = Vector3(0.0, 3.0, 2.0)
			"stand":
				pass
	for frame: int in roundi(1.6 * Engine.physics_ticks_per_second):
		if act in ["walk", "run"]:
			var turn: float = TAU * frame / (0.8 * Engine.physics_ticks_per_second)
			for keys: ScriptedControlSource in _keys:
				keys.set_move(Vector2(cos(turn), sin(turn)))
		elif act == "punch" and frame % 60 == 0:
			for actor: SpazBody in _actors:
				(actor.get_node(^"Punch") as PunchComponent).try_punch()
		await get_tree().physics_frame
		if check and frame % 12 == 6:
			for index: int in _actors.size():
				_sample(index, act)


func _spawn(character: String, at: Vector3) -> SpazBody:
	var actor: SpazBody = BODY.instantiate()
	actor.model = load(ModelQuality.path(PATH % [character, character])) as PackedScene
	actor.position = at
	var keys: ScriptedControlSource = ScriptedControlSource.new()
	_keys.append(keys)
	(actor.get_node(^"Movement") as MovementComponent).control = keys
	actor.rotation.y = PI
	add_child(actor)
	return actor


func _stage() -> void:
	var ground: StaticBody3D = StaticBody3D.new()
	ground.collision_layer = 1
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(60.0, 1.0, 60.0)
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.shape = box
	ground.add_child(shape)
	var look: MeshInstance3D = MeshInstance3D.new()
	var plane: BoxMesh = BoxMesh.new()
	plane.size = box.size
	var paint: StandardMaterial3D = StandardMaterial3D.new()
	paint.albedo_color = Color(0.45, 0.6, 0.42)
	plane.material = paint
	look.mesh = plane
	ground.add_child(look)
	ground.position.y = -0.5
	add_child(ground)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45.0, 25.0, 0.0)
	sun.shadow_enabled = true
	add_child(sun)
	var air: WorldEnvironment = WorldEnvironment.new()
	air.environment = Environment.new()
	air.environment.background_mode = Environment.BG_COLOR
	air.environment.background_color = Color(0.7, 0.8, 0.9)
	air.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.environment.ambient_light_color = Color.WHITE
	air.environment.ambient_light_energy = 0.5
	add_child(air)
	var camera: Camera3D = Camera3D.new()
	camera.fov = 11.0
	camera.position = Vector3(0.0, 2.6, 16.0)
	add_child(camera)
	camera.look_at(Vector3(0.0, 0.6, 0.0))


func _check_file(index: int) -> void:
	var character: String = CHARACTERS[index]
	var root: Node = (load(ModelQuality.path(PATH % [character, character])) as PackedScene).instantiate()
	var found: Dictionary[StringName, bool] = {}
	var triangles: int = 0
	var open: int = 0
	var shapes: Dictionary[StringName, Dictionary] = {}
	var materials: Dictionary[Material, bool] = {}
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = (node as MeshInstance3D).mesh
		found[StringName(node.name)] = true
		var faces: PackedVector3Array = mesh.get_faces()
		@warning_ignore("integer_division")
		triangles += faces.size() / 3
		open += _open_edges(faces)
		materials[mesh.surface_get_material(0)] = true
		var unique: Dictionary[Vector3, bool] = {}
		for point: Vector3 in faces:
			unique[point.snappedf(0.0001)] = true
		shapes[StringName(node.name)] = {"mesh": mesh.generate_triangle_mesh(), "faces": mesh.generate_triangle_mesh().get_faces(), "points": PackedVector3Array(unique.keys())}
	_shapes.append(shapes)
	var want: int = SpazBody.PART_NAMES.size() - 1
	_check(found.size() == want and not found.has(&"Roller"), "%s: %d of %d parts" % [character, found.size(), want])
	_check(root.find_children("*", "Skeleton3D", true, false).is_empty(), "%s: no skeleton" % character)
	var most: int = [2000 if character in ["plush_cat", "plush_raccoon"] else 3000, 6000, 12000][ModelQuality.level]
	_check(ModelQuality.path(PATH % [character, character]).ends_with(ModelQuality.SUFFIXES[ModelQuality.level] + ".glb"), "%s: has a %s version" % [character, ModelQuality.IDS[ModelQuality.level]])
	_check(triangles <= most, "%s: %d triangles" % [character, triangles])
	_check(open == 0, "%s: closed parts (%d open edges)" % [character, open])
	_check(materials.size() == 1, "%s: one shared material" % character)
	var head: Dictionary = shapes[&"Head"]
	_check(_overlap(head, shapes[&"Torso"] as Dictionary, Transform3D(Basis.IDENTITY, Vector3(0.0, 0.1, 0.0)))
		and not _overlap(head, shapes[&"Torso"] as Dictionary, Transform3D(Basis.IDENTITY, Vector3(0.0, 1.5, 0.0))),
		"%s: the overlap test tells apart touching and separate parts" % character)
	root.free()


func _open_edges(faces: PackedVector3Array) -> int:
	var edges: Dictionary[String, int] = {}
	for at: int in range(0, faces.size(), 3):
		for corner: int in 3:
			var a: Vector3 = faces[at + corner].snappedf(0.0001)
			var b: Vector3 = faces[at + (corner + 1) % 3].snappedf(0.0001)
			if a == b:
				continue
			var key: String = "%s%s" % ([a, b] if a < b else [b, a])
			edges[key] = edges.get(key, 0) + 1
	var open: int = 0
	for key: String in edges:
		open += edges[key] % 2
	return open


## A joint is open when the two surfaces neither cross nor lie inside each other.
func _sample(index: int, act: String) -> void:
	var shapes: Dictionary = _shapes[index]
	var actor: SpazBody = _actors[index]
	for child: StringName in PARENT_OF:
		var parent: StringName = PARENT_OF[child]
		var a: Transform3D = actor.visual.drawn(SpazBody.PART_NAMES.find(child))
		var b: Transform3D = actor.visual.drawn(SpazBody.PART_NAMES.find(parent))
		var key: String = "%s %s %s" % [CHARACTERS[index], act, child]
		_samples[key] = _samples.get(key, 0) + 1
		if not _overlap(shapes[child] as Dictionary, shapes[parent] as Dictionary, b.affine_inverse() * a) \
				and not _overlap(shapes[parent] as Dictionary, shapes[child] as Dictionary, a.affine_inverse() * b):
			if _pulled(actor, child) > STRETCHED:
				_stretched[act] = _stretched.get(act, 0) + 1
			else:
				_gaps[key] = _gaps.get(key, 0) + 1


## How far the two ends of the joint are from each other.
func _pulled(actor: SpazBody, child: StringName) -> float:
	if _links.is_empty():
		for link: Array in actor._links():
			var first: StringName = SpazBody.PART_NAMES[link[1] as int]
			var second: StringName = SpazBody.PART_NAMES[link[2] as int]
			_links[first if first in [&"Pelvis", &"Head"] and second == &"Torso" else second] = link
	var found: Array = _links[child]
	return (actor.parts[found[1] as int].global_transform * (found[4] as Vector3)).distance_to(
		actor.parts[found[2] as int].global_transform * (found[5] as Vector3))


func _overlap(inner: Dictionary, outer: Dictionary, place: Transform3D) -> bool:
	var solid: TriangleMesh = outer["mesh"]
	var faces: PackedVector3Array = outer["faces"]
	for point: Vector3 in inner["points"] as PackedVector3Array:
		var from: Vector3 = place * point
		var ray: Vector3 = Vector3(0.31, 0.87, 0.38)
		var hit: Dictionary = solid.intersect_ray(from, ray)
		if hit.is_empty():
			continue
		# The engine turns its normal toward the ray, so the winding tells which side was hit.
		var at: int = (hit["face_index"] as int) * 3
		var outward: Vector3 = (faces[at + 2] - faces[at]).cross(faces[at + 1] - faces[at])
		if outward.dot(ray) > 0.0:
			return true
	# Coarse meshes can cross without a corner of one inside the other: look for an edge through a face.
	var edges: PackedVector3Array = inner["faces"]
	for at: int in edges.size():
		var next: int = at + 1 if at % 3 < 2 else at - 2
		if not solid.intersect_segment(place * edges[at], place * edges[next]).is_empty():
			return true
	return false


func _check(passed: bool, what: String) -> void:
	_checks += 1
	if not passed:
		_failures += 1
	if not passed or not what.contains("joints"):
		print("PASS " if passed else "FAIL ", what)
