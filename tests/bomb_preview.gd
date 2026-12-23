extends ArenaRegistry
## Bomb close-up preview (PO review of the fuse, its spark and the shell). Basic, ice and sticky
## bombs sit lit on a real arena under its own look (ArenaLook); their fuses burn and restart.
##   godot --path . res://tests/bomb_preview.tscn -- [--arena=football]
## Left/Right orbit · Up/Down zoom · Space relight

const SCENES: Array[String] = [
	"res://scenes/weapons/bomb_basic.tscn",
	"res://scenes/weapons/bomb_ice.tscn",
	"res://scenes/weapons/bomb_sticky.tscn",
]

var _env: Environment
var _sun: DirectionalLight3D
var _lens: LensEffects
var _camera: Camera3D
var _yaw: float = 0.35
var _distance: float = 2.6
var _ground: Vector3 = Vector3.ZERO
var _bombs: Array[BombBase] = []


func _ready() -> void:
	var arena_id: String = "football"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--arena="):
			arena_id = arg.trim_prefix("--arena=")
	var world := WorldEnvironment.new()
	_env = Environment.new()
	world.environment = _env
	add_child(world)
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-55, -30, 0)
	_sun.shadow_enabled = true
	add_child(_sun)
	_lens = LensEffects.new()
	add_child(_lens)
	_camera = Camera3D.new()
	_camera.fov = 40.0
	add_child(_camera)
	arena_changed.connect(_on_arena)
	if not switch_arena(StringName(arena_id)):
		switch_arena(&"football")


func _on_arena(id: StringName, _map: Node3D) -> void:
	var look: ArenaLook = ArenaLook.of(id)
	if look != null:
		look.apply(_env, _sun, _lens)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var query := PhysicsRayQueryParameters3D.create(Vector3(0, 20, 0), Vector3(0, -20, 0))
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	_ground = hit["position"] if not hit.is_empty() else Vector3.ZERO
	_relight()


func _relight() -> void:
	for bomb: BombBase in _bombs:
		if is_instance_valid(bomb):
			bomb.queue_free()
	_bombs.clear()
	for i: int in SCENES.size():
		var bomb := (load(SCENES[i]) as PackedScene).instantiate() as BombBase
		bomb.freeze = true
		add_child(bomb)
		bomb.global_position = _ground + Vector3((i - 1) * 0.9, 0.3, 0.0)
		_bombs.append(bomb)


func _process(delta: float) -> void:
	if Input.is_key_pressed(KEY_LEFT):
		_yaw -= delta
	if Input.is_key_pressed(KEY_RIGHT):
		_yaw += delta
	if Input.is_key_pressed(KEY_UP):
		_distance = maxf(0.8, _distance - delta * 2.0)
	if Input.is_key_pressed(KEY_DOWN):
		_distance = minf(8.0, _distance + delta * 2.0)
	var focus: Vector3 = _ground + Vector3(0.0, 0.4, 0.0)
	_camera.global_position = focus + Vector3(sin(_yaw), 0.45, cos(_yaw)) * _distance
	_camera.look_at(focus)
	for bomb: BombBase in _bombs:
		if is_instance_valid(bomb) and bomb.get_fuse_time_left() < 0.4:
			_relight()
			break


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_SPACE:
		_relight()
