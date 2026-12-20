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
		actor.queue_free()
		await ticks(2)
		if scene == CASTLE:
			for side: float in [-1.0, 1.0]:
				await climb(arena, side)
		arena.queue_free()
		await ticks(3)
	get_tree().quit(1 if failed else 0)

## PO 2026-12-20: every level of the castle is reachable on foot, with room to stand before each ramp.
func climb(arena: Node3D, side: float) -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var foot := Vector3(side * 6.9, 8.43, 0.65)
	var query := PhysicsShapeQueryParameters3D.new()
	var room := CylinderShape3D.new()
	room.radius = 0.95
	room.height = 1.6
	query.shape = room
	query.collision_mask = 1
	query.transform.origin = foot + Vector3(0.0, 1.0, 0.0)
	check(space.intersect_shape(query).is_empty(), "clear landing in front of the tower ramp, side %d" % int(side))
	var floor_all: bool = true
	for angle: int in 12:
		var at: Vector3 = foot + Vector3(0.9, 0.5, 0.0).rotated(Vector3.UP, TAU * angle / 12.0)
		floor_all = floor_all and not space.intersect_ray(PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN, 1)).is_empty()
	check(floor_all, "the landing has floor 0.9 m around, side %d" % int(side))
	var actor := PLAYER.instantiate() as CharacterBody3D
	actor.position = Vector3(side * 1.25, 7.6, 4.2)
	arena.add_child(actor)
	var control := ScriptedControlSource.new()
	actor.get_node("Movement").control = control
	for goal: Vector3 in [Vector3(1.25, 8.43, -0.6), Vector3(3.5, 8.43, 0.2), Vector3(6.9, 8.43, 0.6), Vector3(6.9, 10.43, -4.5), Vector3(3.6, 10.43, -4.5)]:
		var target := Vector3(goal.x * side, goal.y, goal.z)
		var arrived: bool = false
		for i: int in 600:
			var to: Vector3 = target - actor.position
			if Vector2(to.x, to.z).length() < 0.3:
				arrived = absf(actor.position.y - 0.6 - goal.y) < 0.35
				break
			control.set_move(Vector2(to.x, to.z).normalized())
			await ticks(1)
		check(arrived, "walks (no jump) to %s, at %s" % [target, actor.position])
		if not arrived:
			break
	actor.queue_free()
	await ticks(2)

func ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame
