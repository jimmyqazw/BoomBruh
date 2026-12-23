extends ArenaRegistry
## Flag look preview (PO review): three characters stand, walk and turn with a flag, and a loose flag is
## knocked again and again. On a real arena under its own look.
##   godot --path . res://tests/flag_preview.tscn -- [--characters=googly_penguin,teddy_bear,plush_dog]
## Left/Right orbit · Up/Down zoom

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const FLAG: PackedScene = preload("res://scenes/items/game_flag.tscn")
const COLORS: Array[Color] = [Color(0.9, 0.2, 0.2), Color(0.2, 0.4, 0.9), Color.WHITE]


class Walk extends ControlSource:
	var way: Vector2 = Vector2.ZERO
	func move_vector() -> Vector2:
		return way


var _characters: PackedStringArray = ["googly_penguin", "teddy_bear", "plush_dog"]
var _env: Environment = Environment.new()
var _sun: DirectionalLight3D = DirectionalLight3D.new()
var _lens: LensEffects = LensEffects.new()
var _camera: Camera3D = Camera3D.new()
var _yaw: float = 0.5
var _distance: float = 6.0
var _ground: Vector3 = Vector3.ZERO
var _walks: Array[Walk] = []
var _loose: GameFlag
var _clock: float = 0.0
var _hits: int = 0


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--characters="):
			_characters = arg.trim_prefix("--characters=").split(",")
		elif arg.begins_with("--distance="):
			_distance = arg.trim_prefix("--distance=").to_float()
	var world := WorldEnvironment.new()
	world.environment = _env
	add_child(world)
	_sun.rotation_degrees = Vector3(-55, -30, 0)
	_sun.shadow_enabled = true
	add_child(_sun)
	add_child(_lens)
	_camera.fov = 40.0
	add_child(_camera)
	arena_changed.connect(_on_arena)
	switch_arena(&"football")


func _on_arena(id: StringName, _map: Node3D) -> void:
	ArenaLook.of(id).apply(_env, _sun, _lens)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(Vector3(0, 20, 0), Vector3(0, -20, 0)))
	_ground = hit.get("position", Vector3.ZERO)
	for i: int in _characters.size():
		var actor := PLAYER.instantiate() as SpazBody
		actor.position = _ground + Vector3((i - 1) * 1.7, 1.0, 0.0)
		actor.rotation.y = PI
		add_child(actor)
		actor.model = load("res://assets/models/characters/%s/%s_high.glb" % [_characters[i], _characters[i]])
		var walk := Walk.new()
		(actor.get_node("Movement") as MovementComponent).control = walk
		_walks.append(walk)
		var flag := _flag(actor.position + Vector3(0.0, 0.5, 0.4), i)
		await get_tree().physics_frame
		(actor.get_node("Carry") as CarryComponent)._attach(flag)
	_loose = _flag(_ground + Vector3(3.4, 0.6, 0.0), 2)
	_clock = 0.0


func _flag(at: Vector3, look: int) -> GameFlag:
	var flag := FLAG.instantiate() as GameFlag
	flag.color = COLORS[look % COLORS.size()]
	flag.position = at
	add_child(flag)
	return flag


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_loose):
		return
	_clock += delta
	var beat: float = fmod(_clock, 6.0)
	for walk: Walk in _walks:
		walk.way = Vector2.ZERO if beat < 2.0 else (Vector2.DOWN if beat < 3.0 else (Vector2.RIGHT if beat < 4.0 else (Vector2.UP if beat < 5.0 else Vector2.LEFT)))
	if int(_clock / 2.0) > _hits:
		_hits = int(_clock / 2.0)
		_loose.knock(_loose.global_position + Vector3(-1.0, 1.0, 0.0), Vector3(5.0, 0.0, 0.0))


func _process(delta: float) -> void:
	_yaw += delta * (float(Input.is_key_pressed(KEY_RIGHT)) - float(Input.is_key_pressed(KEY_LEFT)))
	_distance = clampf(_distance + delta * 3.0 * (float(Input.is_key_pressed(KEY_DOWN)) - float(Input.is_key_pressed(KEY_UP))), 2.0, 14.0)
	var focus: Vector3 = _ground + Vector3(0.6, 1.0, 0.0)
	_camera.global_position = focus + Vector3(sin(_yaw), 0.35, cos(_yaw)) * _distance
	_camera.look_at(focus)
