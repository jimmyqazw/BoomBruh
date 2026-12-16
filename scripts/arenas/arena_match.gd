extends ArenaRegistry
## Play the normal two-seat deathmatch on the selected arena. Page Up/Down changes maps.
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
	if key == null or not key.pressed or key.echo or key.keycode not in [KEY_PAGEUP, KEY_PAGEDOWN]:
		return
	var ids: Array[StringName] = MAPS.keys()
	var step: int = 1 if key.keycode == KEY_PAGEDOWN else -1
	switch_arena(ids[posmod(ids.find(active_id) + step, ids.size())])
	get_viewport().set_input_as_handled()

func _start_match(_id: StringName, map: Node3D) -> void:
	var match_loop := MATCH.instantiate() as GrayboxLoop
	match_loop.get_node("Arena").free()
	match_loop.spawn_points = map.get_node("SpawnPoints")
	match_loop.spawn_registry = self
	var drops := match_loop.get_node("PowerupSpawner") as PowerupSpawner
	drops.spawn_registry = self
	# Full arenas occupy more of the shadow atlas than the original training platform.
	var sun := match_loop.get_node("Sun") as DirectionalLight3D
	sun.shadow_enabled = false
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
