extends ArenaRegistry
## Play the normal two-seat deathmatch on the selected arena. B changes maps (Shift+B back).
const MATCH := preload("res://scenes/main_graybox.tscn")
@export var starting_arena: StringName = &"shroom"

func _ready() -> void:
	arena_changed.connect(_start_match)
	var selected: StringName = starting_arena
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--arena="):
			selected = StringName(arg.trim_prefix("--arena="))
	if not switch_arena(selected):
		switch_arena(&"shroom")

func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_B:
		return
	var ids: Array[StringName] = MAPS.keys()
	var step: int = -1 if key.shift_pressed else 1
	switch_arena(ids[posmod(ids.find(active_id) + step, ids.size())])
	get_viewport().set_input_as_handled()

func _start_match(id: StringName, map: Node3D) -> void:
	var match_loop := MATCH.instantiate() as GrayboxLoop
	match_loop.get_node("Arena").free()
	match_loop.spawn_points = map.get_node("SpawnPoints")
	match_loop.spawn_registry = self
	var music := match_loop.get_node_or_null(^"Music") as MusicManager
	if music != null:
		music.set_arena(id)
	var drops := match_loop.get_node("PowerupSpawner") as PowerupSpawner
	drops.spawn_registry = self
	var look: ArenaLook = ArenaLook.of(id)
	if look != null:
		var world := match_loop.get_node("WorldEnvironment") as WorldEnvironment
		world.environment = world.environment.duplicate() as Environment
		look.apply(world.environment, match_loop.get_node("Sun") as DirectionalLight3D, _lens())
	var camera := match_loop.get_node("Camera") as Camera3D
	var size: Vector2 = map.get_meta(&"focus_size")
	var marker := map.get_node("SpawnPoints/Player1") as Marker3D
	var centre := Vector3(0, marker.position.y - 0.6, 0)
	var viewport_size: Vector2 = get_viewport().get_visible_rect().size
	var aspect: float = viewport_size.x / maxf(1.0, viewport_size.y)
	var span: float = maxf(size.y, size.x / maxf(aspect, 0.1))
	camera.position = centre + Vector3(0, 0.68, 0.74).normalized() * span * 1.2
	camera.look_at_from_position(camera.position, centre)
	map.add_child(match_loop)


## The one lens (vignette and far blur) over the picture, made on first use.
func _lens() -> LensEffects:
	var lens: LensEffects = get_node_or_null(^"LensEffects") as LensEffects
	if lens == null:
		lens = LensEffects.new()
		add_child(lens)
	return lens
