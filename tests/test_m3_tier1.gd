extends Node3D

const PLAYER := preload("res://scenes/characters/player_graybox.tscn")
const BRAWLER := preload("res://config/bots/tier1_brawler.tres")
const BOMBER := preload("res://config/bots/tier1_bomber.tres")
const CHARGER := preload("res://config/bots/tier1_charger.tres")
var failures: int = 0
var punches: int = 0
var throws: int = 0
## Punches thrown while the brain was still in its charge (characters block each other now, so the
## charger can no longer run through its target and start a fresh charge before the check).
var charge_punches: int = 0
var current_brain: AIBrain

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	var player := PLAYER.instantiate() as SpazBody
	player.position = Vector3(4, 0.65, 0)
	add_child(player)
	EventBus.punch_thrown.connect(func(actor: Node3D):
		punches += 1
		if is_instance_valid(current_brain) and actor == current_brain.get_parent() and current_brain.charging:
			charge_punches += 1)
	EventBus.body_thrown.connect(func(_actor: Node3D, _body: Node3D, _v: Vector3): throws += 1)
	for profile: BotProfile in [BRAWLER, BOMBER, CHARGER]:
		var bot := AIBrain.spawn(self, Vector3(-5 if profile == CHARGER else -2, 0.65, 0), profile)
		var brain := bot.get_node("Brain") as AIBrain
		brain.rng.seed = 123
		brain.reaction_seconds = 0.1
		current_brain = brain
		charge_punches = 0
		punches = 0
		throws = 0
		if profile == CHARGER:
			player.position.x = 5.7
		# Original throw_rate 1.0: the wait before a throw runs up to 2.1 s (same window as tier2),
		# so the first throw does not hinge on the brain's instance-id start offset.
		await ticks(200 if profile == BOMBER else 260)
		match profile:
			BRAWLER: check(punches > 0 and throws == 0 and brain.input.run_strength() == 0, "walk and punch")
			BOMBER: check(throws > 0 and brain.carry != null and bot.get_node("Status").bomb_capacity() == 3, "ranged throw and capacity")
			CHARGER: check(charge_punches > 0, "charge into punch")
		bot.queue_free()
		player.queue_free()
		await ticks(3)
		player = PLAYER.instantiate()
		player.position = Vector3(4, 0.65, 0)
		add_child(player)
		for body: Node in get_children():
			if body is BombBase:
				body.queue_free()
	await ticks(2)
	var baseline := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 50:
		var profiles: Array[BotProfile] = [BRAWLER, BOMBER, CHARGER]
		var bot := AIBrain.spawn(self, Vector3.ZERO, profiles[i % 3])
		bot.queue_free()
		await ticks(1)
	check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == baseline, "50 spawn cycles")
	get_tree().quit(1 if failures else 0)

func ticks(count: int) -> void:
	for i: int in roundi(count * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame
