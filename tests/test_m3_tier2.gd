extends Node3D

const PLAYER := preload("res://scenes/characters/player_graybox.tscn")
const STICKY := preload("res://config/bots/tier2_sticky.tres")
const IMPACT := preload("res://config/bots/tier2_impact.tres")
const EXPLODEY := preload("res://config/bots/tier2_explodey.tres")
const HEAVY := preload("res://config/bots/tier2_heavy.tres")
var thrown: PackedScene
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	var player := PLAYER.instantiate() as SpazBody
	player.position = Vector3(2, 0.65, 0)
	add_child(player)
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--play="):
			var path := "res://config/bots/%s.tres" % arg.trim_prefix("--play=")
			if not ResourceLoader.exists(path):
				get_tree().quit(1)
				return
			AIBrain.spawn(self, Vector3(-3, 0.65, 0), load(path) as BotProfile)
			return
	EventBus.body_thrown.connect(func(_who: Node3D, body: Node3D, _velocity: Vector3):
		thrown = load(body.scene_file_path) as PackedScene)
	for profile: Tier2BotProfile in [STICKY, IMPACT, EXPLODEY, HEAVY]:
		player.position = Vector3(2, 0.65, 0)
		var distance: float = 4.5 if profile == IMPACT else 3.0
		var bot := AIBrain.spawn(self, Vector3(2 - distance, 0.65, 0), profile)
		var brain := bot.get_node("Brain") as AIBrain
		brain.rng.seed = 123
		brain.reaction_seconds = 0.05
		var status := bot.get_node("Status") as StatusComponent
		var hp := bot.get_node("Health") as HealthComponent
		thrown = null
		if profile == EXPLODEY:
			check(status.is_cursed(), "spawn curse")
			await ticks(100)
			check(hp.is_dead, "contact detonated before five seconds")
		elif profile == HEAVY:
			check(hp.current_health == 180 and status.shield_points() > 0 and status.punch_multiplier() > 1, "heavy health, shield and gloves")
			await ticks(30)
			check(is_equal_approx(brain.input.move_vector().length(), 1.0) and brain.input.run_strength() == 0.0, "heavy walks inside its 4 m run distance")
		else:
			await ticks(200)  # original throw_rate 1.0: the wait before a throw runs up to 2.1 s
			check(thrown == profile.bomb_scene and status.bomb_capacity() == 3, "thrown scene " + profile.resource_path)
		bot.queue_free()
		player.queue_free()
		for node: Node in get_children():
			if node is BombBase:
				node.queue_free()
		await ticks(4)
		player = PLAYER.instantiate()
		add_child(player)
	# An allied bot can share the spawn pad while the curse counts down.
	player.queue_free()
	await ticks(3)
	var cursed := AIBrain.spawn(self, Vector3(0, 0.65, 0), EXPLODEY)
	var ally := AIBrain.spawn(self, Vector3(0, 0.65, 0), HEAVY)
	var cursed_health := cursed.get_node("Health") as HealthComponent
	var cursed_brain := cursed.get_node("Brain") as AIBrain
	cursed_brain.set_physics_process(false)
	for i: int in 30:
		cursed_brain.input.press(ControlSource.PUNCH)
		await ticks(3)
	check(not cursed_health.is_dead, "allied overlap and 30 input bursts")
	await ticks(220)
	check(cursed_health.is_dead, "five second fuse without human contact")
	cursed.queue_free()
	ally.queue_free()
	await ticks(3)
	var baseline := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var profiles: Array[BotProfile] = [STICKY, IMPACT, EXPLODEY, HEAVY]
	for i: int in 50:
		var bot := AIBrain.spawn(self, Vector3.ZERO, profiles[i % 4])
		bot.queue_free()
		await ticks(1)
	check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == baseline, "50 spawn cycles")
	get_tree().quit(1 if failures else 0)

func ticks(count: int) -> void:
	for i: int in roundi(count * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame
