extends Node3D

const CASTLE := preload("res://scenes/arenas/arena_crag.tscn")
const ROOF := preload("res://scenes/arenas/arena_rampage.tscn")
const PLAYER := preload("res://scenes/characters/player_graybox.tscn")
var failed: bool = false

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failed = failed or not ok

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	for scene: PackedScene in [CASTLE, ROOF]:
		var arena := scene.instantiate() as Node3D
		add_child(arena)
		await ticks(4)
		var west: Vector3 = arena.get_node("SpawnPoints/Player1").position
		var east: Vector3 = arena.get_node("SpawnPoints/Player2").position
		var nav_map: RID = get_world_3d().navigation_map
		var region := arena.get_node("Navigation") as NavigationRegion3D
		# Region registration is asynchronous even in a fixed-FPS headless trial.
		for frame: int in 240:
			if NavigationServer3D.map_get_iteration_id(nav_map) > 0 and NavigationServer3D.map_get_closest_point_owner(nav_map, west) == region.get_rid():
				break
			await ticks(1)
		var path := NavigationServer3D.map_get_path(nav_map, west, east, true)
		check(path.size() >= 2 and path[-1].distance_to(east) < 0.75, "connected navigation " + arena.name)
		var actor := PLAYER.instantiate() as CharacterBody3D
		actor.position = west
		arena.add_child(actor)
		var control := ScriptedControlSource.new()
		actor.get_node("Movement").control = control
		control.set_move(Vector2.RIGHT)
		# Crag's pit between the castle blocks is 1 m wide, as in the original: it takes a running jump.
		control.set_run(1.0)
		var jumped: bool = false
		var airborne: bool = false
		for i: int in 650:
			await ticks(1)
			if not jumped and actor.position.x >= -1 and actor.is_on_floor():
				control.press(ControlSource.JUMP)
				jumped = true
			if jumped and not actor.is_on_floor():
				airborne = true
			if actor.position.x >= east.x:
				break
		check(actor.position.x >= east.x and absf(actor.position.y - east.y) < 0.2 and airborne and actor.is_on_floor(), "walk and jump across " + arena.name)
		arena.queue_free()
		await ticks(3)
	get_tree().quit(1 if failed else 0)

func ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame
