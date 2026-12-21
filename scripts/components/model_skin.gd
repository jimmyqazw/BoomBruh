class_name ModelSkin
extends Node3D
## Shows a model on a bomb, box, ball, flag or arena. A direct child of the scene's root; the bodies and their collision
## shapes stay the game's own and never depend on it. Loads the version for the current ModelQuality. Without a usable
## model it draws the scene's collision shapes, so a thing is never invisible.

## The model or the plain shapes were put up again.
signal shown

const GROUP: StringName = &"model_skins"
## Loaded once before a match, so the first bomb of a kind does not hold up the game.
const PROPS: Array[String] = [
	"weapons/bomb_basic", "weapons/bomb_ice/bomb_ice", "weapons/bomb_sticky/bomb_sticky", "weapons/bomb_impact/bomb_impact", "weapons/bomb_mine/bomb_mine",
	"items/sport_ball/sport_ball", "items/sport_puck/sport_puck", "items/flag_red/flag_red", "items/flag_blue/flag_blue", "items/flag_white/flag_white",
	"items/powerup_box_triple_bombs/powerup_box_triple_bombs", "items/powerup_box_ice_bombs/powerup_box_ice_bombs",
	"items/powerup_box_gloves/powerup_box_gloves", "items/powerup_box_impact_bombs/powerup_box_impact_bombs",
	"items/powerup_box_sticky_bombs/powerup_box_sticky_bombs", "items/powerup_box_land_mines/powerup_box_land_mines",
	"items/powerup_box_shield/powerup_box_shield", "items/powerup_box_health/powerup_box_health",
	"items/powerup_box_curse/powerup_box_curse", "items/powerup_box_speed/powerup_box_speed",
]

## Draw the collision shapes instead of every model (F2 in the playtests). Call `refresh_all` after a change.
static var shapes_only: bool = false
static var _kept: Dictionary[String, PackedScene] = {}

## The plain (low) model file; ModelQuality finds the finer ones.
@export var path: String = "":
	set(value):
		if value != path:
			path = value
			if is_node_ready():
				show_model()
## From the scene's origin to the model's.
@export var offset: Vector3 = Vector3.ZERO
## Keep the file loaded for the next one of its kind. Off for arenas, which are large and shown one at a time.
@export var keep_loaded: bool = true


func _ready() -> void:
	add_to_group(GROUP)
	show_model()


func show_model() -> void:
	for old: Node in get_children():
		remove_child(old)
		old.queue_free()
	var scene: PackedScene = null if shapes_only else _load(path, keep_loaded)
	var model: Node3D = scene.instantiate() as Node3D if scene != null else null
	if model == null:
		_show_shapes()
		shown.emit()
		return
	model.position = offset if offset.is_finite() else Vector3.ZERO
	# Far scenery has its shade baked in; real shadows there only cost time.
	for scenery: Node in model.find_children("Backdrop_*", "MeshInstance3D", true, false):
		(scenery as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(model)
	shown.emit()


## Whether a model is on show, not the plain shapes.
func has_model() -> bool:
	return get_child_count() == 1 and not get_child(0).has_meta(&"plain_shape")


## Shows every model again after a change of ModelQuality or `shapes_only`. Bodies and matches go on undisturbed.
static func refresh_all(tree: SceneTree) -> void:
	_kept.clear()
	if tree == null:
		return
	for node: Node in tree.get_nodes_in_group(GROUP):
		(node as ModelSkin).show_model()


static func warm_props() -> void:
	for prop: String in PROPS:
		_load("res://assets/models/%s.glb" % prop, true)


static func _load(base: String, keep: bool) -> PackedScene:
	if base.is_empty():
		return null
	var file: String = ModelQuality.path(base)
	if _kept.has(file):
		return _kept[file]
	var scene: PackedScene = load(file) as PackedScene if ResourceLoader.exists(file) else null
	if scene == null:
		push_warning("ModelSkin: no model %s, showing the collision shapes" % file)
	if keep:
		_kept[file] = scene
	return scene


func _show_shapes() -> void:
	var root: Node3D = get_parent() as Node3D
	if root == null:
		return
	var paint: StandardMaterial3D = StandardMaterial3D.new()
	paint.albedo_color = Color(0.62, 0.62, 0.60)
	# Only those of this scene (they have an owner), not of characters standing in an arena.
	for node: Node in root.find_children("*", "CollisionShape3D", true, true):
		var shape: CollisionShape3D = node as CollisionShape3D
		if shape.owner != root or shape.shape == null or shape.get_parent() is Area3D:
			continue
		var look: MeshInstance3D = MeshInstance3D.new()
		look.mesh = _solid(shape.shape)
		look.material_override = paint
		look.set_meta(&"plain_shape", true)
		add_child(look)
		look.global_transform = shape.global_transform


static func _solid(shape: Shape3D) -> Mesh:
	if shape is BoxShape3D:
		var box: BoxMesh = BoxMesh.new()
		box.size = (shape as BoxShape3D).size
		return box
	if shape is SphereShape3D:
		var ball: SphereMesh = SphereMesh.new()
		ball.radius = (shape as SphereShape3D).radius
		ball.height = ball.radius * 2.0
		return ball
	if shape is CylinderShape3D:
		var can: CylinderMesh = CylinderMesh.new()
		can.top_radius = (shape as CylinderShape3D).radius
		can.bottom_radius = can.top_radius
		can.height = (shape as CylinderShape3D).height
		return can
	return shape.get_debug_mesh()
