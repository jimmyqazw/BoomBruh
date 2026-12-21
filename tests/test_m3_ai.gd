extends Node3D

const PLAYER := preload("res://scenes/characters/player_graybox.tscn")
const BOMB := preload("res://scenes/weapons/bomb_basic.tscn")
var failures: int = 0

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failures += 1

func _ready() -> void:
	run.call_deferred()

func run() -> void:
	var target := PLAYER.instantiate() as SpazBody
	target.position = Vector3(3, 0.65, 0)
	add_child(target)
	target.set_physics_process(false)
	var bot := AIBrain.spawn(self, Vector3(-3, 0.65, 0), null)
	var brain := bot.get_node("Brain") as AIBrain
	if "--profile" in OS.get_cmdline_user_args():
		for i: int in 7:
			AIBrain.spawn(self, Vector3(-3 + i, 0.65, 2), null)
		return
	await ticks(45)
	check(brain.enemy == target and brain.input.move_vector().x > 0.0, "nearest human and pursuit")
	check(not brain.senses.safe(bot, Vector2.DOWN, 8.0), "unsupported path rejected")
	check(AIPerception.aim(Vector2(5,0), Vector2(0,2), 1.0).is_equal_approx(Vector2(5,3)), "lateral lead")
	check(AIPerception.aim(Vector2(INF,0), Vector2.ZERO, -1).is_zero_approx(), "invalid lead inputs")
	var bomb := BOMB.instantiate() as BombBase
	bomb.position = bot.position + Vector3(0.6, 0, 0)
	bomb.freeze = true
	add_child(bomb)
	await ticks(18)
	check(brain.input.move_vector().x < 0, "ground bomb overrides pursuit")
	bomb.queue_free()
	brain.reaction_seconds = -1
	brain.difficulty = NAN
	check(is_equal_approx(brain.interval(), 0.1), "bounded reaction and difficulty")
	check(AIBrain.spawn(null, Vector3.ZERO, null) == null, "invalid parent")
	brain.difficulty = 1
	for i: int in 30:
		brain.input.press(ControlSource.PUNCH)
		await ticks(3)
	check(bot.position.is_finite() and bot.velocity.is_finite(), "30 presses at 0.05s intervals")
	target.position = Vector3(10, 0.6, 0)
	target.get_node("Movement").set_physics_process(false)
	brain.difficulty = 1
	brain.reaction_seconds = 0.25
	await ticks(350)
	check(bot.position.x < 7 and bot.position.y > 0 and bot.velocity.is_finite(), "sustained chase stops at cliff")
	target.queue_free()
	await ticks(25)
	check(brain.input.move_vector() == Vector2.ZERO, "target removed")
	bot.queue_free()
	await ticks(3)
	var baseline := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 50:
		var transient := AIBrain.spawn(self, Vector3.ZERO, null)
		transient.queue_free()
		await ticks(1)
	check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) == baseline, "50 lifecycles zero orphans")
	get_tree().quit(1 if failures else 0)

func ticks(count: int) -> void:
	for i: int in roundi(count * Engine.physics_ticks_per_second / 60.0):
		await get_tree().physics_frame
