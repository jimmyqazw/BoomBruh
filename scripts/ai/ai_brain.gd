class_name AIBrain
extends Node
## Attach to a player character. An empty profile gives a walking melee opponent.
@export var profile: BotProfile
@export_range(0.0, 1.0) var difficulty: float = 1.0
@export_range(0.05, 1.0) var reaction_seconds: float = 0.25
@export var dodge_bombs: bool = true
var actor: CharacterBody3D
var movement: MovementComponent
var carry: CarryComponent
var enemy: CharacterBody3D
var input := ScriptedControlSource.new()
var senses := AIPerception.new()
var rng := RandomNumberGenerator.new()
var charging: bool = false
var throw_wait: float = 0.0
var retreat_left: float = 0.0
var _previous: ControlSource
var _remaining: float
var _health: HealthComponent

## Factory for arenas, wave spawners and tests. Spawn stats are applied before _ready.
static func spawn(parent: Node3D, position_in_parent: Vector3, tactics: BotProfile) -> CharacterBody3D:
	if not AIPerception.live(parent) or not position_in_parent.is_finite():
		return null
	var bot := preload("res://scenes/characters/player_graybox.tscn").instantiate() as CharacterBody3D
	bot.position = position_in_parent
	var brain := AIBrain.new()
	brain.name = "Brain"
	brain.profile = tactics
	if tactics != null:
		tactics.prepare(bot)
	bot.add_child(brain)
	parent.add_child(bot)
	return bot

func _ready() -> void:
	actor = get_parent() as CharacterBody3D
	if not AIPerception.live(actor):
		set_physics_process(false)
		return
	movement = actor.get_node_or_null("Movement") as MovementComponent
	carry = actor.get_node_or_null("Carry") as CarryComponent
	_health = actor.get_node_or_null("Health") as HealthComponent
	if not AIPerception.live(movement) or not AIPerception.live(carry) or not AIPerception.live(_health):
		set_physics_process(false)
		return
	if profile == null:
		profile = BotProfile.new()
	actor.add_to_group(&"ai_bots")
	_previous = movement.control
	movement.control = input
	profile.equip(actor)
	_remaining = interval() + float(get_instance_id() % 5) * 0.05

func _exit_tree() -> void:
	input.release_all()
	if AIPerception.live(movement) and movement.control == input:
		movement.control = _previous
	if AIPerception.live(actor):
		actor.remove_from_group(&"ai_bots")

func interval() -> float:
	var delay: float = clampf(reaction_seconds, 0.05, 1.0) if is_finite(reaction_seconds) else 0.25
	return delay * lerpf(2.0, 1.0, skill())

func skill() -> float:
	return clampf(difficulty, 0.0, 1.0) if is_finite(difficulty) else 0.0

func _physics_process(delta: float) -> void:
	if not AIPerception.live(actor) or not AIPerception.live(_health) or _health.is_dead or not AIPerception.live(carry) or not AIPerception.live(movement):
		input.release_all()
		return
	if not is_finite(delta) or delta <= 0.0:
		return
	throw_wait = maxf(0.0, throw_wait - delta)
	retreat_left = maxf(0.0, retreat_left - delta)
	_remaining -= delta
	if _remaining > 0.0:
		return
	_remaining = interval()
	input.release_all()
	if dodge_bombs:
		var danger: BombBase = senses.threat(actor, carry.held_body())
		if danger != null:
			var away: Vector2 = AIPerception.flat(actor.global_position - AIPerception.blast_position(danger))
			steer(Vector2.RIGHT if away.is_zero_approx() else away, 1.0, true)
			return
	enemy = senses.target(actor)
	if AIPerception.live(enemy):
		profile.decide(self, AIPerception.flat(enemy.global_position - actor.global_position))

func steer(desired: Vector2, strength: float, run: bool = false) -> bool:
	if desired.is_zero_approx() or not desired.is_finite() or not is_finite(strength):
		return false
	var velocity := AIPerception.flat(actor.velocity)
	var speed: float = velocity.length()
	var brake: float = movement.feel_config.brake_acceleration
	if not is_finite(speed) or not is_finite(brake) or brake <= 0.0:
		return false
	var stop: float = AIPerception.RADIUS + speed * speed / (2.0 * brake)
	if speed > 0.1 and not senses.safe(actor, velocity, stop + speed * interval()):
		return false
	var pace: float = movement.feel_config.run_speed if run else movement.feel_config.walk_speed
	var distance: float = stop + maxf(speed, pace * clampf(strength, 0.0, 1.0)) * interval()
	for angle: float in [0.0, PI/4, -PI/4, PI/2, -PI/2]:
		var direction: Vector2 = desired.normalized().rotated(angle)
		if senses.safe(actor, direction, distance):
			input.set_move(direction * clampf(strength, 0.0, 1.0))
			input.set_run(1.0 if run else 0.0)
			return true
	return false

func try_punch(distance: float, chance: float) -> void:
	var reach: float = 1.6 if input.run_strength() > 0.0 else 1.2
	if distance < reach and rng.randf() < chance * skill():
		input.press(ControlSource.PUNCH)
