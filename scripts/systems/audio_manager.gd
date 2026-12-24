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
## - Pain voice: a hit of hurt_damage or more says voice_hurt; a heavy one (the strong-punch share
##   of full health or more, any weapon) says voice_hurt_heavy instead when the table has it.
## - Fall scream (PO 2026-12-23): only for really going off the map, never for a death on land or
##   a near miss. A live character off the ground with no floor (world_solid) within void_depth
##   under its head, dropping faster than drop_speed and already fall_margin below where it last
##   stood, screams; at most once a second and never over a scream still playing. Flying out over
##   the edge and landing back is silent. Falling out of the arena screams if it was not already.
##   The scream follows the head and sinks away from it at recede_speed while fading by
##   recede_fade_db per second, so it sounds farther and farther off. A scream whose character dies
##   over solid ground stops.
## - Distance (PO 2026-12-23): the farther a sound is from the camera, the quieter and duller it
##   is. The camera stands some 26–36 m from the action, where Godot's own falloff hardly differs,
##   so this is a straight loss per metre, kept up to date while a sound or the camera moves.
## - Fuse hiss: the bombs whose fuse burns nearest to the camera each get one of fuse_voices looping
##   players, which follows the bomb and stops with it (original: a sound node on the bomb).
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
@export_range(0, 16) var fuse_voices: int = 6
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
## Falling speed (m/s) a fall over the void must reach before it screams.
@export_range(0.0, 100.0) var drop_speed: float = 4.0
## No floor this far (m) under the head counts as over the void.
@export_range(1.0, 200.0) var void_depth: float = 15.0
## A fall only screams once the head is this far below where the character last stood (m): by
## then it cannot get back onto the map.
@export_range(0.0, 20.0) var fall_margin: float = 1.5
## How fast (m/s) the scream sinks away below the head, and how fast (dB/s) it fades.
@export_range(0.0, 100.0) var recede_speed: float = 6.0
@export_range(0.0, 60.0) var recede_fade_db: float = 6.0
## Landing sound from this touchdown speed (m/s); full volume at land_full_speed.
@export_range(0.0, 100.0) var land_min_speed: float = 6.0
@export_range(0.1, 100.0) var land_full_speed: float = 15.0
## Countdown ticks for the last N seconds; the last 3 use the higher tick.
@export_range(0, 60) var countdown_from: int = 10
## Up to near_distance (m) from the camera a sound plays at full level; beyond it loses
## loss_per_metre (dB), far_loss (dB) at most.
@export_range(0.0, 200.0) var near_distance: float = 19.0
@export_range(0.0, 10.0) var loss_per_metre: float = 1.1
@export_range(0.0, 80.0) var far_loss: float = 24.0
## Highs above this (Hz) are dulled: near the camera, and at far_loss.
@export_range(500.0, 20000.0) var near_cutoff: float = 14000.0
@export_range(500.0, 20000.0) var far_cutoff: float = 1800.0
## Many punches at once must not rattle like firecrackers (PO 2026-12-23): each hit within
## punch_crowd_seconds after others is quieter by punch_crowd_step (dB) per hit, punch_crowd_max at
## most; a strong hit loses half as much.
@export_range(0.05, 5.0) var punch_crowd_seconds: float = 0.45
@export_range(0.0, 12.0) var punch_crowd_step: float = 3.5
@export_range(0.0, 40.0) var punch_crowd_max: float = 10.0
## Hits landing together (one punch through several people) are one sound, the strongest: those
## within this time (s) of the last one are left out. Stacked copies are heard as a pop.
@export_range(0.0, 0.5) var punch_together_seconds: float = 0.04
@export var rng_seed: int = 0
## Under the headless display (Dummy audio driver) players are not started: that driver never
## releases finished playbacks. Bookkeeping, limits and `played` still run. Tests of the real
## playback switch this off and run windowed.
@export var headless_silent: bool = true

var _sounds: Dictionary[StringName, Dictionary] = {}
var _streams: Dictionary[StringName, Array] = {}
var _positional: Array[AudioStreamPlayer3D] = []
var _cues: Array[AudioStreamPlayer] = []
var _hisses: Array[AudioStreamPlayer3D] = []
## Which BombFuse (instance id) each hiss follows, 0 for none.
var _hissing: Array[int] = []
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
## Characters that can scream: instance id → {"body": WeakRef, "last": s, "until": s,
## "voice": AudioStreamPlayer3D or null, "age": s, "level": dB, "at": last spot}.
var _screamers: Dictionary[int, Dictionary] = {}
var _clock: float = 0.0
## How many punches were just heard; fades to 0 over punch_crowd_seconds.
var _punch_crowd: float = 0.0
## Hits of this physics step, waiting for the strongest: {"share": of full health, "at": spot}.
var _punch_waiting: Dictionary = {}
var _punch_last: float = -INF


func _ready() -> void:
	_rng.seed = rng_seed
	load_table(table_path)
	var bus: StringName = &"SFX" if AudioServer.get_bus_index(&"SFX") >= 0 else &"Master"
	for i: int in positional_voices:
		var voice := AudioStreamPlayer3D.new()
		voice.bus = bus
		voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		voice.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(voice)
		_positional.append(voice)
	for i: int in cue_voices:
		var cue := AudioStreamPlayer.new()
		cue.bus = bus
		add_child(cue)
		_cues.append(cue)
	var loops := Node.new()
	loops.name = "FuseHiss"
	add_child(loops)
	for i: int in fuse_voices:
		var hiss := AudioStreamPlayer3D.new()
		hiss.bus = bus
		hiss.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
		hiss.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		loops.add_child(hiss)
		_hisses.append(hiss)
		_hissing.append(0)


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


## What a sound at `at` loses to its distance from the camera (dB, 0 or more).
func distance_loss(at: Vector3) -> float:
	var camera: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera == null or not at.is_finite() or not camera.global_position.is_finite():
		return 0.0
	return clampf((camera.global_position.distance_to(at) - near_distance) * loss_per_metre, 0.0, far_loss)


## The highest cutoff (Hz) the filter can bear. Above half the output's rate it blows up to infinity, and from then on
## everything is silent, music too: a Bluetooth headset whose microphone is in use runs at only 16000 Hz.
static func highest_cutoff(mix_rate: float) -> float:
	return clampf(mix_rate * 0.4, 500.0, 20000.0) if is_finite(mix_rate) else 5000.0


## Sets how loud and how dull a voice of the given level (dB) is at the place where it is now.
func _set_distance(voice: AudioStreamPlayer3D, level: float) -> void:
	var loss: float = distance_loss(voice.global_position)
	voice.volume_db = clampf(level - loss, -80.0, 24.0)
	voice.attenuation_filter_cutoff_hz = minf(lerpf(near_cutoff, far_cutoff, loss / far_loss if far_loss > 0.0 else 0.0), highest_cutoff(AudioServer.get_mix_rate()))


## Pitch the table gives a sound (1 when it gives none).
func base_pitch(id: StringName) -> float:
	var pitch: float = float((_sounds.get(id, {}) as Dictionary).get("pitch", 1.0))
	return clampf(pitch, 0.25, 4.0) if is_finite(pitch) else 1.0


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
	for i: int in _hisses.size():
		_quiet(i)
	_owner.clear()
	_queue.clear()
	_frame_plays.clear()
	_punch_waiting = {}
	_punch_last = -INF
	_punch_crowd = 0.0
	for state: Dictionary in _screamers.values():
		state["voice"] = null
		state["until"] = -INF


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
	pitch *= base_pitch(id)
	var level: float = clampf(level_db(id) + linear_to_db(minf(scale, 4.0)), -80.0, 24.0)
	var audible: bool = not (headless_silent and DisplayServer.get_name() == "headless")
	if positional:
		var voice := player as AudioStreamPlayer3D
		voice.stream = stream
		voice.pitch_scale = pitch
		voice.global_position = at
		_set_distance(voice, level)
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
	var record: Dictionary = {"id": id, "priority": priority, "frame": _frame, "order": _order, "player": player, "level": level}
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


## Bombs whose fuse is heard now.
func hiss_count() -> int:
	return _hissing.size() - _hissing.count(0)


func _quiet(index: int) -> void:
	_hissing[index] = 0
	if is_instance_valid(_hisses[index]):
		_hisses[index].stop()


## Keeps the hiss on the burning fuses nearest to the camera. A bomb keeps its player while it burns.
func _update_hiss() -> void:
	var burning: Dictionary[int, BombFuse] = {}
	if enabled and _sounds.has(&"fuse") and is_inside_tree():
		for node: Node in get_tree().get_nodes_in_group(BombFuse.GROUP):
			var fuse := node as BombFuse
			if fuse != null and fuse.is_burning() and fuse.global_position.is_finite():
				burning[fuse.get_instance_id()] = fuse
	if burning.size() > _hisses.size():
		var camera: Camera3D = get_viewport().get_camera_3d()
		var ear: Vector3 = camera.global_position if camera != null else Vector3.ZERO
		var ids: Array = burning.keys()
		ids.sort_custom(func(a: int, b: int) -> bool:
			return ear.distance_squared_to(burning[a].global_position) < ear.distance_squared_to(burning[b].global_position))
		for id: int in ids.slice(_hisses.size()):
			burning.erase(id)
	for i: int in _hisses.size():
		if _hissing[i] != 0 and not burning.has(_hissing[i]):
			_quiet(i)
	for id: int in burning:
		var slot: int = _hissing.find(id)
		if slot < 0:
			slot = _hissing.find(0)
			_hissing[slot] = id
			var hiss: AudioStreamPlayer3D = _hisses[slot]
			hiss.stream = _streams[&"fuse"][0]
			hiss.pitch_scale = base_pitch(&"fuse") * _rng.randf_range(minf(pitch_min, pitch_max), maxf(pitch_min, pitch_max))
			hiss.global_position = burning[id].global_position
			_set_distance(hiss, level_db(&"fuse"))
			if not (headless_silent and DisplayServer.get_name() == "headless"):
				# Each starts somewhere else in the loop, so several do not crackle in step.
				hiss.play(_rng.randf() * hiss.stream.get_length())
		_hisses[slot].global_position = burning[id].global_position
		_set_distance(_hisses[slot], level_db(&"fuse"))


func _process(delta: float) -> void:
	_update_hiss()
	for voice: AudioStreamPlayer3D in _positional:
		if _owner.has(voice.get_instance_id()):
			_set_distance(voice, float(_owner[voice.get_instance_id()].get("level", 0.0)))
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
	if EventBus.explosion_effect == &"freeze" and has_sound(&"ice_explosion"):
		play(&"ice_explosion", at)
		return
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
		if _punch_waiting.is_empty():
			_play_punch.call_deferred()
		if damage / FULL_HEALTH > float(_punch_waiting.get("share", 0.0)):
			_punch_waiting = {"share": damage / FULL_HEALTH, "at": at}
	if damage >= hurt_damage:
		var heavy: bool = damage / FULL_HEALTH >= punch_strong_share and _sounds.has(&"voice_hurt_heavy")
		play(&"voice_hurt_heavy" if heavy else &"voice_hurt", at)


## Plays the strongest hit of this step.
func _play_punch() -> void:
	var hit: Dictionary = _punch_waiting
	_punch_waiting = {}
	if hit.is_empty() or _clock - _punch_last < punch_together_seconds:
		return
	var share: float = hit["share"]
	var id: StringName = &"punch_strong" if share >= punch_strong_share else (&"punch" if share >= punch_normal_share else &"punch_weak")
	var less: float = minf(_punch_crowd * punch_crowd_step, punch_crowd_max) * (0.5 if id == &"punch_strong" else 1.0)
	if play(id, hit["at"], db_to_linear(-less)):
		_punch_crowd += 1.0
		_punch_last = _clock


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
	if not is_screaming(entity):
		_scream(entity)


func _on_spawned(character: Node3D, _seat: int) -> void:
	play(&"spawn", _spot(character))
	if character is SpazBody:
		_screamers[character.get_instance_id()] = _scream_state(character)


## Whether `character`'s fall scream is still playing.
func is_screaming(character: Node3D) -> bool:
	if not is_instance_valid(character):
		return false
	var state: Dictionary = _screamers.get(character.get_instance_id(), {})
	return _clock < float(state.get("until", -INF))


## Whether there is no solid floor within void_depth under `body`'s head.
func over_void(body: SpazBody) -> bool:
	if not is_instance_valid(body) or not body.is_inside_tree() or body.parts.is_empty():
		return false
	var from: Vector3 = body.head().global_position
	if not from.is_finite():
		return false
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * void_depth, 1)
	var skip: Array[RID] = []
	for part: RigidBody3D in body.parts:
		if is_instance_valid(part):
			skip.append(part.get_rid())
	query.exclude = skip
	return body.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func _physics_process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 1.0) if is_finite(delta) else 0.0
	_clock += dt
	_punch_crowd = maxf(0.0, _punch_crowd - _punch_crowd * dt / punch_crowd_seconds)
	for id: int in _screamers.keys():
		var state: Dictionary = _screamers[id]
		var body := (state["body"] as WeakRef).get_ref() as SpazBody
		_recede(state, body, dt)
		if body == null:
			if not is_screaming_state(state):
				_screamers.erase(id)
			continue
		if not body.is_inside_tree() or body.parts.is_empty():
			continue
		if body.dead:
			if is_screaming_state(state) and not over_void(body):
				_hush(state)
			continue
		var height: float = body.head().global_position.y
		if body.footing or not is_finite(float(state["stood"])):
			state["stood"] = height
		if body.footing or _clock - float(state["last"]) <= 1.0:
			continue
		var velocity: Vector3 = body.head().linear_velocity
		if not velocity.is_finite() or not is_finite(height):
			continue
		var below: bool = height < float(state["stood"]) - fall_margin
		if velocity.y < -drop_speed and below and over_void(body):
			if not is_screaming_state(state):
				_scream(body)
			state["last"] = _clock


func is_screaming_state(state: Dictionary) -> bool:
	return _clock < float(state.get("until", -INF))


func _scream_state(character: Node3D) -> Dictionary:
	return {"body": weakref(character), "last": -INF, "until": -INF, "voice": null, "age": 0.0, "level": 0.0, "at": Vector3.INF, "stood": INF}


func _scream(character: Node3D) -> void:
	var at: Vector3 = _spot(character)
	if character is SpazBody and not (character as SpazBody).parts.is_empty():
		at = (character as SpazBody).head().global_position
	if not play(&"voice_fall", at) or not is_instance_valid(character):
		return
	var voice := (_frame_plays[-1] as Dictionary).get("player") as AudioStreamPlayer3D
	var length: float = 1.0
	if voice != null and voice.stream != null:
		length = maxf(0.2, voice.stream.get_length() / maxf(voice.pitch_scale, 0.01))
	var id: int = character.get_instance_id()
	var state: Dictionary = _screamers.get(id, _scream_state(character))
	state["last"] = _clock
	state["until"] = _clock + length
	state["voice"] = voice
	state["age"] = 0.0
	state["level"] = float((_owner.get(voice.get_instance_id(), {}) as Dictionary).get("level", 0.0)) if voice != null else 0.0
	state["at"] = at
	_screamers[id] = state


## Moves a playing scream along with the head, sinking and fading it with age.
func _recede(state: Dictionary, body: SpazBody, dt: float) -> void:
	var voice := state.get("voice") as AudioStreamPlayer3D
	if voice == null or not is_instance_valid(voice) or not is_screaming_state(state):
		state["voice"] = null
		return
	var record: Dictionary = _owner.get(voice.get_instance_id(), {})
	if record.get("id", &"") != &"voice_fall":
		# Stolen by another sound or stopped: the scream is over.
		state["voice"] = null
		state["until"] = _clock
		return
	var age: float = float(state["age"]) + dt
	state["age"] = age
	var at: Vector3 = state["at"]
	if is_instance_valid(body) and body.is_inside_tree() and not body.parts.is_empty() and body.head().global_position.is_finite():
		at = body.head().global_position
		state["at"] = at
	if at.is_finite():
		voice.global_position = at + Vector3.DOWN * recede_speed * age
	record["level"] = clampf(float(state["level"]) - recede_fade_db * age, -80.0, 24.0)
	_set_distance(voice, record["level"])


func _hush(state: Dictionary) -> void:
	var voice := state.get("voice") as AudioStreamPlayer3D
	if voice != null and is_instance_valid(voice) and (_owner.get(voice.get_instance_id(), {}) as Dictionary).get("id", &"") == &"voice_fall":
		voice.stop()
		_owner.erase(voice.get_instance_id())
	state["voice"] = null
	state["until"] = _clock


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
