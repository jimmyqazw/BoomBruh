extends Node3D

const ICE := preload("res://scenes/arenas/arena_hockey.tscn")
const TURF := preload("res://scenes/arenas/arena_football.tscn")
const PLAYER := preload("res://scenes/characters/player_graybox.tscn")
var goals: Array[int] = []
var failed: bool = false

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failed = failed or not ok

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	EventBus.goal_entered.connect(func(team: int, _ball: Node3D): goals.append(team))
	var distances: Array[float] = []
	var baseline := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for scene: PackedScene in [ICE, TURF]:
		var arena := scene.instantiate() as Node3D
		add_child(arena)
		var player := PLAYER.instantiate() as SpazBody
		player.position.y = 0.65
		arena.add_child(player)
		await ticks(15)
		player.velocity.x = 3
		await ticks(100)
		distances.append(player.position.x)
		var puck := RigidBody3D.new()
		puck.collision_layer = 16
		puck.collision_mask = 1
		puck.freeze = true
		var collider := CollisionShape3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 0.2
		collider.shape = sphere
		puck.add_child(collider)
		arena.add_child(puck)
		goals.clear()
		puck.position = arena.get_node("WestGoal").position
		await ticks(5)
		check(goals.is_empty(), "unmarked throwable ignored")
		puck.position = Vector3.UP
		puck.add_to_group(&"sport_ball")
		await ticks(4)
		for goal: String in ["WestGoal", "EastGoal"]:
			puck.position = arena.get_node(goal).position
			await ticks(8)
		check(goals == [1,2], "one entry per goal during overlap")
		if scene == ICE:
			puck.position = Vector3(0, 0.25, 6.5)
			puck.freeze = false
			puck.linear_velocity = Vector3(0,0,6)
			await ticks(25)
			check(puck.linear_velocity.z < 0, "puck rebounds from board")
		arena.queue_free()
		await ticks(3)
	check(distances[0] > distances[1] * 2, "release slide, ice/turf metres: %s" % str(distances))
	check(not EventBus.publish_goal_entry(-1,null), "invalid goal")
	for i: int in 50:
		var arena: Node = (ICE if i % 2 else TURF).instantiate()
		add_child(arena)
		arena.queue_free()
		await ticks(3)
	check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == baseline, "50 arena cycles")
	get_tree().quit(1 if failed else 0)

func ticks(count: int) -> void:
	for index: int in roundi(count * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame
