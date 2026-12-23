class_name RaceMode
extends GameMode
## Race (original race.py). Everyone starts behind the line and runs `laps` laps (3) round the arena's track, the
## way the arrows point. The track is cut into GATES sectors: running into the next one (or the one after, the original's
## leeway for a blast that carries you over) counts, coming out of a shortcut further ahead kills. The dead come back at
## the last sector they reached. Finishers leave the field. A team game ends with the first finished team
## (`entire_team_must_finish`: all its members); a free-for-all while places are still worth points.
## A snowman holds up 3, 2 and 1, 1.25 s apart, then presses his remote control and the cannon fires into the sky: nobody
## can move before. Every `mine_interval` seconds (4) a land mine and every `bomb_interval` seconds (2) a bomb ahead of the
## leader appear. About every `cannon_interval` seconds (9, now sooner, now later) he presses again and the cannon lobs
## three bombs onto the track, anywhere. 0 turns any of these off.
## The track is a running track: two straights joined by half circles. Its size comes from the arena root's `track_outer`
## / `track_inner` metadata, half the length and width of its two edges; the start line is at the front middle and the race
## goes toward +x. An arena without them gets a track that fits its focus_size.

signal lap_done(member: TeamManager.Member, laps: int)
signal finished(member: TeamManager.Member, place: int, seconds: float)

const GATES: int = 8
const SIGN_GAP: float = 1.25
## How much longer than the others the 1 lasts: he has to put the sign away and reach for the button.
const LAST_SIGN: float = 0.5
const CANNON: PackedScene = preload("res://scenes/items/race_cannon.tscn")
## Where the cannon stands and where the snowman does during the count, on the arena's middle and round the cannon.
const CANNON_AT: Vector2 = Vector2(0.0, -0.5)
const SNOWMAN_START: float = -0.95
const SALVO: int = 3
const SALVO_GAP: float = 0.42
## Never sooner than this: he has to let go of the button first.
const PRESS_GAP: float = 2.4
const SNOWMAN: PackedScene = preload("res://scenes/items/race_snowman.tscn")
const ORDER_SECONDS: float = 0.25
const LAP_TEXT_SECONDS: float = 2.2
const FINISH_TEXT_SECONDS: float = 3.0
const SPAWN_HEIGHT: float = 0.64
const SPAWN_CLEARANCE: float = 0.8
const MAX_MINES: int = 12
const LABEL_HEIGHT: float = 1.12
## Starting places: four abreast, painted on the ice (arena_build.py uses the same numbers). Rows in metres from the line.
const GRID_LANES: Array[float] = [-0.24, 0.24, -0.72, 0.72]
const GRID_ROWS: Array[float] = [-1.2, -2.6]
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const MINE: PackedScene = preload("res://scenes/weapons/bomb_mine.tscn")


class Runner extends RefCounted:
	## Sectors passed since the start line; -1 waits behind it.
	var gate: int = -1
	## The sector this runner was last seen in.
	var seen: int = GATES - 1
	var progress: float = -1.0
	var place: int = 0
	var seconds: float = 0.0
	var rank: int = 0
	var badge: RaceBadge
	var lap_text_left: float = 0.0
	## Bots: the lane they like, how hard they push, and how long they have been stuck.
	var lane: float = 0.0
	var pace: float = 1.0
	var stuck: float = 0.0
	var control: ControlSource


var laps: int = 3
## Distance of the two edges from the middle axis, and half the length of a straight.
var outer_radius: float = 7.0
var inner_radius: float = 3.2
var straight: float = 4.2
var started: bool = false
var race_seconds: float = 0.0
var finishers: Array[int] = []
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _runners: Dictionary[int, Runner] = {}
var _start_left: float = 0.0
var _snowman: RaceSnowman
var _cannon: RaceCannon
var _cannon_every: float = 9.0
## Seconds until he presses the button, and until the next bomb of the salvo leaves the barrel.
var _press_left: float = 0.0
var _shot_left: float = 0.0
var _shots_due: int = 0
var _launch: Array[Vector3] = []
var _targets: Array[Vector3] = []
var _order_left: float = 0.0
var _mine_every: float = 4.0
var _bomb_every: float = 2.0
var _mine_left: float = 0.0
var _bomb_left: float = 0.0
var _pending_bombs: Array[Vector2] = []
var _hazards: Array[WeakRef] = []


func setup() -> void:
	rng.randomize()
	laps = rule.option_int(&"laps", 3, 1, 99)
	_mine_every = rule.option_float(&"mine_interval", 4.0, 0.0, 600.0)
	_bomb_every = rule.option_float(&"bomb_interval", 2.0, 0.0, 600.0)
	_cannon_every = rule.option_float(&"cannon_interval", 9.0, 0.0, 600.0)
	if not is_instance_valid(director.arena):
		return
	var focus: Variant = director.arena.get_meta(&"focus_size", Vector2(24.0, 16.0))
	var outer: Vector2 = _axes(&"track_outer", (focus as Vector2) * 0.36 if focus is Vector2 else Vector2(8.6, 5.8))
	outer_radius = minf(outer.x, outer.y)
	straight = outer.x - outer_radius
	inner_radius = minf(_axes(&"track_inner", outer * 0.45).y, outer_radius * 0.9)


func _axes(key: StringName, fallback: Vector2) -> Vector2:
	var value: Variant = director.arena.get_meta(key, fallback)
	var axes: Vector2 = value as Vector2 if value is Vector2 and (value as Vector2).is_finite() else fallback
	return axes.clamp(Vector2(0.5, 0.5), Vector2(60.0, 60.0))


func reset_round() -> void:
	super.reset_round()
	started = false
	race_seconds = 0.0
	finishers.clear()
	_pending_bombs.clear()
	_hazards.clear()
	_snowman = null
	_cannon = null
	_shots_due = 0
	_launch.clear()
	_targets.clear()
	_runners.clear()
	for index: int in director.teams.members.size():
		var runner: Runner = Runner.new()
		runner.lane = rng.randf_range(-0.55, 0.55)
		runner.pace = rng.randf_range(0.86, 1.0)
		_runners[director.teams.members[index].id] = runner


func round_started() -> void:
	_start_left = rule.option_float(&"start_delay", 1.5, 0.0, 60.0) + SIGN_GAP * 3.0 + LAST_SIGN
	_mine_left = _mine_every
	_bomb_left = _bomb_every
	_press_left = maxf(_next_press(), PRESS_GAP)
	_place_starters()


# --- The track ----------------------------------------------------------------------------------

func _middle() -> float:
	return (inner_radius + outer_radius) * 0.5


## Metres round the middle of the track.
func lap_length() -> float:
	return TAU * _middle() + 4.0 * straight


## Point on the track in world space: `angle` (0..TAU, even steps along the middle of the track) runs from the start line,
## `lane` from -1 (inside) to 1 (outside).
func track_point(angle: float, lane: float, height: float = 0.0) -> Vector3:
	var radius: float = lerpf(inner_radius, outer_radius, (clampf(lane, -1.0, 1.0) + 1.0) * 0.5)
	var bend: float = PI * _middle()
	var along: float = fposmod(angle / TAU, 1.0) * lap_length() + straight
	# The second half of the lap is the first one turned round: a straight, then the bend at its end.
	var half: float = lap_length() * 0.5
	var side: float = 1.0
	if along >= half * 2.0:
		along -= half * 2.0
	elif along >= half:
		along -= half
		side = -1.0
	var at: Vector2 = Vector2(along - straight, radius)
	if along > straight * 2.0:
		var turn: float = (along - straight * 2.0) / bend * PI
		at = Vector2(straight + radius * sin(turn), radius * cos(turn))
	return _to_world(Vector3(at.x * side, height, at.y * side))


## How far round a world position is, 0..1 from the start line.
func turn_of(at: Vector3) -> float:
	var local: Vector3 = _to_arena(at)
	var half: float = lap_length() * 0.5
	var along: float
	if absf(local.x) <= straight:
		along = local.x if local.z >= 0.0 else half - local.x
	elif local.x > 0.0:
		along = straight + atan2(local.x - straight, local.z) * _middle()
	else:
		along = half + straight + atan2(-local.x - straight, -local.z) * _middle()
	return fposmod(along / (half * 2.0), 1.0)


## False on the island in the middle, where no sector counts.
func on_track(at: Vector3) -> bool:
	var local: Vector3 = _to_arena(at)
	return Vector2(maxf(absf(local.x) - straight, 0.0), local.z).length() >= inner_radius


## World direction of the race at `angle`.
func track_heading(angle: float) -> Vector3:
	var ahead: Vector3 = track_point(angle + 0.05, 0.0) - track_point(angle - 0.05, 0.0)
	ahead.y = 0.0
	return ahead.normalized() if ahead.length_squared() > 0.000001 else Vector3.RIGHT


func _to_world(local: Vector3) -> Vector3:
	return director.arena.to_global(local) if AIPerception.live(director.arena) else local


func _to_arena(world: Vector3) -> Vector3:
	return director.arena.to_local(world) if AIPerception.live(director.arena) else world


func _floor_height() -> float:
	return _to_arena(director.arena_centre()).y - SPAWN_HEIGHT


# --- Spawning -----------------------------------------------------------------------------------

func spawn_point(member: TeamManager.Member) -> Vector3:
	var runner: Runner = _runner(member)
	var height: float = _floor_height() + SPAWN_HEIGHT
	if not started:
		var place: int = maxi(director.teams.members.find(member), 0)
		return track_point(GRID_ROWS[(place / GRID_LANES.size()) % GRID_ROWS.size()] * TAU / lap_length(), GRID_LANES[place % GRID_LANES.size()], height)
	var best: Vector3 = Vector3(INF, INF, INF)
	var room: float = -1.0
	for attempt: int in 8:
		var angle: float = (float(maxi(runner.gate, 0)) + rng.randf_range(0.15, 0.6)) * TAU / GATES
		var at: Vector3 = track_point(angle, rng.randf_range(-0.7, 0.7), height)
		var free: float = _room_at(at)
		if free > room:
			room = free
			best = at
		if free > SPAWN_CLEARANCE * 2.0:
			break
	return best if room > SPAWN_CLEARANCE else Vector3(INF, INF, INF)


## Distance from `at` to the nearest runner, mine or bomb.
func _room_at(at: Vector3) -> float:
	var nearest: float = 100.0
	for other: TeamManager.Member in director.teams.members:
		var body: SpazBody = other.actor()
		if body != null and other.alive:
			nearest = minf(nearest, body.global_position.distance_to(at))
	for hazard: BombBase in _live_hazards():
		nearest = minf(nearest, hazard.global_position.distance_to(at))
	return nearest


func on_member_spawned(member: TeamManager.Member, actor: SpazBody) -> void:
	var runner: Runner = _runner(member)
	runner.seen = posmod(runner.gate, GATES)
	runner.stuck = 0.0
	actor.global_basis = Basis.looking_at(track_heading(turn_of(actor.global_position) * TAU), Vector3.UP)
	runner.badge = _make_badge()
	actor.add_child(runner.badge)
	var brain: AIBrain = actor.get_node_or_null(^"Brain") as AIBrain
	if brain != null:
		brain.guide = _guide.bind(member)
		return
	var movement: MovementComponent = actor.get_node_or_null(^"Movement") as MovementComponent
	if not started and movement != null:
		runner.control = movement.control
		movement.control = ScriptedControlSource.new()


func on_member_taken_over(member: TeamManager.Member, actor: SpazBody) -> void:
	_runner(member).control = null
	(actor.get_node(^"Brain") as AIBrain).guide = _guide.bind(member)


func can_respawn(member: TeamManager.Member) -> bool:
	return super.can_respawn(member) and _runner(member).place == 0


func on_member_died(_member: TeamManager.Member, _killer: TeamManager.Member, _suicide: bool) -> void:
	_check_end.call_deferred()


# --- The race -----------------------------------------------------------------------------------

func tick(delta: float) -> void:
	if not started:
		_start_left -= delta
		_show_signal()
		if _start_left > 0.0:
			return
		_go()
	if director.state != MatchDirector.State.PLAYING:
		return
	race_seconds += delta
	for member: TeamManager.Member in director.teams.members:
		var runner: Runner = _runner(member)
		runner.lap_text_left = maxf(0.0, runner.lap_text_left - delta)
		var body: SpazBody = member.actor()
		if member.alive and body != null and body.is_inside_tree() and body.global_position.is_finite():
			_follow(member, runner, body)
			if director.state != MatchDirector.State.PLAYING:
				return
	_order_left -= delta
	if _order_left <= 0.0:
		_order_left = ORDER_SECONDS
		_update_order()
	_drop_hazards(delta)
	_run_cannon(delta)


func _go() -> void:
	started = true
	for member: TeamManager.Member in director.teams.members:
		var runner: Runner = _runner(member)
		var body: SpazBody = member.actor()
		var movement: MovementComponent = body.get_node_or_null(^"Movement") as MovementComponent if body != null else null
		if runner.control != null and movement != null:
			movement.control = runner.control
		runner.control = null


func _follow(member: TeamManager.Member, runner: Runner, body: SpazBody) -> void:
	if not on_track(body.global_position):
		return
	var turn: float = turn_of(body.global_position) * GATES
	var sector: int = mini(int(turn), GATES - 1)
	var current: int = posmod(runner.gate, GATES)
	if sector != runner.seen:
		var jump: int = wrapi(sector - runner.seen, -GATES / 2, GATES / 2)
		runner.seen = sector
		if absi(jump) > 2 and sector != current:
			_smite(body)
			return
		var ahead: int = posmod(sector - current, GATES)
		if jump > 0 and ahead > 0 and ahead <= 2:
			_pass_gates(member, runner, ahead)
			if runner.place > 0:
				return
			current = posmod(runner.gate, GATES)
	# Between two sectors the angle tells who is in front.
	runner.progress = float(runner.gate) + (turn - float(sector) if sector == current else 0.0)


## The original kills whoever skips part of the track.
func _smite(body: SpazBody) -> void:
	var health: HealthComponent = body.get_node_or_null(^"Health") as HealthComponent
	if health != null and not health.is_dead:
		EventBus.publish_entity_fell_out(body)


func _pass_gates(member: TeamManager.Member, runner: Runner, count: int) -> void:
	var before: int = maxi(runner.gate, 0) / GATES
	runner.gate += count
	var done: int = maxi(runner.gate, 0) / GATES
	if done <= before:
		return
	member.score = done
	_update_team(member.team)
	lap_done.emit(member, done)
	if done >= laps:
		_finish_runner(member, runner)
	else:
		runner.lap_text_left = LAP_TEXT_SECONDS
		if is_instance_valid(runner.badge):
			runner.badge.show_lap(done + 1, laps)


## A team's score is the laps its best member has done (its slowest when all must finish).
func _update_team(team: int) -> void:
	var best: int = 0
	var worst: int = laps
	for member: TeamManager.Member in director.teams.members_of(team):
		best = maxi(best, member.score)
		worst = mini(worst, member.score)
	director.set_score(team, worst if _all_must_finish() else best)


func _all_must_finish() -> bool:
	return rule.team_mode and rule.option_bool(&"entire_team_must_finish", false)


func _finish_runner(member: TeamManager.Member, runner: Runner) -> void:
	finishers.append(member.id)
	runner.place = finishers.size()
	runner.seconds = race_seconds
	runner.progress = float(laps * GATES + GATES - runner.place)
	var body: SpazBody = member.actor()
	if body != null:
		_leave_time(runner)
	runner.badge = null
	director.retire(member)
	finished.emit(member, runner.place, runner.seconds)
	_check_end()


func team_finished(team: int) -> bool:
	var members: Array[TeamManager.Member] = director.teams.members_of(team)
	var through: int = 0
	for member: TeamManager.Member in members:
		through += 1 if _runner(member).place > 0 else 0
	return through >= (members.size() if _all_must_finish() else 1) and not members.is_empty()


func _check_end() -> void:
	if not live() or director.state != MatchDirector.State.PLAYING:
		return
	var done: int = 0
	for team: int in director.teams.team_ids():
		done += 1 if team_finished(team) else 0
	var racing: int = director.teams_in_play().size()
	if racing == 0 or (done > 0 and (rule.team_mode or done * 2 >= _paid_places())):
		director.request_end()


## Places worth points in the original's free-for-all series, by number of players.
func _paid_places() -> int:
	var players: int = director.teams.members.size()
	return 1 if players <= 2 else 2 if players == 3 else 3 if players <= 6 else 4


## First over the line wins; if nobody made it in time, whoever got furthest.
func decide_winners() -> Array[int]:
	var best: int = 0
	var record: float = INF
	for team: int in director.teams.team_ids():
		if not team_finished(team):
			continue
		var time: float = 0.0 if _all_must_finish() else INF
		for member: TeamManager.Member in director.teams.members_of(team):
			var runner: Runner = _runner(member)
			if _all_must_finish():
				time = maxf(time, runner.seconds)
			elif runner.place > 0:
				time = minf(time, runner.seconds)
		if time < record:
			record = time
			best = team
	if best == 0:
		var furthest: float = -INF
		for member: TeamManager.Member in director.teams.members:
			if _runner(member).progress > furthest:
				furthest = _runner(member).progress
				best = member.team
	var winners: Array[int] = []
	if best != 0:
		winners.append(best)
	return winners


func hud_text() -> String:
	var lead: int = 0
	for runner: Runner in _runners.values():
		lead = maxi(lead, maxi(runner.gate, 0) / GATES)
	return "LAP %d/%d" % [mini(lead + 1, laps), laps] if started else "GET READY"


# --- Order and texts ----------------------------------------------------------------------------

func _update_order() -> void:
	var order: Array[Runner] = []
	order.assign(_runners.values())
	order.sort_custom(func(a: Runner, b: Runner) -> bool: return a.progress > b.progress)
	for index: int in order.size():
		var runner: Runner = order[index]
		runner.rank = index + 1
		if runner.place == 0 and runner.lap_text_left <= 0.0:
			if is_instance_valid(runner.badge):
				runner.badge.show_place(runner.rank)


func _make_badge() -> RaceBadge:
	var badge: RaceBadge = RaceBadge.new()
	badge.name = "RaceBadge"
	badge.position = Vector3.UP * LABEL_HEIGHT
	return badge


## The finisher's place and time stay over the line for a moment, one above the other when several come in together.
func _leave_time(runner: Runner) -> void:
	var badge: RaceBadge = _make_badge()
	add_child(badge)
	# Just past the line: over its black and white squares the time would be hard to read.
	badge.global_position = track_point(2.4 / lap_length() * TAU, 0.0, _floor_height() + 1.0 + 0.6 * float((runner.place - 1) % 3))
	badge.show_time(runner.place, runner.seconds)
	var leave: Tween = badge.create_tween()
	leave.tween_interval(FINISH_TEXT_SECONDS)
	leave.tween_callback(badge.queue_free)


# --- The starter --------------------------------------------------------------------------------

func _place_starters() -> void:
	var height: Variant = director.arena.get_meta(&"island_height", 0.0) if is_instance_valid(director.arena) else 0.0
	var floor_at: float = _floor_height() + (clampf(float(height), 0.0, 10.0) if height is float else 0.0)
	_cannon = CANNON.instantiate() as RaceCannon
	_cannon.position = to_local(_to_world(Vector3(CANNON_AT.x, floor_at, CANNON_AT.y)))
	add_child(_cannon)
	_snowman = SNOWMAN.instantiate() as RaceSnowman
	_snowman.stand(_cannon.position + Vector3(0.0, 0.0, 0.2), Vector2((inner_radius + straight) * 0.405, inner_radius * 0.6), SNOWMAN_START)
	add_child(_snowman)


## Signals given so far: 0 before the count, then the signs 3, 2 and 1, and 4 for the shot.
func signals_given() -> int:
	return 4 if started or _start_left <= 0.0 else clampi(3 - floori((_start_left - LAST_SIGN) / SIGN_GAP), 0, 3)


func _show_signal() -> void:
	var given: int = signals_given()
	if is_instance_valid(_cannon) and given == 4:
		_cannon.salute()
	if not is_instance_valid(_snowman):
		return
	if given == 4:
		_snowman.roam()
	elif given == 3 and _start_left <= RaceSnowman.PRESS_SECONDS:
		if _snowman.presses == 0:
			_snowman.press()
			if is_instance_valid(_cannon):
				_cannon.aim(RaceCannon.REST_YAW, RaceCannon.SALUTE_LIFT)
	elif given > 0:
		_snowman.show_number(4 - given)


# --- The cannon ---------------------------------------------------------------------------------

func _next_press() -> float:
	return _cannon_every * rng.randf_range(0.6, 1.5)


func _run_cannon(delta: float) -> void:
	if _cannon_every <= 0.0 or not is_instance_valid(_cannon):
		return
	if _shots_due > 0:
		_shot_left -= delta
		if _shot_left <= 0.0:
			_shoot()
		return
	_press_left -= delta
	if _press_left > 0.0:
		return
	_press_left = maxf(_next_press(), PRESS_GAP)
	if is_instance_valid(_snowman):
		_snowman.press()
	_targets = _salvo_targets()
	_shots_due = SALVO
	_shot_left = RaceSnowman.PRESS_SECONDS + 0.12
	_take_aim()


## Anywhere on the track, but not on top of each other.
func _salvo_targets() -> Array[Vector3]:
	var found: Array[Vector3] = []
	for index: int in SALVO:
		var at: Vector3 = Vector3.ZERO
		for attempt: int in 8:
			at = track_point(rng.randf_range(0.0, TAU), rng.randf_range(-0.75, 0.75), _floor_height() + 0.3)
			if found.all(func(other: Vector3) -> bool: return other.distance_to(at) > 2.5):
				break
		found.append(at)
	return found


func _take_aim() -> void:
	var pull: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 20.0))
	_launch = _cannon.launch_for(_targets[SALVO - _shots_due], rng.randf_range(1.25, 1.55), pull)
	_cannon.aim_along(_launch[1])


func _shoot() -> void:
	_shots_due -= 1
	_shot_left = SALVO_GAP
	var bomb: BombBase = _place(BOMB, _launch[0])
	bomb.linear_velocity = _launch[1]
	_cannon.bang(_launch[1])
	if _shots_due > 0:
		_take_aim()
	else:
		_cannon.rest()


# --- Mines and bombs ----------------------------------------------------------------------------

func _live_hazards() -> Array[BombBase]:
	var found: Array[BombBase] = []
	for index: int in range(_hazards.size() - 1, -1, -1):
		var bomb: BombBase = _hazards[index].get_ref() as BombBase
		if AIPerception.live(bomb):
			found.append(bomb)
		else:
			_hazards.remove_at(index)
	return found


func _drop_hazards(delta: float) -> void:
	if _mine_every > 0.0:
		_mine_left -= delta
		if _mine_left <= 0.0:
			_mine_left = maxf(_mine_every, 0.1)
			_lay_mine()
	if _bomb_every > 0.0:
		_bomb_left -= delta
		if _bomb_left <= 0.0:
			_bomb_left = maxf(_bomb_every, 0.1)
			var front: int = 0
			for runner: Runner in _runners.values():
				if runner.place == 0:
					front = maxi(front, runner.gate)
			# x: seconds until it falls, y: where on the track (the original drops it three regions ahead).
			_pending_bombs.append(Vector2(rng.randf_range(0.0, 2.0), (float(front + 3) + rng.randf()) * TAU / GATES))
	for index: int in range(_pending_bombs.size() - 1, -1, -1):
		_pending_bombs[index].x -= delta
		if _pending_bombs[index].x <= 0.0:
			_place(BOMB, track_point(_pending_bombs[index].y, rng.randf_range(-0.8, 0.8), _floor_height() + 1.0))
			_pending_bombs.remove_at(index)


func _lay_mine() -> void:
	var mines: int = 0
	for hazard: BombBase in _live_hazards():
		mines += 1 if hazard is BombMine else 0
	if mines >= MAX_MINES:
		return
	for attempt: int in 6:
		# Not on the starting places, so that nobody comes back onto one.
		var at: Vector3 = track_point(rng.randf_range(0.35, TAU - 0.5), rng.randf_range(-0.8, 0.8), _floor_height() + 0.15)
		if _room_at(at) > 2.2:
			# A dozen flat mines throw no shadow worth a draw call each.
			for look: Node in _place(MINE, at).find_children("*", "GeometryInstance3D", true, false):
				(look as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			return


func _place(scene: PackedScene, at: Vector3) -> BombBase:
	var bomb: BombBase = scene.instantiate() as BombBase
	add_child(bomb)
	bomb.global_position = at
	_hazards.append(weakref(bomb))
	return bomb


# --- Bots ---------------------------------------------------------------------------------------

const LOOK_AHEAD: float = 2.4
const HAZARD_WIDTH: float = 1.0
const LANES: Array[float] = [-0.75, -0.4, 0.0, 0.4, 0.75]


## Lap running for a bot: toward a point a little further round, in the lane with the fewest mines, correcting its slide.
func _guide(brain: AIBrain, member: TeamManager.Member) -> bool:
	if not live() or director.arena == null:
		return false
	if not started:
		return true
	var runner: Runner = _runner(member)
	var body: SpazBody = brain.actor
	var here: Vector3 = body.global_position
	var angle: float = turn_of(here) * TAU
	if not on_track(here):
		_steer_to(brain, track_point(angle, 0.0), 1.0)
		return true
	var pitch: float = maxf((track_point(angle + 0.1, 0.0) - track_point(angle, 0.0)).length() * 10.0, 0.5)
	var step: float = LOOK_AHEAD / pitch
	var lane: float = _best_lane(runner, here, angle, step)
	var speed: float = AIPerception.flat(body.velocity).length()
	runner.stuck = runner.stuck + brain.interval() if speed < 0.6 else 0.0
	if runner.stuck > 1.0:
		runner.stuck = 0.0
		runner.lane = rng.randf_range(-0.6, 0.6)
		brain.input.press(ControlSource.JUMP)
	_steer_to(brain, track_point(angle + step, lane), runner.pace)
	for other: TeamManager.Member in director.teams.members:
		var rival: SpazBody = other.actor()
		if rival == null or not other.alive or other.team == member.team:
			continue
		var offset: Vector2 = AIPerception.flat(rival.global_position - here)
		if offset.dot(brain.input.move_vector()) > 0.0:
			brain.try_punch(offset.length(), 0.12)
	return true


func _best_lane(runner: Runner, here: Vector3, angle: float, step: float) -> float:
	var hazards: Array[BombBase] = _live_hazards()
	var best: float = runner.lane
	var lowest: float = INF
	for lane: float in LANES + [runner.lane]:
		var cost: float = absf(lane - runner.lane) * 0.5
		var from: Vector2 = AIPerception.flat(here)
		for leg: int in [1, 2]:
			var to: Vector2 = AIPerception.flat(track_point(angle + step * leg, lane))
			for hazard: BombBase in hazards:
				var at: Vector2 = AIPerception.flat(hazard.global_position)
				var gap: float = Geometry2D.get_closest_point_to_segment(at, from, to).distance_to(at)
				cost += maxf(0.0, HAZARD_WIDTH - gap) * 6.0
			from = to
		if cost < lowest:
			lowest = cost
			best = lane
	return best


## On ice the push has to make up for the slide: aim at the speed that is missing, not at the point.
func _steer_to(brain: AIBrain, target: Vector3, pace: float) -> void:
	var toward: Vector2 = AIPerception.flat(target - brain.actor.global_position)
	if toward.length_squared() < 0.0001 or not toward.is_finite():
		return
	var wanted: Vector2 = toward.normalized() * brain.movement.feel_config.walk_speed * 1.5
	var push: Vector2 = wanted - AIPerception.flat(brain.actor.velocity).limit_length(20.0)
	if push.length_squared() < 0.0001:
		push = toward
	brain.input.set_move(push.normalized() * clampf(pace, 0.1, 1.0))
	brain.input.set_run(1.0)


func _runner(member: TeamManager.Member) -> Runner:
	if not _runners.has(member.id):
		_runners[member.id] = Runner.new()
	return _runners[member.id]


## Laps done, sectors passed and rank of a member, for screens and tests.
func standing(member: TeamManager.Member) -> Dictionary:
	var runner: Runner = _runner(member)
	return {"laps": maxi(runner.gate, 0) / GATES, "gate": runner.gate, "rank": runner.rank, "place": runner.place, "seconds": runner.seconds}
