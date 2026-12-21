extends BotProfile
## Playtest bot (play_models --grabber): walks up, grabs its target, holds it a while, then lets go
## with a plain throw, rests, and starts again. It never punches. Lets a player practise being held
## (punch the holder, grab it back, pull a bomb) as in the original.

## Seconds it keeps holding before letting go.
@export var hold_seconds: float = 2.5
## Seconds it waits after letting go before walking in again.
@export var rest_seconds: float = 2.0
## Presses grab when the target is this close (grab sphere 0.7 m, 0.3 m in front of the head).
@export var grab_distance: float = 0.95

const STATE: StringName = &"grabber_state"


func _init() -> void:
	punch_chance = 0.0


## A brain only decides while it sees a target, and a carried character is not one, so the hold is
## timed from the grab itself.
func decide(brain: AIBrain, offset: Vector2) -> void:
	var state: Dictionary = brain.get_meta(STATE, {"rest_until": 0.0, "try_at": 0.0})
	if not brain.carry.held_changed.is_connected(_on_held.bind(brain)):
		brain.carry.held_changed.connect(_on_held.bind(brain))
	var now: float = _now()
	if brain.carry.held_body() != null or now < float(state.rest_until):
		brain.input.set_move(Vector2.ZERO)
		return
	brain.approach(offset, move_strength)
	if offset.length() < grab_distance and now >= float(state.try_at):
		brain.input.press(ControlSource.GRAB)
		state.try_at = now + 0.5  # one try per half second while closing in
	brain.set_meta(STATE, state)


func _on_held(body: RigidBody3D, brain: AIBrain) -> void:
	if body == null or not is_instance_valid(brain) or not brain.is_inside_tree():
		return
	brain.get_tree().create_timer(hold_seconds, false, true).timeout.connect(_let_go.bind(brain, body))


func _let_go(brain: AIBrain, body: RigidBody3D) -> void:
	if not is_instance_valid(brain) or not brain.is_inside_tree() or brain.carry.held_body() != body:
		return
	brain.input.set_move(Vector2.ZERO)
	brain.input.press(ControlSource.GRAB)  # no stick: the gentle standing throw
	var state: Dictionary = brain.get_meta(STATE, {"rest_until": 0.0, "try_at": 0.0})
	state.rest_until = _now() + rest_seconds
	brain.set_meta(STATE, state)


## Game seconds (physics steps), so the timing holds at any frame rate.
static func _now() -> float:
	return float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second)
