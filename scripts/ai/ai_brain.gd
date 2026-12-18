class_name AIBrain
extends Node
## Attach to a player character. An empty profile gives a walking melee opponent.
@export var profile: BotProfile
@export_range(0.0, 1.0) var difficulty: float = 1.0
@export_range(0.05, 1.0) var reaction_seconds: float = 0.25
@export var dodge_bombs: bool = true
## The original deletes a dead bot 2 s after it dies (spaz.py DieMessage); negative keeps the body.
@export var corpse_seconds: float = 2.0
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
	_health.died.connect(_on_died, CONNECT_ONE_SHOT)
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

func _on_died() -> void:
	input.release_all()
	if not is_finite(corpse_seconds) or corpse_seconds < 0.0 or not is_inside_tree():
		return
	get_tree().create_timer(minf(corpse_seconds, 60.0), false, true).timeout.connect(_remove_corpse)

func _remove_corpse() -> void:
	if AIPerception.live(actor):
		actor.queue_free()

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
	# Characters block each other: prefer a heading no other body stands in, so two bots pushing
	# head-on walk round each other instead of locking up; if every safe heading is crowded, push on.
	var fallback := Vector2.ZERO
	for angle: float in [0.0, PI/4, -PI/4, PI/2, -PI/2]:
		var direction: Vector2 = desired.normalized().rotated(angle)
		if senses.safe(actor, direction, distance):
			if not _crowded(direction):
				fallback = direction
				break
			if fallback == Vector2.ZERO:
				fallback = direction
	if fallback == Vector2.ZERO:
		return false
	input.set_move(fallback * clampf(strength, 0.0, 1.0))
	input.set_run(1.0 if run else 0.0)
	return true

const CHARACTER_LAYER: int = 4
const CROWD_LOOKAHEAD: float = 0.35
var _crowd_query: PhysicsShapeQueryParameters3D

## True when a character other than the current enemy stands within a short step along the heading.
func _crowded(heading: Vector2) -> bool:
	if _crowd_query == null:
		for child: Node in actor.get_children():
			var collision := child as CollisionShape3D
			if collision != null and collision.shape is CapsuleShape3D:
				_crowd_query = PhysicsShapeQueryParameters3D.new()
				_crowd_query.shape = collision.shape
				_crowd_query.collision_mask = CHARACTER_LAYER
				break
		if _crowd_query == null:
			return false
	var excluded: Array[RID] = [actor.get_rid()]
	if is_instance_valid(enemy) and AIPerception.live(enemy):
		excluded.append(enemy.get_rid())
	_crowd_query.exclude = excluded
	_crowd_query.transform = Transform3D(Basis.IDENTITY, actor.global_position + Vector3(heading.x, 0.0, heading.y).normalized() * CROWD_LOOKAHEAD)
	return not actor.get_world_3d().direct_space_state.intersect_shape(_crowd_query, 1).is_empty()

## Original fighters stop in body contact (centres about 0.58 m apart, T-398): inside it only turn to
## face the target, with the original aiming input, so the punch lands instead of swinging past.
## Characters block each other (ARCHITECTURE_CORE layer 3), so contact is two capsule radii.
const CONTACT_DISTANCE: float = 0.6
const CONTACT_MARGIN: float = 0.02
const AIM_INPUT: float = 400.0 / 33000.0

func approach(offset: Vector2, strength: float, run: bool = false) -> bool:
	# Walkers let go early enough to coast to a stop at contact instead of sliding through the
	# target. Runners charge straight in: the original hits with its full run-up (punch reach 1.6).
	var speed: float = 0.0 if run else AIPerception.flat(actor.velocity).length()
	var brake: float = movement.feel_config.brake_acceleration
	var coast: float = speed * speed / (2.0 * brake) if is_finite(speed) and is_finite(brake) and brake > 0.0 else 0.0
	if offset.length() < _contact_distance() + minf(coast, 2.0):
		return steer(offset, AIM_INPUT)
	return steer(offset, strength, run)

var _contact: float = -1.0

func _contact_distance() -> float:
	if _contact > 0.0:
		return _contact
	var radius: float = 0.0
	if is_instance_valid(actor):
		for child: Node in actor.get_children():
			var collision := child as CollisionShape3D
			if collision != null and collision.shape is CapsuleShape3D:
				radius = (collision.shape as CapsuleShape3D).radius
				break
	var contact: float = 2.0 * radius + CONTACT_MARGIN
	_contact = clampf(contact, CONTACT_DISTANCE, 2.0) if is_finite(contact) else CONTACT_DISTANCE
	return _contact

## One-shot press after a delay (the original throws 0.1 s after its jump). Dropped with the brain.
func press_later(action: StringName, delay: float) -> void:
	if not is_inside_tree() or not is_finite(delay):
		return
	get_tree().create_timer(clampf(delay, 0.0, 1.0), false, true).timeout.connect(_press_now.bind(action))

func _press_now(action: StringName) -> void:
	if AIPerception.live(actor) and AIPerception.live(_health) and not _health.is_dead:
		input.press(action)

func try_punch(distance: float, chance: float) -> void:
	var reach: float = 1.6 if input.run_strength() > 0.0 else 1.2
	if distance < reach and rng.randf() < chance * skill():
		input.press(ControlSource.PUNCH)
