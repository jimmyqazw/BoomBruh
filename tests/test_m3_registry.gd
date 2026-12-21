extends Node3D

const MATCH := preload("res://scenes/arena_match.tscn")
const PLAYER := preload("res://scenes/characters/player_graybox.tscn")
var failed: bool = false

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failed = failed or not ok

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	if "--profile" in OS.get_cmdline_user_args():
		var playable := MATCH.instantiate() as ArenaRegistry
		add_child(playable)
		await ticks(20)
		var bots: int = 0
		for i: int in 8:
			var marker := playable.reserve_spawn(ArenaRegistry.Kind.FREE_FOR_ALL)
			if marker == null:
				marker = playable.reserve_spawn(ArenaRegistry.Kind.WAVE)
			if marker == null:
				marker = playable.reserve_spawn(ArenaRegistry.Kind.ITEM)
			if marker != null:
				AIBrain.spawn(playable.arena, marker.position, preload("res://config/bots/tier1_brawler.tres"))
				bots += 1
		print("Benchmark bots: ", bots)
		if bots != 8:
			get_tree().quit(1)
		return
	var registry := ArenaRegistry.new()
	add_child(registry)
	check(not registry.switch_arena(&"unknown") and registry.reserve_spawn(ArenaRegistry.Kind.ITEM) == null, "empty registry")
	var baseline := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var ids := ArenaRegistry.MAPS.keys()
	for id: StringName in ids:
		registry.switch_arena(id)
		await ticks(4)
		var arena := registry.arena
		var supported: bool = true
		for kind: ArenaRegistry.Kind in [ArenaRegistry.Kind.TEAM, ArenaRegistry.Kind.FREE_FOR_ALL, ArenaRegistry.Kind.ITEM, ArenaRegistry.Kind.WAVE]:
			var folder: Node = arena.get_node(ArenaRegistry.ANCHORS[kind])
			for team: int in ([1, 2] if kind == ArenaRegistry.Kind.TEAM else [0]):
				var expected: int = 0
				for anchor: Node in folder.get_children():
					if team == 0 or anchor.get_meta(&"team") == team:
						expected += 1
				supported = supported and expected >= 2
				for i: int in expected:
					var marker := registry.reserve_spawn(kind, team)
					supported = supported and marker != null
					if marker != null and team != 0:
						supported = supported and marker.get_meta(&"team") == team
				supported = supported and registry.reserve_spawn(kind, team) == null
				await ticks(4)
		check(supported, "%s all anchors grounded, distinct, and exhaustible" % id)
		if id == &"bridgit":
			await bridge_crossing(arena)
		await bot_trial(arena)
		var fall := arena.get_node("FallZone") as Area3D
		check(fall.collision_layer == 2 and fall.collision_mask == 4, "fall filter " + str(id))
		if id == &"bridgit" or id == &"shroom":
			var offset := Vector3(0,0,1.6) if id == &"bridgit" else Vector3(9.0,0,4.5)  # just past the original-size 10 x 7 m cap
			var ray := PhysicsRayQueryParameters3D.create(offset + Vector3.UP*5, offset + Vector3.DOWN*3, 1)
			check(get_world_3d().direct_space_state.intersect_ray(ray).is_empty(), "open drop outside playing surface " + str(id))
	check(registry.reserve_spawn(ArenaRegistry.Kind.TEAM, -1) == null and registry.reserve_spawn(ArenaRegistry.Kind.TEAM, 0) == null, "invalid team")
	var blocker := StaticBody3D.new()
	blocker.collision_layer = 4
	var collider := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60, 3, 40)  # covers the widest arena
	collider.shape = box
	blocker.add_child(collider)
	blocker.position = registry.arena.get_node("SpawnPoints/Player1").position
	add_child(blocker)
	await ticks(3)
	check(registry.reserve_spawn(ArenaRegistry.Kind.WAVE) == null, "occupied points rejected")
	blocker.queue_free()
	await ticks(3)
	var danger := Area3D.new()
	danger.collision_layer = 2
	danger.collision_mask = 0
	var volume := CollisionShape3D.new()
	volume.shape = box
	danger.add_child(volume)
	danger.position = registry.arena.get_node("SpawnPoints/Player1").position
	add_child(danger)
	await ticks(3)
	check(registry.reserve_spawn(ArenaRegistry.Kind.FREE_FOR_ALL) == null, "supported ground inside a hazard rejected")
	danger.queue_free()
	registry.switch_arena(&"football")
	registry.switch_arena(&"crag")
	await ticks(4)
	check(registry.active_id == &"crag" and registry.get_child_count() == 1, "latest request wins")
	for i: int in 50:
		registry.switch_arena(ids[i % ids.size()])
		await ticks(3)
	check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == baseline, "50 switches zero orphan growth")
	registry.queue_free()
	await ticks(3)
	var playable := MATCH.instantiate() as ArenaRegistry
	add_child(playable)
	for id: StringName in ids:
		playable.switch_arena(id)
		await ticks(24)
		var game := playable.arena.get_node("MainGraybox") as GrayboxLoop
		var first := game.get_actor(1)
		var second := game.get_actor(2)
		var spawner := game.get_node("PowerupSpawner") as PowerupSpawner
		check(first != null and second != null and first.position.distance_to(second.position) > 1 and spawner.live_box_count() == 1, "playable match spawns both teams and item " + str(id))
		# Exercise the map-specific out-of-bounds contract with a real match subscriber.
		first.position.x = 50
		await ticks(4)
		check(game.get_score(2) == 1, "past side bounds scores once")
	get_tree().quit(1 if failed else 0)

func bridge_crossing(arena: Node3D) -> void:
	var actors: Array[SpazBody] = []
	for side: float in [-1.0, 1.0]:
		var actor := PLAYER.instantiate() as SpazBody
		actor.position = Vector3(side * 4.0, 0.64, side * 0.36)
		arena.add_child(actor)
		var control := ScriptedControlSource.new()
		actor.get_node("Movement").control = control
		control.set_move(Vector2(-side, 0.0))
		actors.append(actor)
	for frame: int in 300:
		await ticks(1)
		if actors[0].position.x > 3 and actors[1].position.x < -3:
			break
	check(actors[0].position.x > 3 and actors[1].position.x < -3 and actors[0].is_on_floor() and actors[1].is_on_floor(), "two lanes across the bridge")
	for actor: SpazBody in actors:
		actor.queue_free()
	await ticks(3)

func bot_trial(arena: Node3D) -> void:
	var target := PLAYER.instantiate() as SpazBody
	var anchor := arena.get_node("SpawnPoints/Player1") as Marker3D
	target.position = Vector3(0, anchor.position.y, 0)
	arena.add_child(target)
	var bots: Array[SpazBody] = []
	for node: Node in arena.get_node("SpawnPoints").get_children().slice(0, 8):
		var marker := node as Marker3D
		bots.append(AIBrain.spawn(arena, marker.position, null))
	await ticks(120)
	var stable: bool = true
	for bot: SpazBody in bots:
		stable = stable and bot.position.is_finite() and bot.velocity.is_finite() and not bot.get_node("Health").is_dead
		bot.queue_free()
	check(stable, "eight live bots with finite motion on " + arena.name)
	target.queue_free()
	await ticks(3)

func ticks(n: int) -> void:
	for i: int in roundi(n * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame
