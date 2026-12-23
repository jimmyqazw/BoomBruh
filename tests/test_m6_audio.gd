extends Node3D
## T-604 R2: EventBus-driven SFX pool, variants, pitch, per-frame limits, latency, lifecycle.
## GODOT_MCP_RUNTIME=0 godot --always-on-top --path . res://tests/test_m6_audio.tscn
## Run it windowed: the headless Dummy audio driver never releases finished playbacks, so a headless
## run passes the same checks but reports AudioStreamPlaybackWAV leaks at exit (engine artifact).

const STEP: float = 1.0 / 60.0

## The T-604 ids on stand-in files: the synthesized sounds were removed (PO 2026-12-22).
const STAND_IN: String = "res://tests/fixtures/sfx_stand_in.json"
var _checks: int = 0
var _failures: int = 0
var _audio: AudioManager
var _log: Array[StringName] = []
var _stamps: Array[int] = []
var _actor: Node3D


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_actor = Node3D.new()
	add_child(_actor)
	_audio = _new_audio()
	_audio.played.connect(func(id: StringName, usec: int) -> void:
		_log.append(id)
		_stamps.append(usec))
	await _frames(2)
	_table()
	# An effect, because the settings menu (GameSettings) owns the volume of all three buses.
	var quieter: AudioEffectAmplify = AudioServer.get_bus_effect(0, 0) as AudioEffectAmplify if AudioServer.get_bus_effect_count(0) > 0 else null
	_check(AudioServer.get_bus_index(&"SFX") > 0 and AudioServer.get_bus_index(&"Music") > 0 and quieter != null and quieter.volume_db < 0.0,
		"default_bus_layout.tres loads: SFX and Music buses, and everything turned down after the volume sliders")
	await _fuse_hiss()
	await _distance()
	await _events()
	await _latency()
	await _pitch_and_levels()
	await _limits()
	await _extremes()
	await _rapid()
	await _cycles()
	_audio.stop_all()
	await _frames(2)
	print("T-604 AUDIO %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _new_audio(parent: Node = self) -> AudioManager:
	var audio := AudioManager.new()
	audio.rng_seed = 9
	audio.table_path = STAND_IN
	audio.headless_silent = false
	parent.add_child(audio)
	return audio


## Clears the log and moves to a fresh frame so per-frame limits start at zero.
func _fresh() -> void:
	_audio.stop_all()
	await _frames(1)
	_log.clear()
	_stamps.clear()


func _table() -> void:
	var real: Dictionary = (JSON.parse_string(FileAccess.get_file_as_string(AudioManager.TABLE_PATH)) as Dictionary)["sounds"]
	var probe := AudioManager.new()
	add_child(probe)
	_check(probe.sound_ids().size() == real.size() and probe.has_sound(&"voice_fall") and probe.has_sound(&"fuse"),
		"the real table loads every id it lists (%d: the fall scream and the fuse)" % real.size())
	probe.queue_free()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(STAND_IN))
	var sounds: Dictionary = data["sounds"]
	var files: int = 0
	var wav: bool = true
	for key: String in sounds:
		for file: String in (sounds[key] as Dictionary)["files"]:
			files += 1
			wav = wav and load(AudioManager.SFX_DIR + file + ".wav") is AudioStreamWAV
	_check(_audio.sound_ids().size() == sounds.size() and wav,
		"stand-in table: %d ids, %d variant files, all import as AudioStreamWAV" % [sounds.size(), files])
	var credits: String = FileAccess.get_file_as_string("res://assets/audio/sfx/CREDITS.md")
	var listed: bool = true
	for name: String in DirAccess.get_files_at("res://assets/audio/sfx/"):
		if name.ends_with(".wav"):
			listed = listed and credits.contains("`%s`" % name)
	_check(listed, "every .wav is listed in assets/audio/sfx/CREDITS.md")
	var voices: int = 0
	var cues: int = 0
	for child: Node in _audio.get_children():
		voices += 1 if child is AudioStreamPlayer3D else 0
		cues += 1 if child is AudioStreamPlayer else 0
	_check(voices == 24 and cues == 8, "pools built once: 24 positional voices, 8 cue voices")


## The burning fuse of each bomb hisses in a loop, follows it and stops with it.
func _fuse_hiss() -> void:
	var probe := AudioManager.new()
	add_child(probe)
	var loop := load(AudioManager.SFX_DIR + "fuse_sparkler.wav") as AudioStreamWAV
	_check(loop != null and loop.loop_mode == AudioStreamWAV.LOOP_FORWARD, "the fuse sound is imported as a loop")
	_check(probe.has_sound(&"explosion") and probe.has_sound(&"punch_weak") and probe.has_sound(&"punch") \
		and probe.has_sound(&"punch_strong") and not probe.has_sound(&"voice_hurt") and not probe.has_sound(&"voice_hurt_heavy"),
		"explosions and punches are heard, there is no pain voice (PO 2026-12-23)")
	var bombs: Array[BombBase] = []
	for i: int in probe.fuse_voices + 3:
		var bomb := (load("res://scenes/weapons/bomb_basic.tscn") as PackedScene).instantiate() as BombBase
		bomb.freeze = true
		bomb.position = Vector3(i * 2.0, 50.0, 0.0)
		add_child(bomb)
		bombs.append(bomb)
	var mine := (load("res://scenes/weapons/bomb_mine.tscn") as PackedScene).instantiate() as Node3D
	mine.position = Vector3(0, 60, 0)
	add_child(mine)
	await _frames(2)
	var pitch: float = probe._hisses[0].pitch_scale / probe.base_pitch(&"fuse")
	_check(probe.base_pitch(&"fuse") > 1.0 and pitch >= probe.pitch_min - 0.001 and pitch <= probe.pitch_max + 0.001,
		"the hiss plays at the pitch the sound table gives it")
	_check(probe.hiss_count() == probe.fuse_voices, "many burning fuses share %d looping players" % probe.fuse_voices)
	while bombs.size() > 1:
		(bombs.pop_back() as BombBase).queue_free()
	await _frames(3)
	bombs[0].global_position = Vector3(5, 55, 5)
	await _frames(2)
	var slot: int = 0
	while slot < probe._hissing.size() - 1 and probe._hissing[slot] == 0:
		slot += 1
	_check(probe.hiss_count() == 1 and probe._hisses[slot].global_position.distance_to(bombs[0].global_position) < 0.6,
		"one bomb left (and a mine without a fuse): one hiss, and it follows the bomb")
	bombs[0].queue_free()
	mine.queue_free()
	await _frames(3)
	_check(probe.hiss_count() == 0, "the hiss ends with the bomb")
	probe.queue_free()
	await _frames(1)


## The farther from the camera, the quieter and duller; also while the camera moves.
func _distance() -> void:
	var before: Camera3D = get_viewport().get_camera_3d()
	var camera := Camera3D.new()
	add_child(camera)
	camera.global_position = Vector3(0, 200, 0)
	camera.make_current()
	var probe := AudioManager.new()
	add_child(probe)
	var level: float = probe.level_db(&"voice_fall")
	var volumes: Array[float] = []
	var cutoffs: Array[float] = []
	var voice: AudioStreamPlayer3D = null
	for metres: float in [probe.near_distance * 0.5, 26.0, 31.0, 36.0, 500.0]:
		probe.play(&"voice_fall", camera.global_position + Vector3.FORWARD * metres)
		for key: int in probe._owner:
			if int(probe._owner[key]["order"]) == probe._order:
				voice = instance_from_id(key) as AudioStreamPlayer3D
		volumes.append(voice.volume_db)
		cutoffs.append(voice.attenuation_filter_cutoff_hz)
		await _frames(1)
	var falls: bool = true
	for i: int in range(1, volumes.size()):
		falls = falls and volumes[i] < volumes[i - 1] and cutoffs[i] < cutoffs[i - 1]
	_check(falls and is_equal_approx(volumes[0], level), "full level near the camera, then quieter and duller with every step away")
	_check(volumes[1] - volumes[3] >= 6.0, "from the near to the far edge of an arena a sound at least halves (%.1f dB)" % (volumes[1] - volumes[3]))
	_check(is_equal_approx(volumes[4], level - probe.far_loss), "however far away, it never loses more than far_loss")
	camera.global_position = voice.global_position
	await _frames(2)
	_check(is_equal_approx(voice.volume_db, level), "a sound still playing follows the camera moving closer")
	probe.queue_free()
	camera.queue_free()
	if is_instance_valid(before):
		before.make_current()
	await _frames(1)


func _events() -> void:
	var at := Vector3(1, 2, 3)
	_actor.global_position = at
	await _fresh()
	EventBus.publish_explosion(at, 2.0)
	_check(_log.size() == 2 and _log[0] == &"explosion" and _log[1] == &"debris", "a blast plays the boom and falling debris")
	await _fresh()
	EventBus.publish_explosion(at, 2.9)
	await _frames(1)
	var early: int = _log.count(&"explosion")
	await get_tree().create_timer(0.4).timeout
	_check(early == 2 and _log.count(&"explosion") == 3 and _log.count(&"debris") == 2,
		"a TNT-sized blast: two booms at once, a third and more debris 0.25 s later (original)")
	var tiers: Array = [[4.6, &"punch_weak"], [20.0, &"punch"], [59.9, &"punch_strong"]]
	var ok: bool = true
	for tier: Array in tiers:
		await _fresh()
		_hit(tier[0])
		for other: Array in tiers:
			ok = ok and _log.count(other[1]) == (1 if other == tier else 0)
	_check(ok, "punch hits pick weak / normal / strong by damage (< 10 %, 10–50 %, ≥ 50 %, original)")
	_check(_log.has(&"voice_hurt_heavy"), "a hit of 10 % or more adds a pain voice (the heavy one at ≥ 50 %)")
	await _fresh()
	await _crowd_checks()
	_hit(20.0)
	var normal: bool = _log.has(&"voice_hurt") and not _log.has(&"voice_hurt_heavy")
	await _fresh()
	EventBus.entity_damaged.emit(_actor, 59.9, 0.0, null, &"bomb")
	_check(normal and _log.has(&"voice_hurt_heavy") and not _log.has(&"voice_hurt"),
		"a heavy hit (≥ 50 %, any weapon) says the heavy pain voice instead of the normal one")
	await _fresh()
	EventBus.entity_damaged.emit(_actor, 40.0, 0.0, null, &"sticky_bomb")
	_check(not _log.has(&"punch") and _log.has(&"voice_hurt"), "bomb damage: no punch sound, pain voice only")
	var cases: Array = [
		[func() -> void: EventBus.publish_punch(_actor), &"swish"],
		[func() -> void: EventBus.publish_throw(_actor, _actor, Vector3.ONE), &"throw"],
		[func() -> void: EventBus.publish_jump(_actor), &"jump"],
		[func() -> void: EventBus.publish_landing(_actor, 12.0), &"land"],
		[func() -> void: EventBus.publish_frozen(_actor, 5.0), &"freeze"],
		[func() -> void: EventBus.publish_shattered(_actor), &"shatter"],
		[func() -> void: EventBus.publish_powerup_pickup(_actor, &"triple_bombs"), &"pickup"],
		[func() -> void: EventBus.publish_character_died(_actor), &"voice_death"],
		[func() -> void: EventBus.publish_entity_fell_out(_actor), &"voice_fall"],
		[func() -> void: EventBus.publish_character_spawned(_actor, 1), &"spawn"],
		[func() -> void: EventBus.publish_goal_entry(1, _actor), &"whistle"],
		[func() -> void: EventBus.publish_round_start(1), &"round_start"],
		[func() -> void: EventBus.publish_round_end([1] as Array[int]), &"horn"],
	]
	var missing: Array[String] = []
	for case: Array in cases:
		await _fresh()
		(case[0] as Callable).call()
		if not _log.has(case[1]):
			missing.append(str(case[1]))
	_check(missing.is_empty(), "punch, throw, jump, land, freeze, shatter, pickup, death, fall, spawn, goal, start and end sounds (missing: %s)" % ", ".join(missing))
	await _fresh()
	EventBus.publish_entity_fell_out(_actor)
	EventBus.publish_entity_fell_out(_actor)
	_check(_log.count(&"voice_fall") == 1, "falling out while still screaming does not start a second scream")
	await _fresh()
	EventBus.publish_landing(_actor, 2.0)
	_check(_log.is_empty(), "a soft landing (2 m/s) is silent")
	var extra: Array = [[&"health", &"heal"], [&"shield", &"shield_up"], [&"curse", &"curse"]]
	ok = true
	for pair: Array in extra:
		await _fresh()
		EventBus.publish_powerup_pickup(_actor, pair[0])
		ok = ok and _log.has(&"pickup") and _log.has(pair[1])
	_check(ok, "health, shield and curse pickups add their own sound")
	await _fresh()
	EventBus.publish_round_start(2)
	for second: int in range(12, -1, -1):
		EventBus.publish_time_remaining(float(second))
		EventBus.publish_time_remaining(float(second))
		await _frames(1)
	_check(_log.count(&"tick") == 7 and _log.count(&"tick_final") == 3, "countdown: ticks at 10–4 s, a higher tick at 3–1 s, once each")
	await _fresh()
	EventBus.publish_score(1, 0)
	await _frames(1)
	EventBus.publish_score(1, 0)
	await _frames(1)
	EventBus.publish_score(1, 1)
	_check(_log.count(&"score") == 1, "score sound only when a score goes up, not on the opening report")


## From the EventBus call to play() in the same frame (PLAN §10: ≤ 1 frame).
func _latency() -> void:
	await _fresh()
	var frame: int = Engine.get_process_frames()
	var before: int = Time.get_ticks_usec()
	_hit(59.9)
	var delay: int = _stamps[0] - before if not _stamps.is_empty() else 999999
	var playing: bool = false
	for child: Node in _audio.get_children():
		if child is AudioStreamPlayer3D and (child as AudioStreamPlayer3D).playing:
			playing = true
	_check(playing and Engine.get_process_frames() == frame and delay < 16667,
		"hit → sound started in the same frame (%d µs, budget 16 667 µs)" % delay)
	print("T-604 HIT_TO_SOUND_USEC %d" % delay)


func _pitch_and_levels() -> void:
	var low: float = 9.0
	var high: float = 0.0
	for i: int in 60:
		await _fresh()
		_audio.play(&"punch", Vector3.ZERO)
		for child: Node in _audio.get_children():
			var voice := child as AudioStreamPlayer3D
			if voice != null and voice.playing:
				low = minf(low, voice.pitch_scale)
				high = maxf(high, voice.pitch_scale)
	_check(low >= 0.95 and high <= 1.05 and high - low > 0.05, "random pitch stays in 0.95–1.05× (%.3f–%.3f)" % [low, high])
	await _fresh()
	_audio.play(&"tick")
	var cue_pitch: float = -1.0
	for child: Node in _audio.get_children():
		if child is AudioStreamPlayer and (child as AudioStreamPlayer).playing:
			cue_pitch = (child as AudioStreamPlayer).pitch_scale
	_check(is_equal_approx(cue_pitch, 1.0), "countdown and match cues keep pitch 1.0")
	_check(is_equal_approx(_audio.level_db(&"punch"), _audio.level_db(&"explosion"))
		and is_equal_approx(_audio.level_db(&"punch_weak"), _audio.level_db(&"punch_strong"))
		and is_equal_approx(_audio.level_db(&"freeze"), 0.0) and absf(_audio.level_db(&"warn") - linear_to_db(0.5)) < 0.01,
		"levels follow the original play() volumes: punches = blast, ≥ 1 capped at 0 dB, warn 0.5 = %.1f dB" % _audio.level_db(&"warn"))
	print("T-604 LEVELS_DB punch_weak=%.1f punch=%.1f punch_strong=%.1f explosion=%.1f" % [
		_audio.level_db(&"punch_weak"), _audio.level_db(&"punch"), _audio.level_db(&"punch_strong"), _audio.level_db(&"explosion")])


func _limits() -> void:
	await _fresh()
	for i: int in 100:
		EventBus.publish_explosion(Vector3(i % 10, 0, 0), 2.0)
	_check(_log.count(&"explosion") == 2 and _audio.plays_this_frame() <= _audio.max_per_frame,
		"100 blasts in one frame: 2 booms (per-sound limit), %d plays this frame" % _audio.plays_this_frame())
	await _fresh()
	var ids: Array[StringName] = [&"land", &"jump", &"swish", &"throw", &"spawn", &"impact", &"sticky", &"powerdown", &"voice_grunt", &"voice_hurt",
		&"land", &"jump", &"swish", &"throw", &"spawn"]
	for id: StringName in ids:
		_audio.play(id, Vector3(1, 0, 0))
	var capped: int = _audio.plays_this_frame()
	var cue: bool = _audio.play(&"tick")
	_check(capped == _audio.max_per_frame and cue and _audio.plays_this_frame() == _audio.max_per_frame,
		"frame cap %d holds; a countdown tick bumps a lower-priority sound" % _audio.max_per_frame)
	await _fresh()
	var ok: bool = true
	for frame: int in 8:
		for i: int in 6:
			_audio.play(&"punch", Vector3(i, 0, 0))
			_audio.play(&"swish", Vector3(i, 0, 0))
		ok = ok and _audio.voices_playing() <= 32
		await _frames(1)
	_check(ok, "a full pool reuses old voices: never more than 24 + 8 playing")


func _extremes() -> void:
	await _fresh()
	var ok: bool = not _audio.play(&"nope") and not _audio.play(&"", Vector3.ZERO)
	for scale: float in [0.0, -1.0, NAN, INF]:
		ok = ok and not _audio.play(&"punch", Vector3.ZERO, scale)
	ok = ok and _audio.play(&"punch", Vector3(NAN, 0, 0)) and _audio.play(&"swish", Vector3(INF, 0, 0))
	ok = ok and not _audio.play_later(&"punch", NAN) and not _audio.play_later(&"punch", -1.0) and not _audio.play_later(&"nope", 0.1)
	_check(ok, "unknown ids and volume scale 0 / −1 / NaN / INF refused; non-finite positions play as flat cues")
	await _fresh()
	EventBus.entity_damaged.emit(_actor, NAN, 0.0, null, &"punch")
	EventBus.entity_damaged.emit(_actor, -5.0, 0.0, null, &"punch")
	EventBus.character_landed.emit(_actor, NAN)
	EventBus.time_remaining_changed.emit(NAN)
	EventBus.score_changed.emit(-1, -50)
	_check(_log.is_empty(), "NaN / negative damage, NaN landing and NaN time stay silent")
	var gone := Node3D.new()
	add_child(gone)
	EventBus.publish_punch(gone)
	gone.queue_free()
	EventBus.character_died.emit(gone, null)
	await _frames(1)
	_check(_audio.voices_playing() >= 1, "a character freed in the event frame: sounds still start, no errors")
	_audio.enabled = false
	await _fresh()
	EventBus.publish_explosion(Vector3.ZERO, 2.0)
	_check(_log.is_empty() and not _audio.play(&"tick"), "audio off: nothing plays")
	_audio.enabled = true
	var bad := AudioManager.new()
	var count: int = bad.load_table("res://assets/audio/sfx/CREDITS.md")
	bad.free()
	_check(count == 0, "a table that is not JSON loads 0 sounds, no crash")
	AudioServer.playback_speed_scale = 0.4
	await _fresh()
	var epic: bool = _audio.play(&"explosion", Vector3.ZERO)
	AudioServer.playback_speed_scale = 1.0
	_check(epic, "plays under the Epic global speed 0.4×")


func _rapid() -> void:
	await _fresh()
	var ok: bool = true
	for i: int in 30:
		EventBus.publish_punch(_actor)
		EventBus.entity_damaged.emit(_actor, 30.0, 0.0, _actor, &"punch")
		EventBus.publish_explosion(_actor.global_position, 2.0)
		await _seconds(0.05)
		ok = ok and _audio.voices_playing() <= 32 and _audio.plays_this_frame() <= _audio.max_per_frame
	_check(ok and _log.count(&"punch") == 30 and _log.count(&"swish") >= 1,
		"30 punches, hits and blasts at 0.05 s: every hit sound plays (swishes yield to them when full), limits hold")


func _cycles() -> void:
	await _fresh()
	await _frames(2)
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var listeners: int = EventBus.explosion_occurred.get_connections().size()
	for i: int in 50:
		var audio := _new_audio()
		EventBus.publish_explosion(Vector3(i % 4, 0, 0), 2.9)
		audio.queue_free()
		await _frames(1)
	await _frames(20)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - before
	var growth: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - nodes
	_check(orphans == 0 and growth == 0 and EventBus.explosion_occurred.get_connections().size() == listeners,
		"50 manager create/free cycles (with queued TNT echoes): orphan growth %d, node growth %d, listeners back" % [orphans, growth])


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().process_frame


func _seconds(seconds: float) -> void:
	await _frames(maxi(1, roundi(seconds / STEP)))


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if ok:
		print("T-604 PASS: %s" % label)
	else:
		_failures += 1
		print("T-604 FAIL: %s" % label)


## Many punches in a row get quieter instead of rattling; after a pause a punch is at full level again.
func _crowd_checks() -> void:
	await _physics_wait(1.0)
	_log.clear()
	for damage: float in [20.0, 59.9, 20.0]:
		EventBus.entity_damaged.emit(_actor, damage, 0.0, null, &"punch")
	await _physics_wait(0.2)
	_check(_log.count(&"punch_strong") == 1 and not _log.has(&"punch"), "one punch through three people is one sound, the strongest")
	await _physics_wait(3.0)
	var levels: Array[float] = []
	for i: int in 6:
		_hit(20.0)
		levels.append(_punch_level())
		await _physics_wait(0.1)
	await _physics_wait(3.0)
	_hit(20.0)
	var rested: float = _punch_level()
	var falls: bool = levels[1] < levels[0] - 1.0 and levels[5] < levels[1] and levels[5] >= levels[0] - _audio.punch_crowd_max - 0.01
	_check(falls and absf(rested - levels[0]) < 0.5,
		"punches in a row get quieter, one after a pause is at full level (%.1f, %.1f … %.1f, then %.1f dB)" % [levels[0], levels[1], levels[5], rested])
	_log.clear()


## A punch hit, with its sound started now instead of at the end of the step.
func _hit(damage: float) -> void:
	EventBus.entity_damaged.emit(_actor, damage, 0.0, null, &"punch")
	_audio._play_punch()


func _punch_level() -> float:
	for entry: Dictionary in _audio._frame_plays:
		if entry["id"] == &"punch":
			return entry["level"]
	return -INF


func _physics_wait(seconds: float) -> void:
	for i: int in int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
