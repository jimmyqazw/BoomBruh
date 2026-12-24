extends ArenaRegistry
## What the T-728 looks are like in a real arena: gloves on the hands, the shield, and the ice bomb's blast.
##   godot --path . res://tests/view_powerup_looks.tscn -- [--arena=football] [--shots=/some/folder]
## Without --shots it repeats until closed. The blast goes through EventBus, so its sound plays too.

const BODY: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const LOOKS: Array[String] = ["teddy_bear", "plush_penguin", "plush_cat", "plush_dog"]
const POWERUPS: Array[StringName] = [&"gloves", &"shield", &"", &"gloves"]
const ICE: WeaponResource = preload("res://config/weapons/ice_bomb.tres")

var _shots: String = ""
var _actors: Array[SpazBody] = []
var _keys: Array[ScriptedControlSource] = []
var _camera: Camera3D
var _env: Environment
var _sun: DirectionalLight3D
var _lens: LensEffects


func _ready() -> void:
	var arena_id: StringName = &"football"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--arena="):
			arena_id = StringName(arg.trim_prefix("--arena="))
		elif arg.begins_with("--shots="):
			_shots = arg.trim_prefix("--shots=")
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
	add_child(VfxPool.new())
	add_child(AudioManager.new())
	switch_arena(arena_id)
	var look: ArenaLook = ArenaLook.of(arena_id)
	if look != null:
		look.apply(_env, _sun, _lens)
	_run.call_deferred()


func _run() -> void:
	for i: int in 3:
		await get_tree().physics_frame
	var query := PhysicsRayQueryParameters3D.create(Vector3(0, 20, 0), Vector3(0, -20, 0))
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	var ground: Vector3 = hit.get("position", Vector3.ZERO)
	for i: int in LOOKS.size():
		var actor := BODY.instantiate() as SpazBody
		actor.model = load("res://assets/models/characters/%s/%s.glb" % [LOOKS[i], LOOKS[i]])
		actor.position = ground + Vector3((i - 1.5) * 2.0, SpazBody.STAND_HEIGHT, 0.0)
		var keys := ScriptedControlSource.new()
		(actor.get_node(^"Movement") as MovementComponent).control = keys
		actor.rotation.y = PI
		add_child(actor)
		_actors.append(actor)
		_keys.append(keys)
	_look_at(ground + Vector3(0, 0.6, 0), 6.5, 20.0)
	await get_tree().create_timer(0.8).timeout
	while true:
		for i: int in _actors.size():
			if POWERUPS[i] != &"":
				EventBus.publish_powerup_pickup(_actors[i], POWERUPS[i])
		await get_tree().create_timer(0.6).timeout
		await _shot("worn")
		_look_at(_actors[0].global_position, 2.4, 12.0)
		await get_tree().create_timer(0.1).timeout
		await _shot("gloves")
		_actors[0].punch()
		await get_tree().create_timer(0.12).timeout
		await _shot("punch")
		_look_at(_actors[1].global_position, 3.2, 15.0)
		await get_tree().create_timer(0.1).timeout
		await _shot("shield")
		var health := _actors[1].get_node(^"Health") as HealthComponent
		EventBus.publish_entity_hit(_actors[1], health.max_health() * 0.1, 0.0)
		await get_tree().create_timer(0.03).timeout
		await _shot("shield_hit")
		var at: Vector3 = ground + Vector3(0.0, 0.35, 3.5)
		_look_at(at, 8.0, 32.0)
		await get_tree().create_timer(0.1).timeout
		EventBus.publish_explosion(at, ICE.explosion_radius, ICE.status_effect)
		var age: float = 0.0
		for wait: float in [0.04, 0.1, 0.2, 0.4, 0.9, 1.5, 2.5]:
			await get_tree().create_timer(wait - age).timeout
			age = wait
			await _shot("ice_%.2f" % wait)
		if _shots != "":
			get_tree().quit()
			return
		await get_tree().create_timer(1.5).timeout
		_look_at(ground + Vector3(0, 0.6, 0), 6.5, 20.0)


func _look_at(at: Vector3, far: float, down: float) -> void:
	_camera.position = at + Vector3(0.0, sin(deg_to_rad(down)), cos(deg_to_rad(down))) * far
	_camera.look_at(at)


func _shot(title: String) -> void:
	if _shots == "":
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_shots.path_join(title + ".png"))
