class_name Tier1BotProfile
extends BotProfile

enum Tactic { BRAWLER, BOMBER, CHARGER }
@export var tactic: Tactic = Tactic.BRAWLER
@export var throw_min: float = 5.0
@export var throw_max: float = 9.0
@export_range(0, 1) var throw_chance: float = 0.7
@export_range(0.1, 4.0) var throw_rate: float = 1.0
@export var charge_distance: float = 10.0
@export_range(1, 8) var bomb_capacity: int = 1
@export var bomb_scene: PackedScene
@export var run_to_range: bool = false

const RUSH_BEFORE_THROW: float = 0.7
const THROW_AFTER_JUMP: float = 0.1

func prepare(actor: CharacterBody3D) -> void:
	var status := actor.get_node("Status") as StatusComponent
	status.base_bomb_capacity = bomb_capacity
	if bomb_scene != null:
		var carry := actor.get_node("Carry") as CarryComponent
		carry.bomb_scene = bomb_scene

func decide(brain: AIBrain, offset: Vector2) -> void:
	match tactic:
		Tactic.BOMBER:
			_bomber(brain, offset)
		Tactic.CHARGER:
			var distance: float = offset.length()
			if not brain.charging and distance < charge_distance and distance > 1.6:
				if brain.steer(-offset, move_strength) and brain.input.move_vector().dot(-offset) > distance * 0.8:
					return
			brain.charging = true
			brain.approach(offset, move_strength, true)
			brain.try_punch(distance, punch_chance)
			if distance < 1.6:
				brain.charging = false
		_:
			super.decide(brain, offset)

func walking_input(_brain: AIBrain) -> float:
	return move_strength

func _bomber(brain: AIBrain, offset: Vector2) -> void:
	var distance: float = offset.length()
	var pace: float = walking_input(brain)
	if brain.carry.held_body() != null:
		var lead: float = brain.rng.randf_range(0.4, 1.0) if distance > 5 else brain.rng.randf_range(0.1, 0.5)
		var aim: Vector2 = AIPerception.aim(offset, AIPerception.flat(brain.enemy.velocity), lead * brain.skill())
		# Original throw state: stand while the wait runs, rush the target for its last 0.7 s, then
		# jump (beyond 5 m) and let go 0.1 s later, so the run-up carries into the throw (T-398).
		if brain.throw_wait <= 0.0:
			var aimed: bool = brain.approach(aim, 1.0, run_to_range)
			if aimed and distance > 5.0:
				brain.input.press(ControlSource.JUMP)
			brain.press_later(ControlSource.GRAB, THROW_AFTER_JUMP)
			brain.throw_wait = RUSH_BEFORE_THROW  # one release per wait; never re-grab the bomb
			# The original flees for the one update after its release, then picks its next move.
			brain.retreat_left = brain.reaction_seconds + THROW_AFTER_JUMP
		elif brain.throw_wait < RUSH_BEFORE_THROW:
			brain.approach(aim, 1.0, run_to_range)  # stops in contact: no throwing from behind
		return
	# Original order: a clean shot starts a throw (the bomb comes out on the next update), and a
	# punch still goes out this update when close.
	var throwing: bool = throw_min <= distance and distance < throw_max \
		and brain.rng.randf() < throw_chance * brain.skill()
	if throwing:
		brain.throw_wait = brain.rng.randf_range(0.8, 2.1) / maxf(0.1, throw_rate)
		brain.press_later(ControlSource.BOMB, brain.reaction_seconds * 0.8)
		brain.steer(offset, 0.0125)
	elif brain.retreat_left > 0.0 or distance < throw_min:
		brain.steer(-offset, pace)
	elif distance >= throw_max:
		brain.steer(offset, pace, run_to_range)
	brain.try_punch(distance, punch_chance)
