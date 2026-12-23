class_name GameMode
extends Node3D
## Base of every pluggable mode. MatchDirector owns the round flow (countdown, spawning, respawn,
## time limit, end delay, results, full reset); a mode only decides scoring and winners.
## Objects a mode creates for a round go under this node: reset_round() frees them all.
## Override the hooks below; they are called only while the director is live.

var director: MatchDirector
var rule: GameModeRule


## Once, after the director has its members and teams.
func setup() -> void:
	pass


## Before each round's players spawn. The default removes every object the mode created.
func reset_round() -> void:
	for child: Node in get_children():
		if not child.is_queued_for_deletion():
			child.queue_free()


## Players are spawned (or spawning) and the clock runs.
func round_started() -> void:
	pass


## Every physics step while the round is being played or its result is pending.
func tick(_delta: float) -> void:
	pass


## Where the member should appear; a non-finite vector lets the director pick an arena anchor.
func spawn_point(_member: TeamManager.Member) -> Vector3:
	return Vector3(INF, INF, INF)


## False holds the member back at round start; the mode brings them in with schedule_spawn().
func joins_at_start(_member: TeamManager.Member) -> bool:
	return true


func on_member_spawned(_member: TeamManager.Member, _actor: SpazBody) -> void:
	pass


## The person playing `member` is gone and a computer player drives the character on from here (online matches).
func on_member_taken_over(_member: TeamManager.Member, _actor: SpazBody) -> void:
	pass


## `killer` is null when nobody else had a hand in it: `suicide` is then true (own bombs, falls, world hazards).
func on_member_died(_member: TeamManager.Member, _killer: TeamManager.Member, _suicide: bool) -> void:
	pass


func can_respawn(member: TeamManager.Member) -> bool:
	return rule.respawn_enabled and (rule.lives_per_player() == 0 or member.lives_left > 0)


func respawn_delay(member: TeamManager.Member) -> float:
	return rule.respawn_seconds(director.teams.team_size(member.team))


## The time limit ran out. The default ends the round and lets decide_winners() rank scores.
func time_up() -> void:
	director.request_end()


## Called once when the end delay is over. Empty means a draw.
func decide_winners() -> Array[int]:
	return director.top_teams()


## Extra HUD line; empty keeps the director's score line only.
func hud_text() -> String:
	return ""


## What the HUD points at from the screen's edge when it is out of view (flags, the ball, the hill), with its colour.
func hud_targets() -> Dictionary[Node3D, Color]:
	return {}


func live() -> bool:
	return is_instance_valid(director) and is_instance_valid(rule) and is_inside_tree() \
		and not is_queued_for_deletion()


## The words on the results ribbon; empty keeps the director's "<team> WINS!" / "DRAW".
func result_text(_winners: Array[int]) -> String:
	return ""
