class_name ArenaBackdrop
extends SubViewportContainer
## Behind the menus (T-710): one of the arenas itself, empty, in its own light, the camera drifting slowly round it.
## A new arena in the catalog can appear here by itself. clear() takes it away while a game runs.

const DRIFT: float = 0.035
const SWAY: float = 0.35

var arena_id: StringName = &""

var _view: SubViewport
var _camera: Camera3D
var _environment: Environment
var _sun: DirectionalLight3D
var _map: Node3D
var _span: float = 14.0
var _time: float = 0.0


func _init() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_2X
	add_child(_view)
	var world: WorldEnvironment = WorldEnvironment.new()
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_COLOR
	_environment.background_color = Color(0.45, 0.37, 0.31)
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_color = Color(0.7, 0.7, 0.75)
	world.environment = _environment
	_view.add_child(world)
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-55, -30, 0)
	_sun.shadow_enabled = true
	_view.add_child(_sun)
	_camera = Camera3D.new()
	_camera.fov = 40.0
	_view.add_child(_camera)
	_camera.current = true
	_place()


func _process(delta: float) -> void:
	if _map != null and is_visible_in_tree():
		_time += delta
		_place()


## Shows an arena, any of them without an id. False when it cannot.
func show_arena(id: StringName = &"") -> bool:
	clear()
	var all: Array[ArenaEntry] = ContentCatalog.arenas()
	var entry: ArenaEntry = ContentCatalog.arena(id) if id != &"" else (all.pick_random() if not all.is_empty() else null)
	var scene: PackedScene = entry.scene() if entry != null else null
	if scene == null:
		return false
	_map = scene.instantiate() as Node3D
	if _map == null:
		return false
	_map.process_mode = Node.PROCESS_MODE_DISABLED             # a picture, not a game: no events, no physics
	_view.add_child(_map)
	arena_id = entry.arena_id
	var look: ArenaLook = ArenaLook.of(arena_id)
	if look != null:
		look.apply(_environment, _sun)
	var focus: Vector2 = _map.get_meta(&"focus_size", Vector2(20, 14))
	_span = maxf(focus.y, focus.x / 1.6)
	return true


func clear() -> void:
	if is_instance_valid(_map):
		_view.remove_child(_map)
		_map.queue_free()
	_map = null
	arena_id = &""


func _place() -> void:
	var turn: float = sin(_time * DRIFT * TAU) * SWAY
	# From high enough to see the whole arena between the title and the buttons.
	_camera.look_at_from_position(Vector3(0, 0.76, 0.65).rotated(Vector3.UP, turn) * _span * 2.3, Vector3.ZERO)
