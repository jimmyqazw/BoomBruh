extends Node3D
## T-699 M6 M-GATE: the five M6 systems (GroupCamera, JuiceDirector, VfxPool, AudioManager,
## MusicManager) live together on a real arena.
## - Full load: 100 real bombs in one frame, in Epic slow motion with a finisher, plus a hit storm.
##   Budgets: particles <= 400, sounds per frame <= max_per_frame, voices <= pool.
## - R3 extremes through EventBus: blast radius 0 / -500 / 999999 / NaN / INF, zero-distance blasts,
##   damage 0 / -500 / 999999 / NaN, null and freed targets, steps of delta 0.5, a target freed in
##   the frame it is hit.
## - Five rounds of a real deathmatch (REVIEW_POLICY 10): music, Epic and time scale come back each
##   round; live arena nodes and the systems' pools stay flat.
## - Decoupling (REVIEW_POLICY 11): a WeaponResource and a sound id made at run time go through
##   camera, juice, effects and sound with no core script change.
## - 50 create/free cycles of the whole stack: no orphans, no node growth, no EventBus listeners left.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m6_gate.tscn
## (also run windowed with --always-on-top: there the sounds really play)

const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const BOTS: Array[String] = ["res://config/bots/tier1_brawler.tres", "res://config/bots/tier1_bomber.tres",
	"res://config/bots/tier2_impact.tres", "res://config/bots/tier1_charger.tres"]
const MEMORY_DRIFT_BYTES: float = 4.0 * 1_048_576.0
## The T-604 ids on stand-in files: the synthesized sounds were removed (PO 2026-12-22).
const SFX_TABLE: String = "res://tests/fixtures/sfx_stand_in.json"
const MUSIC_STAND_IN: String = "res://tests/fixtures/audio/"

var _checks: int = 0
var _failures: int = 0
var _registry: ArenaRegistry
var _camera: GroupCamera
var _juice: JuiceDirector
var _vfx: VfxPool
var _audio: AudioManager
var _music: MusicManager
var _peak_particles: int = 0
var _peak_plays: int = 0
var _peak_voices: int = 0
var _voice_pool: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_registry = ArenaRegistry.new()
	add_child(_registry)
	_registry.switch_arena(&"shroom")
	await _frames(3)
	_build_stack()
	await _frames(2)
	_check(_camera.arena == _registry.arena, "the camera finds the arena by itself (auto_arena)")
	await _full_load()
	await _extremes()
	await _five_rounds()
	await _decoupling()
	await _fall_scream()
	await _cycles()
	print("T-699 M6_GATE %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _build_stack() -> void:
	_camera = GroupCamera.new()
	add_child(_camera)
	_camera.current = true
	_juice = JuiceDirector.new()
	_juice.camera = _camera
	add_child(_juice)
	_vfx = VfxPool.new()
	add_child(_vfx)
	_audio = AudioManager.new()
	_audio.rng_seed = 7
	_audio.table_path = SFX_TABLE
	add_child(_audio)
	_music = MusicManager.new()
	_music.bgm_dir = MUSIC_STAND_IN + "bgm/"
	_music.voice_dir = MUSIC_STAND_IN + "voice/"
	add_child(_music)
	_voice_pool = _audio.get_child_count()


func _process(_delta: float) -> void:
	if not is_instance_valid(_vfx) or not is_instance_valid(_audio):
		return
	_peak_particles = maxi(_peak_particles, _vfx.active_particles())
	_peak_plays = maxi(_peak_plays, _audio.plays_this_frame())
	_peak_voices = maxi(_peak_voices, _audio.voices_playing())


# ------------------------------------------------------------------ full load
func _full_load() -> void:
	_peak_particles = 0
	_peak_plays = 0
	_peak_voices = 0
	var dropped_before: int = _audio.dropped()
	_juice.set_epic(true)
	var finisher_in_epic: bool = _juice.start_finisher()
	var bombs: Array[BombBase] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for i: int in 100:
		var bomb := BOMB.instantiate() as BombBase
		bomb.position = Vector3(rng.randf_range(-6.0, 6.0), 2.5, rng.randf_range(-4.0, 4.0))
		_registry.arena.add_child(bomb)
		bombs.append(bomb)
	await _frames(1)
	var requested: int = 0
	for bomb: BombBase in bombs:
		requested += int(bomb.request_explosion())
	var dummies: Array[Node3D] = []
	for i: int in 40:
		var dummy := _dummy(Vector3(rng.randf_range(-6.0, 6.0), 2.3, rng.randf_range(-4.0, 4.0)))
		dummies.append(dummy)
		EventBus.entity_damaged.emit(dummy, 60.0, 30.0, null, &"punch")
	var epic_ok: bool = is_equal_approx(AudioServer.playback_speed_scale, 0.4)
	await _frames(150)
	_check(requested == 100, "100 real bombs go off in one frame with every M6 system live (%d)" % requested)
	_check(epic_ok and not finisher_in_epic and is_equal_approx(Engine.time_scale, 0.32),
		"Epic under full load: time scale %.2f, sound 0.4×, no finisher on top" % Engine.time_scale)
	_check(_peak_particles <= _vfx.max_particles and _peak_particles > 0,
		"particles stay in budget under 100 blasts (peak %d / %d)" % [_peak_particles, _vfx.max_particles])
	_check(_peak_plays <= _audio.max_per_frame and _peak_voices <= _voice_pool,
		"sounds per frame %d <= %d, voices %d <= pool %d (dropped %d)" % [_peak_plays, _audio.max_per_frame,
			_peak_voices, _voice_pool, _audio.dropped() - dropped_before])
	_check(_stack_finite() and _arena_finite(), "camera, shake and every body stay finite")
	_juice.set_epic(false)
	var finisher: bool = _juice.start_finisher()
	var finisher_scale: float = Engine.time_scale
	_juice.skip_finisher()
	await _frames(2)
	_check(finisher and is_equal_approx(finisher_scale, 0.45) and is_equal_approx(Engine.time_scale, 1.0)
		and is_equal_approx(AudioServer.playback_speed_scale, 1.0),
		"Epic off, a finisher at 0.45 skipped: time scale and sound speed back to 1")
	for dummy: Node3D in dummies:
		dummy.queue_free()
	await _settle()


# ------------------------------------------------------------------ R3 extremes
func _extremes() -> void:
	var focus: Vector3 = _camera.goal_focus()
	for radius: float in [0.0, -500.0, 999999.0, NAN, INF, 2.0]:
		EventBus.publish_explosion(focus, radius)
		await _frames(1)
	for at: Vector3 in [Vector3(NAN, 0, 0), Vector3.INF, _camera.global_position]:
		EventBus.publish_explosion(at, 2.0)  # the last one goes off at the camera itself (zero distance)
		await _frames(1)
	_check(_stack_finite(), "blast radius 0 / -500 / 999999 / NaN / INF and NaN, INF, zero-distance spots: finite")
	var dummy := _dummy(focus)
	for damage: float in [0.0, -500.0, 999999.0, NAN, INF]:
		EventBus.entity_damaged.emit(dummy, damage, damage, null, &"punch")
		await _frames(1)
	EventBus.entity_damaged.emit(null, 50.0, 10.0, null, &"punch")
	_check(_stack_finite() and _juice.frozen_count() <= 1, "damage 0 / -500 / 999999 / NaN / INF and a null target: finite")
	# A target freed in the very frame it is hit (hitstop, flash and sound all hold it).
	var doomed := _dummy(focus)
	EventBus.entity_damaged.emit(doomed, 80.0, 30.0, null, &"punch")
	_vfx.attach_trail(doomed, 0.2)
	doomed.free()
	var spike_ok: bool = true
	for i: int in 3:
		_juice.advance(0.5)
		_vfx.advance(0.5)
		_camera.step(0.5)
		_music.advance(0.5)
		spike_ok = spike_ok and _stack_finite()
	await _frames(5)
	_check(spike_ok and _stack_finite() and _juice.frozen_count() == 0,
		"a target freed the frame it is hit, then delta 0.5 lag spikes: no stale reference, finite")
	var spam_ok: bool = true
	for i: int in 60:
		_juice.set_epic(i % 2 == 0)
		_juice.start_finisher()
		_music.announce(&"go")
		_audio.play(&"punch", focus)
		await _frames(1)
		spam_ok = spam_ok and _stack_finite()
	_juice.set_epic(false)
	_juice.skip_finisher()
	_music.stop()
	await _frames(2)
	_check(spam_ok and is_equal_approx(Engine.time_scale, 1.0), "60 frames of Epic/finisher/announcer/sound spam: finite, time scale restored")
	dummy.queue_free()
	await _settle()


# ------------------------------------------------------------------ five rounds
func _five_rounds() -> void:
	var rule: GameModeRule = (load("res://config/modes/deathmatch.tres") as GameModeRule).duplicate(true) as GameModeRule
	rule.options[&"kills_per_player"] = 2
	rule.time_limit_seconds = 60.0
	rule.results_seconds = 1.0
	var director: MatchDirector = MatchDirector.new()
	director.rule = rule
	director.arena = _registry.arena
	director.spawn_registry = _registry
	_registry.arena.add_child(director)
	director.add_player(1)
	for path: String in BOTS:
		director.add_bot(load(path) as BotProfile)
	director.add_bot(load(BOTS[0]) as BotProfile)
	var ends: Array = []
	var counts: Array[int] = []
	var memory: Array[float] = []
	var tracks: Array[StringName] = []
	var stack_nodes: Array[int] = []
	var finishers: Array[bool] = []
	var on_end: Callable = func(_w: Array[int]) -> void:
		ends.append(1)
		finishers.append(_juice.finisher_active())  # JuiceDirector starts it on round_ended
	var on_start: Callable = func(_n: int) -> void:
		counts.append(_live_nodes(_registry.arena))
		memory.append(float(OS.get_static_memory_usage()))
		stack_nodes.append(_stack_nodes())
	EventBus.round_ended.connect(on_end)
	EventBus.round_started.connect(on_start)
	_music.track_changed.connect(func(t: StringName) -> void: tracks.append(t))
	var restored: Array[bool] = []
	var on_started_late: Callable = func(_n: int) -> void:
		restored.append(is_equal_approx(Engine.time_scale, 1.0) and is_equal_approx(AudioServer.playback_speed_scale, 1.0))
	EventBus.round_started.connect(on_started_late, CONNECT_DEFERRED)
	director.start()
	await _until(func() -> bool: return ends.size() >= 5, 60 * 70 * 5)
	EventBus.round_ended.disconnect(on_end)
	EventBus.round_started.disconnect(on_start)
	EventBus.round_started.disconnect(on_started_late)
	print("T-699 FIVE_ROUNDS arena nodes %s, M6 stack nodes %s, music %s" % [str(counts), str(stack_nodes), str(tracks)])
	_check(ends.size() >= 5, "five rounds start, fight and end in a row (%d)" % ends.size())
	_check(counts.size() >= 5 and counts.max() == counts.min(), "live arena nodes identical at every round start %s" % str(counts))
	_check(stack_nodes.size() >= 5 and stack_nodes.max() == stack_nodes.min(), "M6 stack node count flat at every round start %s" % str(stack_nodes))
	var drift: float = memory.back() - memory[1] if memory.size() >= 5 else INF
	_check(drift <= MEMORY_DRIFT_BYTES, "static memory drift rounds 2→5: %.2f MB (<= 4 MB)" % (drift / 1_048_576.0))
	_check(tracks.count(&"battle") >= 5 and tracks.count(&"results") >= 5, "each round plays the battle track, each end the results track")
	_check(finishers.size() >= 5 and not finishers.has(false) and restored.size() >= 5 and not restored.has(false),
		"every round ends in the finisher %s and the next starts at time scale 1 %s" % [str(finishers), str(restored)])
	director.stop()
	director.queue_free()
	_juice.set_epic(false)
	await _settle()
	_check(_actors() == 0 and _stack_finite(), "no actors after the match, stack finite")


# ------------------------------------------------------------------ decoupling
func _decoupling() -> void:
	var weapon := WeaponResource.new()
	weapon.weapon_id = &"gate_custom"
	weapon.explosion_radius = 3.0
	weapon.fuse_seconds = 10.0
	var bomb := BOMB.instantiate() as BombBase
	bomb.weapon = weapon
	bomb.position = _camera.goal_focus() + Vector3(0, 0.5, 0)
	_registry.arena.add_child(bomb)
	await _frames(1)
	var heard: Array[StringName] = []
	var on_played: Callable = func(id: StringName, _usec: int) -> void: heard.append(id)
	_audio.played.connect(on_played)
	_juice.reset()
	var blasts_before: int = _vfx.active_count(VfxPool.Kind.EXPLOSION)
	bomb.request_explosion()
	await _frames(2)
	_check(_juice.shake_amount() > 0.0 and _vfx.active_count(VfxPool.Kind.EXPLOSION) > blasts_before and heard.has(&"explosion"),
		"a WeaponResource made at run time shakes, flashes and sounds with no core change")
	_audio.played.disconnect(on_played)
	var path: String = "user://t699_sfx_table.json"
	var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SFX_TABLE))
	(table["sounds"] as Dictionary)["gate_custom_blip"] = {"files": ["voice_fall_cartoon"], "volume": 0.5, "priority": 3,
		"per_frame": 1, "positional": false, "source": "T-699 runtime test"}
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(table))
	file.close()
	var count: int = _audio.load_table(path)
	var played: bool = _audio.play(&"gate_custom_blip")
	_check(count > 0 and _audio.has_sound(&"gate_custom_blip") and played and _audio.has_sound(&"explosion"),
		"a sound id added in data only plays with no code change (%d ids)" % count)
	_audio.load_table(SFX_TABLE)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await _settle()


# ------------------------------------------------------------------ cycles
func _cycles() -> void:
	_camera.queue_free()
	_juice.queue_free()
	_vfx.queue_free()
	_audio.queue_free()
	_music.queue_free()
	await _frames(3)
	var listeners: int = EventBus.explosion_occurred.get_connections().size()
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for i: int in 50:
		_build_stack()
		EventBus.publish_explosion(Vector3(0, 2, 0), 2.0)
		await _frames(1)
		_camera.queue_free()
		_juice.queue_free()
		_vfx.queue_free()
		_audio.queue_free()
		_music.queue_free()
		await _frames(1)
	await _frames(3)
	var orphan_growth: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - orphans
	var node_growth: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - nodes
	_check(orphan_growth == 0 and node_growth == 0,
		"50 create/free cycles of the whole M6 stack: orphan growth %d, node growth %d" % [orphan_growth, node_growth])
	_check(EventBus.explosion_occurred.get_connections().size() == listeners
		and is_equal_approx(Engine.time_scale, 1.0) and is_equal_approx(AudioServer.playback_speed_scale, 1.0),
		"freed stacks leave no EventBus listeners and normal time and sound speed")


## PO 2026-12-23: the fall scream is for really going off the map only, and recedes as it falls.
func _fall_scream() -> void:
	var falls: Array[int] = [0]
	var on_played := func(id: StringName, _usec: int) -> void:
		if id == &"voice_fall":
			falls[0] += 1
	_audio.played.connect(on_played)
	var spawn: Vector3 = (_registry.arena.get_node("SpawnPoints/Player1") as Node3D).global_position
	var land := _spaz(spawn)
	await _frames(90)
	falls[0] = 0
	for part: RigidBody3D in land.parts:
		part.linear_velocity = Vector3(13.0, 6.0, 0.0)
	await _frames(40)
	var flung: int = falls[0]
	land.dead = true
	for part: RigidBody3D in land.parts:
		part.linear_velocity = Vector3(-12.0, 8.0, 0.0)
	await _frames(60)
	_check(flung == 0 and falls[0] == 0, "flung or killed over solid ground: no fall scream (%d, %d)" % [flung, falls[0]])
	# Out of the way: flung far enough, it may still go over the edge later and scream for real.
	land.queue_free()
	await _frames(2)
	falls[0] = 0
	var bounds: Vector2 = _registry.arena.get_meta(&"bounds_size")
	var edge := _spaz(Vector3(bounds.x * 0.5 + 4.0, spawn.y + 2.0, 0.0))
	# A near miss: thrown up over the void, it is silent while still near where it was.
	for part: RigidBody3D in edge.parts:
		part.linear_velocity = Vector3(0.0, 7.0, 0.0)
	await _frames(40)
	_check(falls[0] == 0, "over the void but not yet %.1f m below where it was: no scream (a near miss)" % _audio.fall_margin)
	for i: int in 120:
		if falls[0] > 0:
			break
		await _frames(1)
	await _frames(12)
	var state: Dictionary = _audio._screamers.get(edge.get_instance_id(), {})
	var voice := state.get("voice") as AudioStreamPlayer3D
	var sunk: bool = voice != null and voice.global_position.y < edge.head().global_position.y - 0.3
	var faded: bool = voice != null and voice.volume_db + _audio.distance_loss(voice.global_position) < _audio.level_db(&"voice_fall") - 0.3
	_check(falls[0] == 1 and _audio.is_screaming(edge) and sunk and faded,
		"falling off the edge screams once, the voice sinks below the head and fades with distance")
	_audio.played.disconnect(on_played)
	edge.queue_free()
	await _frames(2)


func _spaz(at: Vector3) -> SpazBody:
	var body := (load("res://scenes/characters/spaz_body.tscn") as PackedScene).instantiate() as SpazBody
	_registry.arena.add_child(body)
	body.global_position = at
	EventBus.publish_character_spawned(body, 1)
	return body


# ------------------------------------------------------------------ helpers
func _dummy(at: Vector3) -> Node3D:
	var dummy := Node3D.new()
	var visuals := Node3D.new()
	visuals.name = "Visuals"
	var mesh := MeshInstance3D.new()
	mesh.mesh = CapsuleMesh.new()
	visuals.add_child(mesh)
	dummy.add_child(visuals)
	_registry.arena.add_child(dummy)
	dummy.global_position = at
	return dummy


func _stack_finite() -> bool:
	return _camera.global_position.is_finite() and is_finite(_camera.h_offset) and is_finite(_camera.v_offset) \
		and is_finite(_camera.fov) and is_finite(_juice.shake_amount()) and is_finite(Engine.time_scale) \
		and Engine.time_scale > 0.0 and _vfx.active_particles() >= 0


func _arena_finite() -> bool:
	for node: Node in _registry.arena.find_children("*", "PhysicsBody3D", true, false):
		var body: Node3D = node as Node3D
		if not body.global_position.is_finite():
			return false
		if body is RigidBody3D and not (body as RigidBody3D).linear_velocity.is_finite():
			return false
		if body is SpazBody and not (body as SpazBody).velocity.is_finite():
			return false
	return true


func _stack_nodes() -> int:
	return _live_nodes(_camera) + _live_nodes(_juice) + _live_nodes(_vfx) + _live_nodes(_audio) + _live_nodes(_music)


## Nodes under `root` that are not queued for deletion (queued subtrees are skipped whole).
func _live_nodes(root: Node) -> int:
	if not is_instance_valid(root) or root.is_queued_for_deletion():
		return 0
	var total: int = 1
	for child: Node in root.get_children():
		total += _live_nodes(child)
	return total


func _actors() -> int:
	var count: int = 0
	for node: Node in _registry.arena.find_children("*", "SpazBody", true, false):
		if not node.is_queued_for_deletion():
			count += 1
	return count


## Lets every effect, hitstop and pooled sound run out.
func _settle() -> void:
	await _frames(150)


func _until(condition: Callable, max_frames: int) -> void:
	for i: int in max_frames:
		if condition.call():
			return
		await get_tree().physics_frame


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("T-699 %s: %s" % ["PASS" if ok else "FAIL", label])
