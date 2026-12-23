extends ArenaRegistry
## Explosion sound demo (PO review): real bombs burn and go off in the game, heard through the game's own
## AudioManager from the game camera's distance. Each sound in turn, then a chain, then a TNT-sized blast.
##   godot --path . res://tests/explosion_sound_demo.tscn
## 1-4 one bomb with that sound · 5 chain · 6 TNT · Space start over

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const NAMES: Array[String] = ["1 變化版", "2 變化版（略低）", "3 變化版（略高）", "4 主音色", "5 連環爆（隨機）", "6 TNT 大爆炸"]
const MODELS: Array[String] = ["googly_penguin", "teddy_bear", "plush_dog"]
const FUSE_S: float = 1.2
const GAP_S: float = 4.2
## The game camera stands 26-36 m from the action.
const CAMERA_AT: float = 27.0

var _env := Environment.new()
var _sun := DirectionalLight3D.new()
var _lens := LensEffects.new()
var _camera := Camera3D.new()
var _audio := AudioManager.new()
var _label := Label.new()
var _sounds: Array = []
var _ground := Vector3.ZERO
var _actors: Array[SpazBody] = []
var _next: int = 0
var _count: int = NAMES.size()
var _left: float = INF


func _ready() -> void:
	var world := WorldEnvironment.new()
	world.environment = _env
	add_child(world)
	_sun.rotation_degrees = Vector3(-55, -30, 0)
	_sun.shadow_enabled = true
	add_child(_sun)
	add_child(_lens)
	_camera.fov = 22.0
	add_child(_camera)
	add_child(VfxPool.new())
	add_child(_audio)
	_sounds = _audio._streams[&"explosion"].duplicate()
	var hud := CanvasLayer.new()
	add_child(hud)
	_label.position = Vector2(20, 14)
	_label.add_theme_font_size_override(&"font_size", 30)
	_label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_label.add_theme_constant_override(&"outline_size", 8)
	hud.add_child(_label)
	arena_changed.connect(_on_arena)
	switch_arena(&"football")


func _on_arena(id: StringName, _map: Node3D) -> void:
	ArenaLook.of(id).apply(_env, _sun, _lens)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(Vector3(0, 20, 0), Vector3(0, -20, 0)))
	_ground = hit.get("position", Vector3.ZERO)
	_camera.look_at_from_position(_ground + Vector3(0.0, 0.62, 0.8).normalized() * CAMERA_AT, _ground + Vector3.UP)
	_left = 1.0


func _process(delta: float) -> void:
	_left -= delta
	if _left <= 0.0:
		_left = GAP_S
		_show(_next % _count)
		_next += 1


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode >= KEY_1 and key.keycode < KEY_1 + _count:
		_next = key.keycode - KEY_1
		_left = 0.0
	elif key.keycode == KEY_SPACE:
		_next = 0
		_left = 0.0


func _show(which: int) -> void:
	_label.text = NAMES[which] + "\n1-6 指定播放 · 空白鍵 從頭開始"
	for actor: SpazBody in _actors:
		if is_instance_valid(actor):
			actor.queue_free()
	_actors.clear()
	for i: int in MODELS.size():
		var actor := PLAYER.instantiate() as SpazBody
		var way := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / MODELS.size())
		actor.position = _ground + way * 1.5 + Vector3.UP * 0.6
		add_child(actor)
		actor.model = load("res://assets/models/characters/%s/%s_high.glb" % [MODELS[i], MODELS[i]])
		_actors.append(actor)
	_audio._streams[&"explosion"] = [_sounds[which]] if which < _sounds.size() else _sounds
	if which == 4:
		for i: int in 5:
			_bomb(Vector3(i * 1.3 - 2.6, 0.4, (i % 2) * 1.2 - 0.6), FUSE_S + i * 0.32)
	else:
		_bomb(Vector3(0, 0.4, 0), FUSE_S)
		if which == 5:
			await get_tree().create_timer(FUSE_S, false).timeout
			EventBus.publish_explosion(_ground + Vector3.UP * 0.3, 2.9)


func _bomb(at: Vector3, fuse: float) -> void:
	var bomb := BOMB.instantiate() as BombBase
	bomb.position = _ground + at
	add_child(bomb)
	bomb._fuse_remaining = fuse
