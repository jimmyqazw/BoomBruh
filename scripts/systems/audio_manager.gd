class_name AudioManager
extends Node
## Sound effects driven by EventBus (T-604, DESIGN_ACTIVE §5.5). Sounds, variants, volumes and
## priorities come from assets/audio/sfx/sfx_table.json; volumes are the original
## bs.Sound.play() values (OpenAL caps gain at 1.0, so anything above plays at full level).
## - Fixed pools of AudioStreamPlayer3D (positional) and AudioStreamPlayer (cues), built once.
## - Each play picks a random variant and pitch 0.95–1.05×; cues (priority 3) keep pitch 1.0.
## - Clipping guard: each id has a per-frame limit, and the frame as a whole allows max_per_frame
##   plays. Over the limit a sound is dropped unless it outranks one already started this frame.
##   A full pool reuses the oldest lowest-priority voice of equal or lower priority.
## - Punch hits pick weak / normal / strong by damage like the original (< 10 %, 10–50 %, ≥ 50 %
##   of full health). TNT-sized blasts add the original's second and delayed third boom.
## Epic pitch is global (JuiceDirector sets AudioServer.playback_speed_scale).

signal played(id: StringName, usec: int)

const TABLE_PATH: String = "res://assets/audio/sfx/sfx_table.json"
const SFX_DIR: String = "res://assets/audio/sfx/"
const CUE_PRIORITY: int = 3
const TNT_RADIUS: float = 2.75
const TNT_ECHO_SECONDS: float = 0.25
const FULL_HEALTH: float = 100.0

@export var table_path: String = TABLE_PATH
@export_range(1, 64) var positional_voices: int = 24
@export_range(1, 32) var cue_voices: int = 8
## Plays allowed in one frame across all sounds.
@export_range(1, 64) var max_per_frame: int = 10
@export_range(0.5, 2.0) var pitch_min: float = 0.95
@export_range(0.5, 2.0) var pitch_max: float = 1.05
@export_range(-80.0, 24.0) var volume_db: float = 0.0
@export var enabled: bool = true
## Damage share of full health for the normal and strong punch sounds (original 100 / 500 of 1000).
@export_range(0.0, 1.0) var punch_normal_share: float = 0.1
@export_range(0.0, 1.0) var punch_strong_share: float = 0.5
## Character voice: chance of a grunt on a punch, minimum damage for a pain sound.
@export_range(0.0, 1.0) var grunt_chance: float = 0.5
@export_range(0.0, 1000.0) var hurt_damage: float = 10.0
## Landing sound from this touchdown speed (m/s); full volume at land_full_speed.
@export_range(0.0, 100.0) var land_min_speed: float = 6.0
@export_range(0.1, 100.0) var land_full_speed: float = 15.0
## Countdown ticks for the last N seconds; the last 3 use the higher tick.
@export_range(0, 60) var countdown_from: int = 10
## 3D attenuation: distance at which a sound plays at full level, and the cut-off.
@export_range(0.1, 100.0) var unit_size: float = 12.0
@export_range(1.0, 500.0) var max_distance: float = 80.0
@export var rng_seed: int = 0
## Under the headless display (Dummy audio driver) players are not started: that driver never
## releases finished playbacks. Bookkeeping, limits and `played` still run. Tests of the real
## playback switch this off and run windowed.
@export var headless_silent: bool = true

var _sounds: Dictionary[StringName, Dictionary] = {}
var _streams: Dictionary[StringName, Array] = {}
var _positional: Array[AudioStreamPlayer3D] = []
var _cues: Array[AudioStreamPlayer] = []
## player instance id → {"id", "priority", "frame", "order"}
var _owner: Dictionary[int, Dictionary] = {}
var _frame: int = -1
var _frame_plays: Array[Dictionary] = []
var _order: int = 0
var _queue: Array[Dictionary] = []
var _scores: Dictionary[int, int] = {}
var _last_second: int = -1
var _dropped: int = 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = rng_seed
	load_table(table_path)
	var bus: StringName = &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master"
	for i: int in positional_voices:
		var voice := AudioStreamPlayer3D.new()
		voice.bus = bus
		voice.unit_size = unit_size
		voice.max_distance = max_distance
		voice.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(voice)
		_positional.append(voice)
	for i: int in cue_voices:
		var cue := AudioStreamPlayer.new()
		cue.bus = bus
		add_child(cue)
		_cues.append(cue)


func _enter_tree() -> void:
	for pair: Array in _bindings():
		var event: Signal = pair[0]
		if not event.is_connected(pair[1]):
			event.connect(pair[1])


func _exit_tree() -> void:
	stop_all()
	for pair: Array in _bindings():
		var event: Signal = pair[0]
		if event.is_connected(pair[1]):
			event.disconnect(pair[1])


func _bindings() -> Array:
	return [[EventBus.explosion_occurred, _on_explosion], [EventBus.entity_damaged, _on_damaged],
		[EventBus.punch_thrown, _on_punch], [EventBus.body_thrown, _on_thrown],
		[EventBus.character_jumped, _on_jumped], [EventBus.character_landed, _on_landed],
		[EventBus.entity_frozen, _on_frozen], [EventBus.entity_shattered, _on_shattered],
		[EventBus.powerup_picked_up, _on_pickup], [EventBus.character_died, _on_died],
		[EventBus.entity_fell_out, _on_fell_out], [EventBus.character_spawned, _on_spawned],
		[EventBus.goal_entered, _on_goal], [EventBus.score_changed, _on_score],
		[EventBus.time_remaining_changed, _on_time], [EventBus.round_started, _on_round_started],
		[EventBus.round_ended, _on_round_ended]]


## Reads the sound table and loads every variant. Returns the number of sound ids.
func load_table(path: String) -> int:
	_sounds.clear()
	_streams.clear()
	if not FileAccess.file_exists(path):
		push_warning("AudioManager: missing sound table '%s'" % path)
		return 0
	var json := JSON.new()
	var data: Variant = json.data if json.parse(FileAccess.get_file_as_string(path)) == OK else null
	if not data is Dictionary or not (data as Dictionary).get("sounds") is Dictionary:
		push_warning("AudioManager: bad sound table '%s'" % path)
		return 0
	var sounds: Dictionary = (data as Dictionary)["sounds"]
	for key: Variant in sounds:
		var info: Variant = sounds[key]
		if not info is Dictionary:
			continue
		var streams: Array = []
		for file: Variant in (info as Dictionary).get("files", []):
			var stream_path: String = SFX_DIR + str(file) + ".wav"
			if ResourceLoader.exists(stream_path):
				var stream: AudioStream = load(stream_path) as AudioStream
				if stream != null:
					streams.append(stream)
		if streams.is_empty():
			continue
		var id := StringName(str(key))
		_sounds[id] = info
		_streams[id] = streams
	return _sounds.size()


func has_sound(id: StringName) -> bool:
	return _sounds.has(id)


func sound_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	ids.assign(_sounds.keys())
	return ids


## Effective level (dB) of a sound before the 3D falloff.
func level_db(id: StringName) -> float:
	var info: Dictionary = _sounds.get(id, {})
	var volume: float = float(info.get("volume", 1.0))
	if not is_finite(volume) or volume <= 0.0:
		return -80.0
	return linear_to_db(minf(volume, 1.0)) + volume_db


func voices_playing() -> int:
	var count: int = 0
	for voice: AudioStreamPlayer3D in _positional:
		count += 1 if voice.playing else 0
	for cue: AudioStreamPlayer in _cues:
		count += 1 if cue.playing else 0
	return count


func plays_this_frame() -> int:
	_new_frame()
	return _frame_plays.size()


func dropped() -> int:
	return _dropped


func stop_all() -> void:
	for voice: AudioStreamPlayer3D in _positional:
		voice.stop()
	for cue: AudioStreamPlayer in _cues:
		cue.stop()
	_owner.clear()
	_queue.clear()
	_frame_plays.clear()


## Plays `id` at `at` (a non-finite position plays it as a flat cue). Returns false when unknown,
## disabled or dropped by the per-frame or pool limits.
func play(id: StringName, at: Vector3 = Vector3.INF, scale: float = 1.0) -> bool:
	if not enabled or not _sounds.has(id) or not is_finite(scale) or scale <= 0.0:
		return false
	var info: Dictionary = _sounds[id]
	var priority: int = int(info.get("priority", 1))
	_new_frame()
	var same: int = 0
	for entry: Dictionary in _frame_plays:
		same += 1 if entry["id"] == id else 0
	if same >= maxi(1, int(info.get("per_frame", 2))):
		_dropped += 1
		return false
	if _frame_plays.size() >= max_per_frame and not _bump(priority):
		_dropped += 1
		return false
	var positional: bool = bool(info.get("positional", true)) and at.is_finite()
	var player: Node = _voice(positional, priority)
	if player == null:
		_dropped += 1
		return false
	var streams: Array = _streams[id]
	var stream: AudioStream = streams[_rng.randi_range(0, streams.size() - 1)]
	var pitch: float = 1.0 if priority >= CUE_PRIORITY else _rng.randf_range(minf(pitch_min, pitch_max), maxf(pitch_min, pitch_max))
	var level: float = clampf(level_db(id) + linear_to_db(minf(scale, 4.0)), -80.0, 24.0)
	var audible: bool = not (headless_silent and DisplayServer.get_name() == "headless")
	if positional:
		var voice := player as AudioStreamPlayer3D
		voice.stream = stream
		voice.pitch_scale = pitch
		voice.volume_db = level
		voice.global_position = at
		if audible:
			voice.play()
	else:
		var cue := player as AudioStreamPlayer
		cue.stream = stream
		cue.pitch_scale = pitch
		cue.volume_db = level
		if audible:
			cue.play()
	_order += 1
	var record: Dictionary = {"id": id, "priority": priority, "frame": _frame, "order": _order, "player": player}
	_owner[player.get_instance_id()] = record
	_frame_plays.append(record)
	played.emit(id, Time.get_ticks_usec())
	return true


## Plays `id` after `seconds` of game time.
func play_later(id: StringName, seconds: float, at: Vector3 = Vector3.INF) -> bool:
	if not enabled or not _sounds.has(id) or not is_finite(seconds) or seconds < 0.0:
		return false
	_queue.append({"id": id, "left": minf(seconds, 30.0), "at": at})
	return true


func _process(delta: float) -> void:
	if _queue.is_empty():
		return
	var dt: float = clampf(delta, 0.0, 1.0) if is_finite(delta) else 0.0
	for entry: Dictionary in _queue.duplicate():
		entry["left"] = float(entry["left"]) - dt
		if float(entry["left"]) <= 0.0:
			_queue.erase(entry)
			play(entry["id"], entry["at"])


## Frees a slot this frame by stopping a lower-priority sound started this frame.
func _bump(priority: int) -> bool:
	var weakest: Dictionary = {}
	for entry: Dictionary in _frame_plays:
		if int(entry["priority"]) < priority and (weakest.is_empty() or int(entry["priority"]) < int(weakest["priority"])):
			weakest = entry
	if weakest.is_empty():
		return false
	var player: Node = weakest["player"]
	if is_instance_valid(player):
		player.call(&"stop")
		_owner.erase(player.get_instance_id())
	_frame_plays.erase(weakest)
	return true


## An idle voice, or the oldest one of the lowest priority not above `priority`.
func _voice(positional: bool, priority: int) -> Node:
	var pool: Array = _positional if positional else _cues
	var steal: Node = null
	var steal_rank: Array = []
	for player: Node in pool:
		if not player.get(&"playing"):
			return player
		var record: Dictionary = _owner.get(player.get_instance_id(), {})
		var rank: Array = [int(record.get("priority", 0)), int(record.get("order", 0))]
		if rank[0] <= priority and (steal == null or rank < steal_rank):
			steal = player
			steal_rank = rank
	if steal != null:
		steal.call(&"stop")
	return steal


func _new_frame() -> void:
	var frame: int = Engine.get_process_frames()
	if frame != _frame:
		_frame = frame
		_frame_plays.clear()


static func _spot(node: Node3D) -> Vector3:
	if is_instance_valid(node) and node.is_inside_tree():
		return node.global_position
	return Vector3.INF


func _on_explosion(at: Vector3, radius: float) -> void:
	play(&"explosion", at)
	play(&"debris", at)
	if is_finite(radius) and radius >= TNT_RADIUS:
		play_later(&"explosion", 0.0, at)
		play_later(&"explosion", TNT_ECHO_SECONDS, at)
		play_later(&"debris", TNT_ECHO_SECONDS, at)


func _on_damaged(entity: Node3D, damage: float, _stun: float, _source: Node3D, weapon: StringName) -> void:
	if not is_finite(damage) or damage <= 0.0:
		return
	var at: Vector3 = _spot(entity)
	if weapon == &"punch":
		var share: float = damage / FULL_HEALTH
		var id: StringName = &"punch_strong" if share >= punch_strong_share else (&"punch" if share >= punch_normal_share else &"punch_weak")
		play(id, at)
	if damage >= hurt_damage:
		play(&"voice_hurt", at)


func _on_punch(attacker: Node3D) -> void:
	var at: Vector3 = _spot(attacker)
	play(&"swish", at)
	if _rng.randf() < grunt_chance:
		play(&"voice_grunt", at)


func _on_thrown(thrower: Node3D, _body: Node3D, _velocity: Vector3) -> void:
	play(&"throw", _spot(thrower))


func _on_jumped(character: Node3D) -> void:
	play(&"jump", _spot(character))


func _on_landed(character: Node3D, speed: float) -> void:
	if is_finite(speed) and speed >= land_min_speed:
		play(&"land", _spot(character), clampf(speed / maxf(land_full_speed, 0.1), 0.2, 1.0))


func _on_frozen(entity: Node3D, _seconds: float) -> void:
	play(&"freeze", _spot(entity))


func _on_shattered(entity: Node3D) -> void:
	play(&"shatter", _spot(entity))


func _on_pickup(entity: Node3D, powerup_id: StringName) -> void:
	var at: Vector3 = _spot(entity)
	play(&"pickup", at)
	match powerup_id:
		&"health":
			play(&"heal", at)
		&"shield":
			play(&"shield_up", at)
		&"curse":
			play(&"curse", at)


func _on_died(character: Node3D, _killer: Node3D) -> void:
	play(&"voice_death", _spot(character))


func _on_fell_out(entity: Node3D) -> void:
	play(&"voice_fall", _spot(entity))


func _on_spawned(character: Node3D, _seat: int) -> void:
	play(&"spawn", _spot(character))


func _on_goal(_team: int, _ball: Node3D) -> void:
	play(&"whistle")


func _on_score(id: int, score: int) -> void:
	var before: int = _scores.get(id, score)
	_scores[id] = score
	if score > before:
		play(&"score")


func _on_time(seconds: float) -> void:
	var whole: int = ceili(seconds) if is_finite(seconds) else -1
	if whole == _last_second:
		return
	var falling: bool = _last_second < 0 or whole < _last_second
	_last_second = whole
	if not falling or whole <= 0 or whole > countdown_from:
		return
	play(&"tick_final" if whole <= 3 else &"tick")


func _on_round_started(_round: int) -> void:
	_scores.clear()
	_last_second = -1
	play(&"round_start")


func _on_round_ended(_winners: Array[int]) -> void:
	play(&"horn")
