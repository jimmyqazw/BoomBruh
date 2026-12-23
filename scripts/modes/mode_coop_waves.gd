class_name CoopWavesMode
extends GameMode
## Co-op waves: Onslaught (onslaught.py) and Runaround (runaround.py), BombSquad 1.8.11.
## The fixed waves come from the JSON named by the rule option `wave_file` (config/waves/), which
## tools/parity/waves_config.py writes from the original source per player count (1-4). Bot classes map
## to project profiles in config/waves/bot_kinds.json (points multiplier, static, Runaround speed).
##
## Onslaught: waves are checked every 2 s from 4 s in. A wave ends once its last bot has spawned and
## no bot is alive; the last wave won is victory, every player dead is defeat. Bots appear
## 3.973 s (first wave) / 2.648 s after being queued, 0.2 s apart, Delay entries add to that.
## Kill points: 10 x points_mult for a one-hit kill, else 5 x. Time bonus starts at
## sum(points_mult x 20), shrinks to int(x 0.93) every second from 5 s into the wave; a living
## unhurt player gets sum(points_mult x 5); completion gives each living player 100 / players.
## Dead players return at a later wave: next wave (< 10), two later (< 15), else three later.
##
## Runaround: the same 2 s checks from 2 s in. Walkers spawn at the start 0.1 s after their slot
## (slots spaced 0.5 / walk speed) and walk their lane to the exit at the class's speed without
## fighting; a living walker that reaches the exit is removed, gives no points and costs one of
## 10 lives (0 = defeat). Bots with a named point are normal defenders. Players respawn after
## 2 + starting players seconds. Bonuses: time 150 shrinking int(x 0.91) per second, perfect wave
## sum(points_mult x 5) without leaks, completion 200 plus 30 per life left.
##
## Survival (endless Onslaught, PO 2026-12-22): every wave is drawn as the original's endless preset
## does (_generate_random_wave): 3N - 2 points of bots, 1 + N/3 to N + 1 of them (at most 10), tiers up to
## 4 from wave 7, harder classes added to the pool from waves 6, 8, 11 and 14. There is no last wave: the
## round ends when every player is down, the score and the wave reached are the result. Traps grow too:
## from wave 2 one more land mine lies on the arena each wave, up to 12 (the project's own addition).
##
## The original maps (Courtyard, Tower D) are not in the project: the JSON places their points on
## Football Stadium; Onslaught Pro uses its original angle ring on Doom Shroom.

const KINDS_FILE: String = "res://config/waves/bot_kinds.json"
const BOT_TEAM: int = 99
const AIM_INPUT: float = AIBrain.AIM_INPUT
## Enemies wear the fourth team colour (gold), so the light under them is unlike the players' blue and still
## shows on the red felt of Doom Shroom.
const ENEMY_TEAM_COLOUR: int = 4
const SPAWN_MARK: Texture2D = preload("res://assets/ui/spawn_mark.png")
## Loaded when first laid, not preloaded: the land mine power-up loads the same scene.
const MINE_PATH: String = "res://scenes/weapons/bomb_mine.tscn"

var variant: StringName = &"onslaught"
var waves: Array = []
var wave_number: int = 0
var lives: int = 10
var leaks: int = 0
var bots_spawned: int = 0
var bots_killed: int = 0
var victory: bool = false
var defeat: bool = false
var time_bonus: int = 0
## Survival: the wave drawn for the current wave number, and the best wave cleared.
var best_wave: int = 0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()

var _data: Dictionary = {}
var _kinds: Dictionary = {}
var _clock: float = 0.0
var _events: Array = []  # [time, Callable], kept sorted by insertion; scanned each step
var _bots: Array = []  # BotRecord
var _pending: int = 0
var _can_end_wave: bool = false
var _game_over: bool = false
var _next_check: float = 4.0
var _time_bonus_ticking: bool = false
var _time_bonus_next: float = 0.0
var _flawless_bonus: int = 0
var _flawless: bool = true
var _respawn_wave: Dictionary[int, int] = {}
var _hurt: Dictionary[int, bool] = {}
var _initial_players: int = 1
var _warning_material: StandardMaterial3D
var _decision: StringName = &""
var _mines: Array[WeakRef] = []


class BotRecord extends RefCounted:
	var body: WeakRef
	var kind: String
	var points_mult: int = 1
	var hits: int = 0
	var walker: bool = false
	var lane: float = 0.0
	var speed: float = 1.0
	var control: ScriptedControlSource
	var done: bool = false

	func actor() -> SpazBody:
		var node: SpazBody = body.get_ref() as SpazBody if body != null else null
		return node if is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion() else null


func setup() -> void:
	_data = _load_json(str(rule.options.get(&"wave_file", rule.options.get("wave_file", ""))))
	_kinds = _load_json(KINDS_FILE)
	variant = StringName(str(_data.get("variant", "onslaught")))
	_initial_players = clampi(director.teams.members.size(), 1, 4)
	var table: Dictionary = _data.get("waves_by_players", {}) as Dictionary
	waves = table.get(str(_initial_players), []) as Array
	if variant == &"survival":
		rng.seed = rule.option_int(&"seed", 0, 0, 2147483647) if rule.option_int(&"seed", 0, 0, 2147483647) != 0 else randi()
	_warning_material = mark_material()
	EventBus.entity_damaged.connect(_on_damaged)


func _exit_tree() -> void:
	if EventBus.entity_damaged.is_connected(_on_damaged):
		EventBus.entity_damaged.disconnect(_on_damaged)


static func _load_json(path: String) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		push_warning("CoopWavesMode: missing wave data '%s'" % path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


func round_started() -> void:
	wave_number = 0
	lives = rule.option_int(&"lives", 10, 1, 999)
	leaks = 0
	bots_spawned = 0
	bots_killed = 0
	victory = false
	defeat = false
	time_bonus = 0
	_clock = 0.0
	_events.clear()
	_bots.clear()
	_pending = 0
	_can_end_wave = true
	_game_over = false
	_next_check = 4.0 if variant == &"onslaught" else 2.0
	_time_bonus_ticking = false
	_flawless = true
	_respawn_wave.clear()
	_hurt.clear()
	_decision = &""
	best_wave = 0
	_mines.clear()
	# Optional later start (testing, measurements): waves before it are skipped without bonuses.
	wave_number = rule.option_int(&"start_wave", 1, 1, 999 if endless() else maxi(1, waves.size())) - 1
	if waves.is_empty() and not endless():
		_finish(false)


func can_respawn(_member: TeamManager.Member) -> bool:
	return variant == &"runaround" and not _game_over


func respawn_delay(_member: TeamManager.Member) -> float:
	return 2.0 + float(_initial_players)


func spawn_point(_member: TeamManager.Member) -> Vector3:
	var at: Variant = _data.get("player_spawn")
	if at is Array and (at as Array).size() == 3:
		return _ground(_world(_vector(at)))
	return Vector3(INF, INF, INF)


func on_member_died(member: TeamManager.Member, _killer: TeamManager.Member, _suicide: bool) -> void:
	_hurt[member.id] = true
	if variant == &"runaround" or _game_over:
		return
	var later: int = 1 if wave_number < 10 else (2 if wave_number < 15 else 3)
	_respawn_wave[member.id] = maxi(2, wave_number + later)
	for other: TeamManager.Member in director.teams.members:
		if other.alive:
			return
	_finish(false)


# --- Clock ---------------------------------------------------------------------------------------

func _at(delay: float, call: Callable) -> void:
	_events.append([_clock + maxf(delay, 0.0), call])


func tick(delta: float) -> void:
	_clock += delta
	var index: int = 0
	while index < _events.size():
		var event: Array = _events[index]
		if float(event[0]) <= _clock:
			_events.remove_at(index)
			(event[1] as Callable).call()
		else:
			index += 1
	_steer_walkers()
	if _time_bonus_ticking and _clock >= _time_bonus_next:
		_time_bonus_next += 1.0
		time_bonus = int(float(time_bonus) * (0.93 if variant == &"onslaught" else 0.91))
	if _clock >= _next_check:
		_next_check += 2.0
		_update_waves()


# --- Waves ---------------------------------------------------------------------------------------

func living_bots() -> int:
	var count: int = 0
	for record: BotRecord in _bots:
		if not record.done and record.actor() != null:
			count += 1
	return count


func _update_waves() -> void:
	if not _can_end_wave or _game_over or _pending > 0 or living_bots() > 0 or lives <= 0:
		return
	if director.state != MatchDirector.State.PLAYING:
		return
	_can_end_wave = false
	_time_bonus_ticking = false
	var won: bool = not endless() and wave_number == waves.size()
	if endless() and wave_number > 0:
		best_wave = maxi(best_wave, wave_number)
	# Original pacing: 4 s before a victory, +1 s for each bonus paid out.
	var base_delay: float = 4.0 if won else 0.0
	if time_bonus > 0:
		director.add_score(1, time_bonus)
		base_delay += 1.0
	time_bonus = 0
	if wave_number > 0 and bots_spawned > 0 and _award_flawless():
		base_delay += 1.0
	if won:
		if variant == &"runaround":
			director.add_score(1, lives * 30 + 200)
		else:
			for member: TeamManager.Member in director.teams.members:
				if member.alive:
					member.score += 100 / _initial_players
					director.add_score(1, 100 / _initial_players)
		_game_over = true  # no more spawns; the result follows the bonus pause
		_at(base_delay, _finish.bind(true))
		return
	wave_number += 1
	_at(base_delay, _start_wave)


## Pays the perfect-wave bonus; true when anyone earned it.
func _award_flawless() -> bool:
	var paid: bool = false
	if variant == &"runaround":
		if _flawless and _flawless_bonus > 0:
			director.add_score(1, _flawless_bonus)
			paid = true
	else:
		for member: TeamManager.Member in director.teams.members:
			if member.alive and not _hurt.get(member.id, false):
				member.score += _flawless_bonus
				director.add_score(1, _flawless_bonus)
				paid = true
	_flawless = true
	_hurt.clear()
	return paid


func _start_wave() -> void:
	if _game_over or wave_number < 1 or (not endless() and wave_number > waves.size()):
		return
	var entries: Array = random_wave(wave_number) if endless() else waves[wave_number - 1] as Array
	if endless():
		_lay_mines(mines_for(wave_number))
	if variant == &"runaround":
		_setup_runaround(entries)
	else:
		_respawn_for_wave()
		_setup_onslaught(entries)


func _respawn_for_wave() -> void:
	if wave_number <= 1:
		return
	for member: TeamManager.Member in director.teams.members:
		if not member.alive and _respawn_wave.get(member.id, 0) == wave_number:
			director.schedule_spawn(member, 0.0)


func _setup_onslaught(entries: Array) -> void:
	var tval: float = 0.0
	var gap: float = 0.2
	var spawn_time: float = 2.648
	if wave_number == 1:
		spawn_time = 3.973
		tval += 0.5
	time_bonus = 0
	_flawless_bonus = 0
	for entry: Variant in entries:
		var info: Dictionary = entry as Dictionary
		if info.has("delay"):
			spawn_time += float(info["delay"])
			continue
		var kind: Dictionary = _kind(str(info.get("bot", "")))
		time_bonus += int(kind.get("points", 1)) * 20
		_flawless_bonus += int(kind.get("points", 1)) * 5
		var at: Vector3 = _onslaught_point(info)
		_queue_bot(tval + spawn_time, str(info.get("bot", "")), at, false, 0.0)
		tval += gap
	_at(tval + spawn_time - gap + 0.01, _allow_wave_end)
	_at(5.0, _start_time_bonus)


func _setup_runaround(entries: Array) -> void:
	var t_sec: float = 0.0
	var delay: float = 0.0
	_flawless_bonus = 0
	for entry: Variant in entries:
		var info: Dictionary = entry as Dictionary
		if info.has("spacing"):
			t_sec += float(info["spacing"])
			continue
		var name: String = str(info.get("bot", ""))
		var kind: Dictionary = _kind(name)
		_flawless_bonus += int(kind.get("points", 1)) * 5
		var speed: float = clampf(float(kind.get("walk_speed", 1.0)), 0.1, 1.0)
		delay = 0.5 / speed
		t_sec += delay * 0.5
		var point: String = str(info.get("point", ""))
		var walker: bool = point.is_empty()
		var at: Vector3 = _named_point(point if not walker else "bot_spawn_start")
		var lanes: Dictionary = _data.get("lanes", {}) as Dictionary
		var lane: float = float(lanes.get(str(int(info.get("path", 0))), 0.0))
		if walker:
			at = _world(_local(at) + Vector3(0.0, 0.0, lane * 0.25))
		_queue_bot(t_sec + (0.1 if walker else 1.0), name, at, walker, lane)
		t_sec += delay * 0.5
	_at(t_sec - delay * 0.5 + 1.0 + 0.01, _allow_wave_end)
	time_bonus = 150
	_at(t_sec, _start_time_bonus)


func _allow_wave_end() -> void:
	_can_end_wave = true


func _start_time_bonus() -> void:
	_time_bonus_ticking = true
	_time_bonus_next = _clock + 1.0


func _queue_bot(after: float, kind: String, at: Vector3, walker: bool, lane: float) -> void:
	_pending += 1
	var warning: MeshInstance3D = _warning(at)
	_at(after, _spawn_bot.bind(kind, at, walker, lane, weakref(warning)))


func _warning(at: Vector3) -> MeshInstance3D:
	var disc: MeshInstance3D = make_mark(_warning_material)
	add_child(disc)
	disc.global_position = at + Vector3.DOWN * 0.62
	breathe(disc)
	return disc


## A stitched felt ring on the floor (tools/blender/ui_build.py), breathing until the enemy comes. Also drawn by an
## online player's machine (NetThings).
static func make_mark(material: StandardMaterial3D) -> MeshInstance3D:
	var disc: MeshInstance3D = MeshInstance3D.new()
	var mesh: PlaneMesh = PlaneMesh.new()
	mesh.size = Vector2(1.2, 1.2)
	mesh.material = material
	disc.mesh = mesh
	disc.name = "SpawnWarning"
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	disc.set_meta(NetThings.KIND, "mark")
	return disc


static func breathe(disc: MeshInstance3D) -> void:
	var breath: Tween = disc.create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	breath.tween_property(disc, ^"scale", Vector3.ONE * 0.86, 0.55)
	breath.tween_property(disc, ^"scale", Vector3.ONE, 0.55)


static func mark_material() -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_texture = SPAWN_MARK
	material.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return material


func _spawn_bot(kind_name: String, at: Vector3, walker: bool, lane: float, warning: WeakRef) -> void:
	_pending = maxi(0, _pending - 1)
	var disc: Node = warning.get_ref() as Node
	if is_instance_valid(disc):
		disc.queue_free()
	if _game_over or not live():
		return
	var kind: Dictionary = _kind(kind_name)
	var profile: BotProfile = load(str(kind.get("profile", ""))) as BotProfile if ResourceLoader.exists(str(kind.get("profile", ""))) else null
	var bot: SpazBody = AIBrain.spawn(self, to_local(at), profile)
	if bot == null:
		return
	bot.name = "%s_%d" % [kind_name, bots_spawned]
	bot.set_meta(TeamManager.TEAM_META, BOT_TEAM)
	bot.body_color = director.teams.team_color(ENEMY_TEAM_COLOUR)
	bots_spawned += 1
	var record: BotRecord = BotRecord.new()
	record.body = weakref(bot)
	record.kind = kind_name
	record.points_mult = int(kind.get("points", 1))
	record.walker = walker
	record.lane = lane
	record.speed = clampf(float(kind.get("walk_speed", 1.0)), 0.1, 1.0)
	_bots.append(record)
	var movement: MovementComponent = bot.get_node("Movement") as MovementComponent
	if walker:
		record.control = ScriptedControlSource.new()
		movement.control = record.control
	elif bool(kind.get("static", false)):
		movement.control = StationaryControl.new(movement.control)
	var health: HealthComponent = bot.get_node("Health") as HealthComponent
	health.died.connect(_on_bot_died.bind(record), CONNECT_ONE_SHOT)


func _on_bot_died(record: BotRecord) -> void:
	if record.done:
		return
	record.done = true
	if record.control != null:
		record.control.release_all()
	bots_killed += 1
	var pts: int = (10 if record.hits < 2 else 5) * record.points_mult
	var body: SpazBody = record.body.get_ref() as SpazBody
	var health: HealthComponent = body.get_node_or_null("Health") as HealthComponent if is_instance_valid(body) else null
	var killer: TeamManager.Member = director.teams.member_of(health.last_attacker()) if health != null else null
	if killer != null:
		killer.score += pts
		killer.kills += 1
	if director.is_playing():
		director.add_score(1, pts)


func _on_damaged(entity: Node3D, damage: float, _stun: float, _source: Node3D, _weapon: StringName) -> void:
	if damage <= 0.0 or not is_instance_valid(entity):
		return
	var member: TeamManager.Member = director.teams.member_of(entity) if live() else null
	if member != null:
		_hurt[member.id] = true
		return
	for record: BotRecord in _bots:
		if not record.done and record.body.get_ref() == entity:
			record.hits += 1
			return


## Walkers follow their lane to the exit; a living one that gets there is a leak.
func _steer_walkers() -> void:
	var exit_x: float = float(_data.get("exit_x", 11.0))
	for record: BotRecord in _bots:
		if not record.walker or record.done:
			continue
		var bot: SpazBody = record.actor()
		if bot == null:
			continue
		var local: Vector3 = _local(bot.global_position)
		if local.x >= exit_x:
			_leak(record, bot)
			continue
		var heading: Vector2 = Vector2(1.0, clampf((record.lane - local.z) * 0.6, -1.0, 1.0)).normalized()
		record.control.set_move(heading * record.speed)


func _leak(record: BotRecord, bot: SpazBody) -> void:
	record.done = true
	record.control.release_all()
	bot.queue_free()
	leaks += 1
	_flawless = false
	if lives > 0 and not _game_over:
		lives -= 1
		if lives == 0:
			_finish(false)


func _finish(won: bool) -> void:
	if _decision != &"":
		return
	_game_over = true
	victory = won
	defeat = not won
	_decision = &"victory" if won else &"defeat"
	_time_bonus_ticking = false
	director.request_end()


func decide_winners() -> Array[int]:
	var winners: Array[int] = []
	if victory:
		winners.append(1)
	return winners


## Co-op has no other team to win: the ribbon says how it went, survival how far it got.
func result_text(_winners: Array[int]) -> String:
	if endless():
		return "WAVE %d" % maxi(wave_number, 1)
	return "VICTORY!" if victory else "DEFEAT"


func time_up() -> void:
	_finish(false)


func hud_text() -> String:
	var text: String = ("WAVE %d" % wave_number) if endless() else "WAVE %d/%d" % [wave_number, waves.size()]
	if variant == &"runaround":
		text += "   LIVES %d" % lives
	return text


# --- Survival ------------------------------------------------------------------------------------

func endless() -> bool:
	return variant == &"survival"


## The bots of wave `number`, in the order and at the angles the original's endless preset uses.
func random_wave(number: int) -> Array:
	var n: int = maxi(1, number)
	var target: int = 3 * n - 2
	var fewest: int = mini(1 + n / 3, 10)
	var most: int = mini(10, n + 1)
	var top: int = 1 if n <= 2 else (2 if n == 3 else (3 if n <= 6 else 4))
	var tiers: Dictionary[int, Array] = {}
	var pool: Array = (_data.get("pool", []) as Array).duplicate()
	var extra: Dictionary = _data.get("pool_from_wave", {}) as Dictionary
	for from: Variant in extra:
		if n >= int(str(from)):
			pool.append_array(extra[from] as Array)
	for name: Variant in pool:
		var points: int = clampi(int(_kind(str(name)).get("points", 1)), 1, 4)
		if not tiers.has(points):
			tiers[points] = []
		tiers[points].append(str(name))
	var groups: Array = _distribution(target, fewest, most, 3, top, tiers)
	var angles: Array = _data.get("base_angles", [130, 210, 20, -30]) as Array
	var angle: float = float(angles[rng.randi_range(0, angles.size() - 1)]) + (0.5 - rng.randf()) * 20.0
	var entries: Array = []
	for group: Array in groups:
		if group.is_empty():
			continue
		var names: Array[String] = []
		for pair: Array in group:
			for count: int in int(pair[1]):
				var choices: Array = tiers.get(int(pair[0]), tiers.get(1, ["BomberBot"])) as Array
				names.append(str(choices[rng.randi_range(0, choices.size() - 1)]))
		var spacing: float = [10.0, 10.0, 10.0, 10.0, 10.0, 20.0, 20.0, 20.0, 20.0, 40.0][rng.randi_range(0, 9)]
		if rng.randf() < 0.7:  # split: every other bot from the front, so the two halves meet round the ring
			var split: Array[String] = []
			for i: int in names.size():
				if i % 2 == 0:
					split.append(names[i])
				else:
					split.push_front(names[i])
			names = split
		for name: String in names:
			angle += spacing * 0.5
			entries.append({"bot": name, "angle": angle})
			angle += spacing * 0.5
		angle += 40.0 if rng.randf() < 0.5 else 80.0
	if entries.is_empty():
		entries.append({"bot": "BomberBot", "angle": angle})
	return entries


## The original's _get_distribution: groups of [points, count] adding up to `target` points with
## `fewest`..`most` bots, values from 1 to `top`.
func _distribution(target: int, fewest: int, most: int, count: int, top: int, tiers: Dictionary[int, Array]) -> Array:
	var groups: Array = []
	for i: int in count:
		groups.append([])
	for step: int in 10 + 2 * most:
		var value: int = rng.randi_range(1, top)
		if not tiers.has(value):
			continue
		var group: Array = groups[rng.randi_range(0, count - 1)]
		var points: int = 0
		var bots: int = 0
		for each: Array in groups:
			for pair: Array in each:
				points += int(pair[0]) * int(pair[1])
				bots += int(pair[1])
		var room: int = mini(most - bots, (target - points) / value)
		if room > 0:
			var size: int = rng.randi_range(1, 6) if group.is_empty() else 2 * rng.randi_range(1, 3)
			group.append([value, mini(size, room)])
			points += value * mini(size, room)
			bots += mini(size, room)
		if points < target:
			continue
		if rng.randf() < 0.2:
			_drop(groups, 0)
		elif bots < fewest:
			_drop(groups, 1)
		elif bots > most:
			_drop(groups, -1)
		else:
			break
	return groups


## Removes one [points, count] entry: any (0), the highest valued (1) or the lowest (-1).
func _drop(groups: Array, which: int) -> void:
	var best: Array = []
	for group: Array in groups:
		for i: int in group.size():
			var value: int = int((group[i] as Array)[0])
			if best.is_empty() or which == 0 and rng.randf() < 0.5 or which > 0 and value > int(best[2]) or which < 0 and value < int(best[2]):
				best = [group, i, value]
	if not best.is_empty():
		(best[0] as Array).remove_at(int(best[1]))


## How many mines should lie on the arena in wave `number`.
func mines_for(number: int) -> int:
	var setup: Dictionary = _data.get("mines", {}) as Dictionary
	var from: int = int(setup.get("from_wave", 2))
	if number < from:
		return 0
	return clampi((number - from + 1) * int(setup.get("per_wave", 1)), 0, int(setup.get("most", 12)))


func live_mines() -> Array[BombMine]:
	var found: Array[BombMine] = []
	for ref: WeakRef in _mines:
		var mine: BombMine = ref.get_ref() as BombMine
		if is_instance_valid(mine) and mine.is_inside_tree() and not mine.is_queued_for_deletion():
			found.append(mine)
	return found


## Tops the mines on the floor up to `wanted`, on the bots' ring and inside it, clear of the players.
func _lay_mines(wanted: int) -> void:
	var lying: Array[BombMine] = live_mines()
	_mines.clear()
	for mine: BombMine in lying:
		_mines.append(weakref(mine))
	var clear: float = float((_data.get("mines", {}) as Dictionary).get("clear_of_players", 2.5))
	var radius: Array = _data.get("angle_radius", [6.0, 6.0]) as Array
	for i: int in maxi(0, wanted - lying.size()):
		for attempt: int in 8:
			var angle: float = rng.randf() * TAU
			var reach: float = sqrt(rng.randf_range(0.05, 0.9))
			var at: Vector3 = _ground(director.arena_centre() + Vector3(sin(angle) * float(radius[0]), 0.0, cos(angle) * float(radius[1])) * reach)
			if _near_player(at, clear) or _near_mine(at, 1.2):
				continue
			var mine: BombMine = (load(MINE_PATH) as PackedScene).instantiate() as BombMine
			add_child(mine)
			mine.global_position = at + Vector3.DOWN * 0.55
			for look: Node in mine.find_children("*", "GeometryInstance3D", true, false):
				(look as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_mines.append(weakref(mine))
			break


func _near_player(at: Vector3, reach: float) -> bool:
	for member: TeamManager.Member in director.teams.members:
		var body: SpazBody = member.actor()
		if body != null and body.global_position.distance_to(at) < reach:
			return true
	return false


func _near_mine(at: Vector3, reach: float) -> bool:
	for mine: BombMine in live_mines():
		if mine.global_position.distance_to(at) < reach:
			return true
	return false


# --- Positions -----------------------------------------------------------------------------------

func _kind(name: String) -> Dictionary:
	var kind: Variant = _kinds.get(name)
	return kind if kind is Dictionary else {"profile": "", "points": 1, "static": false, "walk_speed": 1.0}


func _onslaught_point(info: Dictionary) -> Vector3:
	if info.has("angle"):
		var radius: Array = _data.get("angle_radius", [6.0, 6.0]) as Array
		var angle: float = deg_to_rad(float(info["angle"]))
		var offset: Vector3 = Vector3(sin(angle) * float(radius[0]), 0.0, cos(angle) * float(radius[1]))
		return _ground(director.arena_centre() + offset)
	return _named_point(str(info.get("point", "")))


func _named_point(name: String) -> Vector3:
	var points: Dictionary = _data.get("points", {}) as Dictionary
	var at: Variant = points.get(name)
	if at is Array and (at as Array).size() == 3:
		return _ground(_world(_vector(at)))
	var anchors: Array[Node3D] = director.anchors(&"WavePoints")
	if anchors.is_empty():
		return director.arena_centre()
	return anchors[absi(name.hash()) % anchors.size()].global_position


## Puts a spawn on the floor; points off the arena are pulled toward the centre until they land.
func _ground(at: Vector3) -> Vector3:
	if not is_inside_tree():
		return at
	var centre: Vector3 = director.arena_centre()
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var point: Vector3 = at
	for attempt: int in 10:
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			point + Vector3.UP * 4.0, point + Vector3.DOWN * 8.0, 1)
		var hit: Dictionary = space.intersect_ray(query)
		if not hit.is_empty() and is_instance_valid(director.arena) and director.arena.is_ancestor_of(hit.collider):
			return (hit.position as Vector3) + Vector3.UP * 0.7
		point = point.lerp(Vector3(centre.x, point.y, centre.z), 0.15)
	return Vector3(centre.x, centre.y, centre.z)


func _vector(value: Variant) -> Vector3:
	var list: Array = value as Array
	return Vector3(float(list[0]), float(list[1]), float(list[2]))


func _world(local: Vector3) -> Vector3:
	return director.arena.to_global(local) if is_instance_valid(director.arena) and director.arena.is_inside_tree() else local


func _local(world: Vector3) -> Vector3:
	return director.arena.to_local(world) if is_instance_valid(director.arena) and director.arena.is_inside_tree() else world


## Static bots (original `static = True`) turn to face and throw but do not walk or jump.
class StationaryControl extends ControlSource:
	var inner: ControlSource

	func _init(source: ControlSource) -> void:
		inner = source if source != null else ScriptedControlSource.new()
		inner.action_pressed.connect(_forward)

	func _forward(action: StringName) -> void:
		if action != JUMP and action != MOVE and action != RUN:
			action_pressed.emit(action)

	func move_vector() -> Vector2:
		var wanted: Vector2 = inner.move_vector()
		return wanted.normalized() * AIM_INPUT if wanted.length_squared() > 0.0001 else Vector2.ZERO

	func run_strength() -> float:
		return 0.0

	func is_held(action: StringName) -> bool:
		return action != JUMP and inner.is_held(action)

	func just_pressed(action: StringName) -> bool:
		return action != JUMP and inner.just_pressed(action)

	func press(action: StringName) -> void:
		inner.press(action)
