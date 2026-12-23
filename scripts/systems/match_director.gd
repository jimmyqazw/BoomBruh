class_name MatchDirector
extends Node3D
## Runs rounds of one GameModeRule on one arena: countdown, spawning, standard respawn, lives,
## time limit, scores, the end delay that lets near-simultaneous scores tie, results, and a full
## reset before the next round. Scoring is delegated to the rule's GameMode (scripts/modes/).
## Usage: add_player()/add_bot(), then start(). Results go out once per round on
## EventBus.round_ended and round_finished.

signal state_changed(state: State)
signal round_finished(winners: Array[int])
signal member_spawned(member: TeamManager.Member, actor: SpazBody)
signal scores_changed(scores: Dictionary)

enum State { IDLE, COUNTDOWN, PLAYING, ENDING, RESULTS }

const GROUP: StringName = &"match_director"
const DEFAULT_RULE: GameModeRule = preload("res://config/game_mode_rule.tres")
const DEFAULT_PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const MAX_STEP_SECONDS: float = 0.05
const SPAWN_RETRY_SECONDS: float = 0.05
const OUT_OF_BOUNDS_Y: float = -80.0
const OUT_OF_BOUNDS_RADIUS: float = 240.0
## A hit with no attacker but a weapon (own bomb, curse) marks the death as a suicide.
const SELF_HIT: int = -1

@export var rule: GameModeRule = DEFAULT_RULE
## The map: SpawnPoints / ItemPoints anchors and the `bounds_size` meta are read from it.
@export var arena: Node3D
@export var player_scene: PackedScene = DEFAULT_PLAYER
## Start the next round automatically after the results.
@export var auto_next_round: bool = true
## Seconds a dead body stays (original: 2 s).
@export var corpse_seconds: float = 2.0
@export var score_label: Label
@export var banner_label: Label

var _mode_line: String = ""

var spawn_registry: ArenaRegistry
var teams: TeamManager
var mode: GameMode
var state: State = State.IDLE
var round_number: int = 0

var _actors_root: Node3D
var _scores: Dictionary[int, int] = {}
var _respawn_left: Dictionary[int, float] = {}
var _state_left: float = 0.0
var _time_left: float = 0.0
var _reported_seconds: int = -1
var _last_hit: Dictionary[int, int] = {}
## Every body of this round, the dead and gone too, by instance id -> its member's id.
var _bodies: Dictionary[int, int] = {}
var _spawn_cursor: int = 0
var _round_elapsed: float = 0.0


func _init() -> void:
	teams = TeamManager.new()
	teams.name = "Teams"
	_actors_root = Node3D.new()
	_actors_root.name = "Actors"


func _ready() -> void:
	add_to_group(GROUP)
	if teams.get_parent() == null:
		add_child(teams)
	if _actors_root.get_parent() == null:
		add_child(_actors_root)
	if not EventBus.entity_damaged.is_connected(_on_damaged):
		EventBus.entity_damaged.connect(_on_damaged)
	if not EventBus.character_handled.is_connected(_on_handled):
		EventBus.character_handled.connect(_on_handled)


func _exit_tree() -> void:
	if EventBus.entity_damaged.is_connected(_on_damaged):
		EventBus.entity_damaged.disconnect(_on_damaged)
	if EventBus.character_handled.is_connected(_on_handled):
		EventBus.character_handled.disconnect(_on_handled)


func _notification(what: int) -> void:
	# Members are configured before entering the tree; free the parts that never got a parent.
	if what == NOTIFICATION_PREDELETE:
		for part: Node in [teams, _actors_root]:
			if is_instance_valid(part) and part.get_parent() == null:
				part.free()


func active_rule() -> GameModeRule:
	return rule if is_instance_valid(rule) and rule.is_valid() else DEFAULT_RULE


## A human seat (1..8). Call before start(). Returns null when the match is full.
func add_player(seat: int, team: int = 0) -> TeamManager.Member:
	return _add(maxi(seat, 1), null, team)


## A bot driven by `profile` (null gives the default melee bot).
func add_bot(profile: BotProfile = null, team: int = 0) -> TeamManager.Member:
	return _add(0, profile, team)


func _add(seat: int, profile: BotProfile, team: int) -> TeamManager.Member:
	if state != State.IDLE or teams.members.size() >= active_rule().player_cap():
		return null
	teams.configure(active_rule())
	return teams.add_member(seat, profile, team)


## Builds the mode and plays the first round. False without members or outside the tree.
func start() -> bool:
	if state != State.IDLE or not is_inside_tree() or teams.members.is_empty():
		return false
	var config: GameModeRule = active_rule()
	teams.configure(config)
	mode = _make_mode(config)
	mode.name = "Mode"
	mode.director = self
	mode.rule = config
	add_child(mode)
	mode.setup()
	_begin_round()
	return true


## Ends the match for good: everything spawned is removed and no further round starts.
func stop() -> void:
	_clear_world()
	_respawn_left.clear()
	_set_state(State.IDLE)
	if is_instance_valid(mode):
		mode.queue_free()
	mode = null


func _make_mode(config: GameModeRule) -> GameMode:
	var script: Script = config.mode_script
	if is_instance_valid(script) and script.can_instantiate():
		var made: Variant = script.new()
		if made is GameMode:
			return made
		if made is Node:
			(made as Node).free()
		elif made is Object and not (made is RefCounted):
			(made as Object).free()
		push_warning("MatchDirector: mode_script of '%s' is not a GameMode; using the base mode" % config.mode_id)
	return GameMode.new()


# --- Scores -------------------------------------------------------------------------------------

func score(team: int) -> int:
	return _scores.get(team, 0)


func scores() -> Dictionary[int, int]:
	return _scores.duplicate()


func set_score(team: int, value: int) -> void:
	if not _scores.has(team) or _round_closed():
		return
	var clean: int = clampi(value, -GameModeRule.MAX_SCORE, GameModeRule.MAX_SCORE)
	if clean == _scores[team]:
		return
	_scores[team] = clean
	EventBus.publish_score(team, clean)
	scores_changed.emit(_scores.duplicate())
	_update_hud()


func add_score(team: int, amount: int) -> void:
	set_score(team, score(team) + clampi(amount, -GameModeRule.MAX_SCORE, GameModeRule.MAX_SCORE))


## Teams sharing the highest score; empty (a draw) when every team ties.
func top_teams() -> Array[int]:
	var best: int = -GameModeRule.MAX_SCORE - 1
	var top: Array[int] = []
	for team: int in _scores:
		if _scores[team] > best:
			best = _scores[team]
			top = [team]
		elif _scores[team] == best:
			top.append(team)
	if top.size() == _scores.size() and _scores.size() > 1:
		return []
	return top


func time_left() -> float:
	return _time_left


## Game-time seconds since this round's players were released.
func round_seconds() -> float:
	return _round_elapsed


## Seconds left in the current state (the countdown before a round, the end delay, the results).
func state_time_left() -> float:
	return maxf(_state_left, 0.0)


# --- Round flow ---------------------------------------------------------------------------------

## The deciding event happened. The result is published after the rule's end delay; calling
## again while it is pending changes nothing, so a round ends exactly once.
func request_end() -> void:
	if state != State.PLAYING:
		return
	_respawn_left.clear()  # nobody comes back for a finished round
	_state_left = active_rule().end_delay()
	_set_state(State.ENDING)
	if _state_left <= 0.0:
		_finish()


func is_playing() -> bool:
	return state == State.PLAYING or state == State.ENDING


func _round_closed() -> bool:
	return state == State.RESULTS or state == State.IDLE


func _begin_round() -> void:
	_clear_world()
	round_number += 1
	_scores.clear()
	for team: int in teams.team_ids():
		_scores[team] = 0
	var lives: int = active_rule().lives_per_player()
	for member: TeamManager.Member in teams.members:
		member.lives_left = lives
		member.alive = false
		member.out = false
		member.kills = 0
		member.deaths = 0
		member.suicides = 0
		member.score = 0
		member.set_actor(null)
	_respawn_left.clear()
	_last_hit.clear()
	_bodies.clear()
	if is_instance_valid(mode):
		mode.reset_round()
	if is_inside_tree():
		get_tree().call_group(&"round_reset", &"reset_round")
	_time_left = active_rule().time_limit()
	_reported_seconds = -1
	_state_left = active_rule().countdown()
	if is_instance_valid(banner_label):
		banner_label.hide()
	if _state_left > 0.0:
		_set_state(State.COUNTDOWN)
		_update_hud()
	else:
		_play()


func _play() -> void:
	_round_elapsed = 0.0
	_set_state(State.PLAYING)
	for member: TeamManager.Member in teams.members:
		if not is_instance_valid(mode) or mode.joins_at_start(member):
			_respawn_left[member.id] = 0.0
	EventBus.publish_round_start(round_number)
	for team: int in _scores:
		EventBus.publish_score(team, _scores[team])
	scores_changed.emit(_scores.duplicate())
	_report_time()
	_update_hud()
	if is_instance_valid(mode):
		mode.round_started()
	_spawn_due()


func _finish() -> void:
	_respawn_left.clear()
	var winners: Array[int] = mode.decide_winners() if is_instance_valid(mode) else top_teams()
	_state_left = active_rule().results_delay()
	_set_state(State.RESULTS)
	EventBus.publish_round_end(winners)
	round_finished.emit(winners)
	if is_instance_valid(banner_label):
		var names: PackedStringArray = []
		for winner: int in winners:
			names.append(teams.team_name(winner))
		var own: String = mode.result_text(winners) if is_instance_valid(mode) else ""
		banner_label.text = own if not own.is_empty() else ("DRAW" if names.is_empty() else "%s WINS!" % " & ".join(names))
		banner_label.show()


func _physics_process(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or state == State.IDLE:
		return
	var step: float = minf(delta, MAX_STEP_SECONDS)
	match state:
		State.COUNTDOWN:
			_state_left -= step
			_update_hud()
			if _state_left <= 0.0:
				_play()
		State.PLAYING, State.ENDING:
			_round_elapsed += step
			# Modes without a clock (survival) still change their line: the wave, the lives.
			var line: String = mode.hud_text() if is_instance_valid(mode) else ""
			if line != _mode_line:
				_mode_line = line
				_update_hud()
			_check_bounds()
			if state == State.PLAYING and _time_left > 0.0:
				_time_left = maxf(0.0, _time_left - step)
				_report_time()
				if _time_left <= 0.0 and is_instance_valid(mode):
					mode.time_up()
			if is_instance_valid(mode) and is_playing():
				mode.tick(step)
			_tick_respawns(step)
			if state == State.ENDING:
				_state_left -= step
				if _state_left <= 0.0:
					_finish()
		State.RESULTS:
			_state_left -= step
			if _state_left <= 0.0 and auto_next_round:
				_begin_round()


func _set_state(next: State) -> void:
	if next != state:
		state = next
		state_changed.emit(next)


func _report_time() -> void:
	if active_rule().time_limit() <= 0.0:
		return
	var whole: int = ceili(maxf(_time_left, 0.0))
	if whole != _reported_seconds:
		_reported_seconds = whole
		EventBus.publish_time_remaining(float(whole))
		_update_hud()


# --- Spawning and death -------------------------------------------------------------------------

func _tick_respawns(step: float) -> void:
	for id: int in _respawn_left.keys():
		_respawn_left[id] -= step
	_spawn_due()


func _spawn_due() -> void:
	if not is_playing():
		return
	for id: int in _respawn_left.keys():
		if _respawn_left.get(id, 1.0) <= 0.0:
			var member: TeamManager.Member = teams.member(id)
			if member == null or spawn_member(member) != null:
				_respawn_left.erase(id)
			else:
				_respawn_left[id] = SPAWN_RETRY_SECONDS


## Brings `member` in after `seconds` (modes that hold players back, e.g. solo elimination).
func schedule_spawn(member: TeamManager.Member, seconds: float) -> void:
	if member != null and teams.member(member.id) == member and is_playing():
		member.out = false
		_respawn_left[member.id] = GameModeRule.seconds(seconds)


func is_waiting(member: TeamManager.Member) -> bool:
	return member != null and _respawn_left.has(member.id)


## Spawns (or replaces) the member's character now. Null when no safe anchor is free yet.
func spawn_member(member: TeamManager.Member) -> SpazBody:
	if member == null or not is_inside_tree() or not is_instance_valid(_actors_root):
		return null
	var at: Vector3 = _spawn_point(member)
	if not at.is_finite():
		return null
	_remove_actor(member)
	var actor: SpazBody
	if member.is_bot():
		actor = AIBrain.spawn(_actors_root, _actors_root.to_local(at), member.profile as BotProfile)
	else:
		actor = _spawn_human(member, at)
	if actor == null:
		return null
	var health: HealthComponent = actor.get_node_or_null("Health") as HealthComponent
	if health == null:
		actor.queue_free()
		return null
	actor.name = "%s_%d" % [member.label(), actor.get_instance_id()]
	_face_centre(actor)
	_tint(actor, member.team)
	_restrict(actor)
	teams.bind_actor(member, actor)
	member.alive = true
	_last_hit.erase(actor.get_instance_id())
	_bodies[actor.get_instance_id()] = member.id
	health.grant_spawn_protection()
	health.died.connect(_on_died.bind(member, actor), CONNECT_ONE_SHOT)
	EventBus.publish_character_spawned(actor, member.seat)
	member_spawned.emit(member, actor)
	if is_instance_valid(mode):
		mode.on_member_spawned(member, actor)
	return actor


## The person playing `member` is gone: a computer player goes on with the same character, and with the next ones.
func take_over(member: TeamManager.Member, profile: BotProfile) -> void:
	if member == null or member.is_bot():
		return
	member.seat = 0
	member.profile = profile
	var actor: SpazBody = member.actor()
	if actor == null or not member.alive or actor.has_node(^"Brain"):
		return
	var brain: AIBrain = AIBrain.new()
	brain.name = "Brain"
	brain.profile = profile
	actor.add_child(brain)
	_restrict(actor)
	if is_instance_valid(mode):
		mode.on_member_taken_over(member, actor)


func _spawn_human(member: TeamManager.Member, at: Vector3) -> SpazBody:
	var scene: PackedScene = player_scene if is_instance_valid(player_scene) else DEFAULT_PLAYER
	var instance: Node = scene.instantiate()
	var actor: SpazBody = instance as SpazBody
	var movement: MovementComponent = actor.get_node_or_null("Movement") as MovementComponent if actor != null else null
	if movement == null or actor.get_node_or_null("Health") == null:
		if is_instance_valid(instance):
			instance.free()
		push_warning("MatchDirector: player scene needs Movement and Health components")
		return null
	movement.player_slot = member.seat
	actor.position = _actors_root.to_local(at)
	_actors_root.add_child(actor)
	return actor


func _on_died(member: TeamManager.Member, actor: SpazBody) -> void:
	if member.actor() != actor or not member.alive:
		return
	member.alive = false
	member.deaths += 1
	if member.lives_left > 0:
		member.lives_left -= 1
	var killer: TeamManager.Member = null
	var suicide: bool = false
	var source_id: int = _last_hit.get(actor.get_instance_id(), 0)
	_last_hit.erase(actor.get_instance_id())
	# A killing hit dies inside EventBus.entity_hit, before entity_damaged reaches us: read it there.
	if not EventBus.hit_weapon_id.is_empty() or is_instance_valid(EventBus.hit_source):
		source_id = _hit_id(EventBus.hit_source, EventBus.hit_weapon_id, source_id)
	# As in the original, a death nobody else had a hand in (a fall, a train) is the player's own.
	if source_id == SELF_HIT or source_id == 0:
		suicide = true
	elif source_id > 0:
		killer = teams.member(source_id)
		if killer == member:
			killer = null
			suicide = true
	if suicide:
		member.suicides += 1
	if killer != null and killer.team != member.team:
		killer.kills += 1
	_remove_corpse_later(actor)
	if not is_playing():
		return
	if is_instance_valid(mode):
		mode.on_member_died(member, killer, suicide)
	if not is_playing():
		return
	if is_instance_valid(mode) and mode.can_respawn(member):
		_respawn_left[member.id] = clampf(mode.respawn_delay(member), 0.0, GameModeRule.MAX_SECONDS)
	else:
		member.out = true


## Remembers who hurt each member last: the killer is the last attacker, as in the original.
func _on_damaged(entity: Node3D, damage: float, _stun: float, source: Node3D, weapon_id: StringName) -> void:
	if damage <= 0.0 or not is_instance_valid(entity):
		return
	var victim: TeamManager.Member = teams.member_of(entity)
	if victim == null:
		return
	_last_hit[entity.get_instance_id()] = _hit_id(source, weapon_id, _last_hit.get(entity.get_instance_id(), 0))


## Whoever carried or threw someone is the last attacker too (original playerspaz.py, last_player_held_by).
func _on_handled(character: Node3D, holder: Node3D) -> void:
	var by: TeamManager.Member = teams.member_of(holder)
	if by != null and teams.member_of(character) != null:
		_last_hit[character.get_instance_id()] = by.id


## Member id of the hit's attacker, SELF_HIT for an unattributed weapon, else `previous`.
func _hit_id(source: Node3D, weapon_id: StringName, previous: int) -> int:
	var attacker: TeamManager.Member = teams.member_of(source) if is_instance_valid(source) else null
	if attacker != null:
		return attacker.id
	# The bomb of someone who died, and maybe plays on in a new body, is still theirs.
	if _bodies.has(EventBus.hit_source_id):
		return _bodies[EventBus.hit_source_id]
	if not is_instance_valid(source) and not weapon_id.is_empty():
		return SELF_HIT
	return previous


func _remove_corpse_later(actor: SpazBody) -> void:
	if not is_inside_tree() or not is_finite(corpse_seconds) or corpse_seconds < 0.0:
		return
	get_tree().create_timer(minf(corpse_seconds, 60.0), false, true).timeout.connect(_drop_corpse.bind(weakref(actor)))


func _drop_corpse(ref: WeakRef) -> void:
	var actor: Node = ref.get_ref() as Node
	if is_instance_valid(actor) and not actor.is_queued_for_deletion():
		var health: HealthComponent = actor.get_node_or_null("Health") as HealthComponent
		if health == null or health.is_dead:
			actor.queue_free()


## Takes a member who is done (e.g. crossed the finish line) off the field for the rest of the round, without a death.
func retire(member: TeamManager.Member) -> void:
	if member == null or teams.member(member.id) != member:
		return
	_respawn_left.erase(member.id)
	member.alive = false
	member.out = true
	_remove_actor(member)


func _remove_actor(member: TeamManager.Member) -> void:
	var old: SpazBody = member.actor()
	member.set_actor(null)
	if old != null:
		old.queue_free()


func _clear_world() -> void:
	if not is_instance_valid(_actors_root):
		return
	for child: Node in _actors_root.get_children():
		if not child.is_queued_for_deletion():
			child.queue_free()
	for member: TeamManager.Member in teams.members:
		member.set_actor(null)
		member.alive = false


## Living members per team; dead and eliminated members are not counted.
func alive_count(team: int) -> int:
	var count: int = 0
	for member: TeamManager.Member in teams.members_of(team):
		if member.alive and member.actor() != null:
			count += 1
	return count


## Teams that still have a living member or someone waiting to respawn.
func teams_in_play() -> Array[int]:
	var list: Array[int] = []
	for team: int in teams.team_ids():
		for member: TeamManager.Member in teams.members_of(team):
			if member.alive or _respawn_left.has(member.id):
				list.append(team)
				break
	return list


func actors_root() -> Node3D:
	return _actors_root


# --- Arena helpers ------------------------------------------------------------------------------

func _spawn_point(member: TeamManager.Member) -> Vector3:
	if is_instance_valid(mode):
		var chosen: Vector3 = mode.spawn_point(member)
		if chosen.is_finite():
			return chosen
	if is_instance_valid(spawn_registry):
		var marker: Marker3D = null
		if teams.team_mode and member.team <= 2:
			marker = spawn_registry.reserve_spawn(ArenaRegistry.Kind.TEAM, member.team)
		if marker == null:
			marker = spawn_registry.reserve_spawn(ArenaRegistry.Kind.FREE_FOR_ALL)
		return marker.global_position if marker != null else Vector3(INF, INF, INF)
	var points: Array[Node3D] = anchors(&"SpawnPoints")
	var team_anchors: Array[Node3D] = []
	if teams.team_mode:
		for anchor: Node3D in points:
			if int(anchor.get_meta(&"team", 0)) == member.team:
				team_anchors.append(anchor)
	if not team_anchors.is_empty():
		points = team_anchors
	_spawn_cursor += 1
	if not points.is_empty():
		return points[_spawn_cursor % points.size()].global_position
	var angle: float = TAU * float(member.id) / float(maxi(teams.members.size(), 1))
	return global_position + Vector3(cos(angle) * 3.0, 1.0, sin(angle) * 3.0)


## Children of the arena folder (SpawnPoints, ItemPoints, WavePoints) that are usable markers.
func anchors(folder: StringName) -> Array[Node3D]:
	var list: Array[Node3D] = []
	var root: Node = arena.get_node_or_null(NodePath(folder)) if is_instance_valid(arena) else null
	if root == null:
		return list
	for child: Node in root.get_children():
		var marker: Node3D = child as Node3D
		if marker != null and marker.is_inside_tree() and not marker.is_queued_for_deletion():
			list.append(marker)
	return list


## Where the arena wants a team's flag (0: the neutral flag or the hill), like the original maps' flag points:
## the marker in FlagPoints with that team. Vector3.INF when the arena leaves it to the mode.
func flag_point(team: int = 0) -> Vector3:
	for marker: Node3D in anchors(&"FlagPoints"):
		if int(marker.get_meta(&"team", 0)) == team:
			return marker.global_position
	return Vector3.INF


## World-space centre of the arena's play area (its origin at spawn height).
func arena_centre() -> Vector3:
	var centre: Vector3 = arena.global_position if is_instance_valid(arena) and arena.is_inside_tree() else global_position
	var points: Array[Node3D] = anchors(&"SpawnPoints")
	if not points.is_empty():
		centre.y = points[0].global_position.y
	return centre


## Top of the arena's FallZone box in world space (items do not trigger it), or the safety net.
func fall_height() -> float:
	var zone: Area3D = arena.get_node_or_null(^"FallZone") as Area3D if is_instance_valid(arena) else null
	var shape: CollisionShape3D = zone.get_node_or_null(^"Collision") as CollisionShape3D if zone != null else null
	if shape == null or not shape.is_inside_tree() or not (shape.shape is BoxShape3D):
		return OUT_OF_BOUNDS_Y
	return shape.global_position.y + (shape.shape as BoxShape3D).size.y * 0.5


## True when `point` left the arena's bounds_size box, fell into its fall zone or the safety net.
func out_of_bounds(point: Vector3) -> bool:
	if not point.is_finite() or point.y < OUT_OF_BOUNDS_Y or point.y < fall_height():
		return true
	if Vector2(point.x, point.z).length_squared() > OUT_OF_BOUNDS_RADIUS * OUT_OF_BOUNDS_RADIUS:
		return true
	if is_instance_valid(arena) and arena.is_inside_tree() and arena.has_meta(&"bounds_size"):
		var local: Vector3 = arena.to_local(point)
		var bounds: Vector2 = arena.get_meta(&"bounds_size")
		return absf(local.x) > bounds.x * 0.5 or absf(local.z) > bounds.y * 0.5
	return false


func _check_bounds() -> void:
	for member: TeamManager.Member in teams.members:
		var actor: SpazBody = member.actor()
		if member.alive and actor == null:
			# Freed without dying (scripted removal): bring the member back, no score change.
			member.alive = false
			if is_instance_valid(mode) and mode.can_respawn(member):
				_respawn_left[member.id] = SPAWN_RETRY_SECONDS
			else:
				member.out = true
			continue
		if actor != null and member.alive and actor.is_inside_tree() and out_of_bounds(actor.global_position):
			EventBus.publish_entity_fell_out(actor)


func _face_centre(actor: SpazBody) -> void:
	var to_centre: Vector3 = arena_centre() - actor.global_position
	to_centre.y = 0.0
	if to_centre.length_squared() > 0.0001:
		actor.global_basis = Basis.looking_at(to_centre.normalized(), Vector3.UP)


func _tint(actor: SpazBody, team: int) -> void:
	actor.body_color = teams.team_color(team)


## Rules that switch off punching, bombs or grabbing filter the character's controls.
func _restrict(actor: SpazBody) -> void:
	var config: GameModeRule = active_rule()
	if config.allow_punch and config.allow_bombs and config.allow_grab:
		return
	var movement: MovementComponent = actor.get_node_or_null("Movement") as MovementComponent
	if movement == null:
		return
	var blocked: Array[StringName] = []
	if not config.allow_punch:
		blocked.append(ControlSource.PUNCH)
	if not config.allow_bombs:
		blocked.append(ControlSource.BOMB)
	if not config.allow_grab:
		blocked.append(ControlSource.GRAB)
	movement.control = FilteredControl.new(movement.control, blocked)


func _update_hud() -> void:
	if not is_instance_valid(score_label):
		return
	var parts: PackedStringArray = []
	for team: int in _scores:
		parts.append("%s %d" % [teams.team_name(team), _scores[team]])
	var line: String = "   ".join(parts)
	if state == State.COUNTDOWN:
		line = "%d...   %s" % [ceili(_state_left), line]
	elif _time_left > 0.0:
		line += "   %d:%02d" % [int(_time_left) / 60, int(_time_left) % 60]
	if is_instance_valid(mode):
		var extra: String = mode.hud_text()
		if not extra.is_empty():
			line += "   " + extra
	score_label.text = line


## Passes movement through and drops the presses a mode forbids.
class FilteredControl extends ControlSource:
	var inner: ControlSource
	var blocked: Array[StringName]

	func _init(source: ControlSource, forbidden: Array[StringName]) -> void:
		inner = source if source != null else ScriptedControlSource.new()
		blocked = forbidden
		inner.action_pressed.connect(_forward)

	func _forward(action: StringName) -> void:
		if action not in blocked:
			action_pressed.emit(action)

	func move_vector() -> Vector2:
		return inner.move_vector()

	func run_strength() -> float:
		return inner.run_strength()

	func is_held(action: StringName) -> bool:
		return action not in blocked and inner.is_held(action)

	func just_pressed(action: StringName) -> bool:
		return action not in blocked and inner.just_pressed(action)

	func is_event_press(event: InputEvent, action: StringName) -> bool:
		return action not in blocked and inner.is_event_press(event, action)

	func press(action: StringName) -> void:
		if action not in blocked:
			inner.press(action)
