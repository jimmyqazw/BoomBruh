class_name CtfMode
extends GameMode
## Capture the Flag (original capturetheflag.py). Two teams, a flag at each base.
## A team scores when the enemy flag reaches its base while its own flag is at home (also when the
## enemy flag already sits there and the own flag comes back). After a capture every flag away
## from home goes back. A dropped flag returns after flag_idle_return_time seconds without a
## holder, or once a teammate has touched it for flag_touch_return_time (0: at once). Flags that
## leave the arena come back 0.1 s later; flags are replaced rather than moved, as in the original.
## Win: rule.target_score captures (3).

const FLAG: PackedScene = preload("res://scenes/items/game_flag.tscn")
const RESPAWN_SECONDS: float = 0.1
const TOUCH_RADIUS: float = 1.0
const BASE_RADIUS: float = 1.2
const FALLBACK_BASE_X: float = 6.0

var bases: Dictionary[int, Vector3] = {}
var flags: Dictionary[int, GameFlag] = {}
var captures: int = 0
var _returning: Dictionary[int, float] = {}
var _touch: Dictionary[int, float] = {}
var _idle_limit: float = 30.0
var _touch_limit: float = 0.0


func setup() -> void:
	_idle_limit = rule.option_float(&"flag_idle_return_time", 30.0, 1.0, 600.0)
	_touch_limit = rule.option_float(&"flag_touch_return_time", 0.0, 0.0, 60.0)
	_find_bases()


func _find_bases() -> void:
	bases.clear()
	var centre: Vector3 = director.arena_centre()
	for team: int in director.teams.team_ids():
		var own: Vector3 = director.flag_point(team)
		if own.is_finite():
			bases[team] = own
			continue
		for marker: Node3D in director.anchors(&"SpawnPoints"):
			if int(marker.get_meta(&"team", 0)) == team:
				bases[team] = marker.global_position
				break
		if not bases.has(team):
			bases[team] = centre + Vector3(FALLBACK_BASE_X * (-1.0 if team % 2 == 1 else 1.0), 0.0, 0.0)


func round_started() -> void:
	captures = 0
	flags.clear()
	_returning.clear()
	_touch.clear()
	for team: int in bases:
		_add_base_marker(team)
		_spawn_flag(team)


func _add_base_marker(team: int) -> void:
	var glow: FloorGlow = FloorGlow.create(BASE_RADIUS, director.teams.team_color(team), 0.85, 0.0)
	glow.name = "Base%d" % team
	add_child(glow)
	glow.lay(_ground(bases[team]))


## Point on the floor below `at` (bases sit at spawn height, about 0.64 m up).
func _ground(at: Vector3) -> Vector3:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(at, at + Vector3.DOWN * 4.0, 1))
	return hit.get("position", at) as Vector3


func _spawn_flag(team: int) -> GameFlag:
	var flag: GameFlag = FLAG.instantiate() as GameFlag
	flag.team = team
	flag.color = director.teams.team_color(team)
	flag.name = "Flag%d" % team
	flag.home = bases[team]
	add_child(flag)
	flag.global_position = bases[team] + Vector3.UP * 0.2
	flags[team] = flag
	_touch[team] = 0.0
	return flag


## Removes the team's flag; a new one stands at its base RESPAWN_SECONDS later.
func return_flag(team: int) -> void:
	var flag: GameFlag = flags.get(team)
	if is_instance_valid(flag) and not flag.is_queued_for_deletion():
		flag.queue_free()
	flags.erase(team)
	if not _returning.has(team):
		_returning[team] = RESPAWN_SECONDS


func tick(delta: float) -> void:
	for team: int in _returning.keys():
		_returning[team] -= delta
		if _returning[team] <= 0.0:
			_returning.erase(team)
			_spawn_flag(team)
	for team: int in bases:
		var flag: GameFlag = flags.get(team)
		if not _usable(flag):
			if not _returning.has(team):
				return_flag(team)
			continue
		if director.out_of_bounds(flag.global_position):
			return_flag(team)
			continue
		if flag.holder() != null or flag.at_home():
			flag.idle_seconds = 0.0
			_touch[team] = 0.0
			continue
		flag.idle_seconds += delta
		if flag.idle_seconds >= _idle_limit:
			return_flag(team)
			continue
		if _teammate_near(team, flag.global_position):
			_touch[team] += delta
			if _touch[team] >= _touch_limit:
				return_flag(team)
		else:
			_touch[team] = 0.0
	if director.state == MatchDirector.State.PLAYING:
		_check_captures()


func _check_captures() -> void:
	for team: int in bases:
		var own: GameFlag = flags.get(team)
		if not _usable(own) or not own.at_home():
			continue
		for other: int in bases:
			var enemy: GameFlag = flags.get(other)
			if other == team or not _usable(enemy) or not _in_base(enemy, team):
				continue
			var carrier: SpazBody = enemy.holder()
			if carrier != null and int(carrier.get_meta(TeamManager.TEAM_META, 0)) != team:
				continue
			captures += 1
			var scorer: TeamManager.Member = director.teams.member_of(carrier) if carrier != null else null
			if scorer != null:
				scorer.score += 1
			director.add_score(team, 1)
			# Clear every flag that is away from home.
			for any: int in bases:
				var flag: GameFlag = flags.get(any)
				if any == other or (_usable(flag) and not flag.at_home()):
					return_flag(any)
			if rule.has_winning_score(director.score(team)):
				director.request_end()
			return


func _in_base(flag: GameFlag, team: int) -> bool:
	var offset: Vector3 = flag.global_position - bases[team]
	return Vector2(offset.x, offset.z).length() <= BASE_RADIUS and absf(offset.y) < 2.5


func _teammate_near(team: int, at: Vector3) -> bool:
	for member: TeamManager.Member in director.teams.members_of(team):
		var actor: SpazBody = member.actor()
		if member.alive and actor != null and actor.global_position.distance_to(at) <= TOUCH_RADIUS:
			return true
	return false


func _usable(flag: GameFlag) -> bool:
	return is_instance_valid(flag) and flag.is_inside_tree() and not flag.is_queued_for_deletion()


func hud_text() -> String:
	return "CAPTURE %d" % rule.target_score


func hud_targets() -> Dictionary[Node3D, Color]:
	var out: Dictionary[Node3D, Color] = {}
	for team: int in flags:
		if is_instance_valid(flags[team]) and is_instance_valid(director):
			out[flags[team]] = director.teams.team_color(team)
	return out
