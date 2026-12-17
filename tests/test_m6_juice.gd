extends Node3D
## T-602 R3: hitstop, distance-scaled shake, Epic and finisher slow motion, time-scale restore.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_m6_juice.tscn

const SHROOM: PackedScene = preload("res://scenes/arenas/arena_shroom.tscn")
const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const STEP: float = 1.0 / 60.0

var _checks: int = 0
var _failures: int = 0
var _arena: Node3D
var _camera: GroupCamera
var _juice: JuiceDirector
var _feel: FeelConfig = preload("res://config/feel_config.tres")


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_arena = SHROOM.instantiate() as Node3D
	add_child(_arena)
	_camera = GroupCamera.new()
	_camera.arena = _arena
	_camera.track_spawns = false
	add_child(_camera)
	_camera.current = true
	_juice = _new_juice()
	await _frames(2)
	_shake()
	await _hitstop()
	await _hit_and_free()
	_slow_motion()
	await _scene_switch()
	await _extremes()
	await _rapid()
	_load()
	await _cycles()
	_check(is_equal_approx(Engine.time_scale, 1.0) and is_equal_approx(AudioServer.playback_speed_scale, 1.0),
		"end of run: time_scale and audio speed are 1.0")
	print("T-602 JUICE %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _new_juice(parent: Node = self) -> JuiceDirector:
	var juice := JuiceDirector.new()
	juice.camera = _camera
	juice.shake_seed = 7
	parent.add_child(juice)
	return juice


func _settle() -> void:
	for i: int in 120:
		_juice.advance(STEP)


func _shake() -> void:
	_juice.reset()
	var focus: Vector3 = _camera.goal_focus()
	var unit: float = _juice.shake_unit
	EventBus.publish_explosion(focus, 2.0)
	_juice.advance(STEP)
	var at_focus: float = _juice.shake_amount()
	_check(is_equal_approx(at_focus, unit), "a normal blast at the focus shakes %.3f m (intensity 1)" % at_focus)
	_check(Vector2(_camera.h_offset, _camera.v_offset).length() > 0.0, "the shake moves the camera offsets")
	_settle()
	_check(_juice.shake_amount() == 0.0 and _camera.h_offset == 0.0 and _camera.v_offset == 0.0,
		"the shake dies out and leaves the offsets at exactly 0")
	EventBus.publish_explosion(focus + Vector3(_juice.shake_range * 0.5, 0, 0), 2.0)
	_juice.advance(STEP)
	_check(is_equal_approx(_juice.shake_amount(), unit * 0.25), "half the range away: (1 − d/R)² = 0.25 of it")
	_settle()
	EventBus.publish_explosion(focus + Vector3(_juice.shake_range + 1.0, 0, 0), 2.0)
	_juice.advance(STEP)
	_check(_juice.shake_amount() == 0.0, "beyond the range: no shake")
	EventBus.publish_explosion(focus, 2.9)
	_juice.advance(STEP)
	_check(is_equal_approx(_juice.shake_amount(), minf(unit * 5.0, _feel.camera_shake_max)),
		"a TNT-sized blast (2.9 m) shakes 5×, capped at camera_shake_max")
	_settle()
	for i: int in 100:
		EventBus.publish_explosion(focus + Vector3(randf_range(-3, 3), 0, randf_range(-3, 3)), 2.0)
	_juice.advance(STEP)
	_check(is_equal_approx(_juice.shake_amount(), _feel.camera_shake_max), "100 blasts in one frame merge and cap at %.2f m" % _feel.camera_shake_max)
	_settle()
	_juice.shake_strength = 0.0
	EventBus.publish_explosion(focus, 2.9)
	_juice.advance(STEP)
	_check(_juice.shake_amount() == 0.0 and _camera.h_offset == 0.0, "shake strength 0 turns shake off")
	_juice.shake_strength = 1.0


func _player(at: Vector3) -> CharacterBody3D:
	var player := PLAYER.instantiate() as CharacterBody3D
	_arena.add_child(player)
	player.global_position = at
	return player


func _hitstop() -> void:
	_juice.reset()
	var victim := _player(Vector3(-1, 2.4, 0))
	var attacker := _player(Vector3(1, 2.4, 0))
	await _frames(4)
	_check(is_equal_approx(_juice.hitstop_seconds(4.6), _feel.hitstop_duration * 0.5)
		and is_equal_approx(_juice.hitstop_seconds(59.9), _feel.hitstop_duration),
		"standing punch (4.6) gets the light %.1f ms, a running punch (59.9) the heavy %.1f ms" % [_feel.hitstop_duration * 500.0, _feel.hitstop_duration * 1000.0])
	var visuals := victim.get_node("Visuals") as Node3D
	var local: Transform3D = visuals.transform
	EventBus.entity_damaged.emit(victim, 59.9, 0.0, attacker, &"punch")
	_check(_juice.hitstop_left(victim) > 0.0 and _juice.hitstop_left(attacker) > 0.0, "a hit holds both the victim and the attacker")
	var held: Vector3 = visuals.global_position
	var start: Vector3 = victim.global_position
	victim.global_position += Vector3(0.0, 0.0, 0.3)
	await _frames(1)
	_check(visuals.global_position.is_equal_approx(held) and not victim.global_position.is_equal_approx(start),
		"during hitstop the body moves on, its Visuals stay put")
	_check(is_equal_approx(Engine.time_scale, 1.0), "hitstop does not touch Engine.time_scale (physics and input on time)")
	EventBus.entity_damaged.emit(victim, 59.9, 0.0, attacker, &"punch")
	EventBus.publish_explosion(_camera.goal_focus(), 2.0)
	_juice.advance(0.0)
	var shaken: float = _juice.shake_amount()
	_juice.advance(0.02)
	_check(is_equal_approx(_juice.shake_amount(), shaken), "shake recovery waits while a hitstop runs")
	_juice.advance(0.02)
	_check(_juice.frozen_count() == 0 and visuals.transform.is_equal_approx(local) and not visuals.top_level,
		"after %.0f ms the Visuals snap back to the body" % (_feel.hitstop_duration * 1000.0))
	_juice.hitstop_enabled = false
	EventBus.entity_damaged.emit(victim, 59.9, 0.0, attacker, &"punch")
	_check(_juice.frozen_count() == 0, "hitstop can be switched off (D class, not in the original)")
	_juice.hitstop_enabled = true
	victim.queue_free()
	attacker.queue_free()
	await _frames(2)


## Hit and free in the same frame, also mid-hitstop.
func _hit_and_free() -> void:
	_juice.reset()
	var ok: bool = true
	for i: int in 10:
		var victim := _player(Vector3(i - 5, 2.4, 2))
		await _frames(1)
		EventBus.entity_damaged.emit(victim, 80.0, 0.0, null, &"bomb")
		victim.queue_free()
		_juice.advance(STEP)
	var late := _player(Vector3(0, 2.4, -2))
	await _frames(1)
	EventBus.entity_damaged.emit(late, 80.0, 0.0, null, &"bomb")
	late.free()
	_juice.advance(STEP)
	_juice.advance(STEP)
	await _frames(2)
	ok = ok and _juice.frozen_count() == 0
	_check(ok, "targets freed in the hit frame or mid-hitstop: no stale entries, no errors")


func _slow_motion() -> void:
	_juice.reset()
	_juice.set_epic(true)
	_check(is_equal_approx(Engine.time_scale, 0.32) and is_equal_approx(AudioServer.playback_speed_scale, 0.4),
		"Epic: whole match at 0.32× with audio at 0.4×")
	EventBus.publish_round_end([1] as Array[int])
	_check(not _juice.finisher_active() and is_equal_approx(Engine.time_scale, 0.32), "no finisher on top of Epic")
	_juice.set_epic(false)
	_check(is_equal_approx(Engine.time_scale, 1.0) and is_equal_approx(AudioServer.playback_speed_scale, 1.0), "Epic off: 1.0")
	EventBus.publish_round_end([1] as Array[int])
	_check(_juice.finisher_active() and is_equal_approx(Engine.time_scale, 0.45), "round end: finisher at 0.45×")
	var frames: int = 0
	while _juice.finisher_active() and frames < 100:
		_juice.advance(STEP)
		frames += 1
	_check(is_equal_approx(Engine.time_scale, 1.0) and frames >= 20 and frames <= 22,
		"finisher lasts 0.35 s of real time (%d frames), then 1.0" % frames)
	_juice.start_finisher()
	_juice.skip_finisher()
	_check(is_equal_approx(Engine.time_scale, 1.0), "skipping the finisher restores 1.0 at once")
	_juice.start_finisher()
	EventBus.publish_round_start(2)
	_check(is_equal_approx(Engine.time_scale, 1.0) and not _juice.finisher_active(), "the next round start cancels the finisher")
	_juice.start_finisher()
	_juice._process(STEP * 0.45)
	_check(_juice.finisher_active() and is_equal_approx(Engine.time_scale, 0.45), "the finisher clock runs on real time")
	_juice.reset()


## Leaving the tree (scene change, arena switch) forces 1.0 back.
func _scene_switch() -> void:
	var holder := Node3D.new()
	add_child(holder)
	var juice := _new_juice(holder)
	juice.set_epic(true)
	holder.queue_free()
	await _frames(1)
	_check(is_equal_approx(Engine.time_scale, 1.0) and is_equal_approx(AudioServer.playback_speed_scale, 1.0),
		"freeing the scene in Epic restores time_scale 1.0 and audio 1.0")
	var registry := ArenaRegistry.new()
	add_child(registry)
	registry.switch_arena(&"shroom")
	await _frames(2)
	var inner := _new_juice(registry.arena)
	inner.start_finisher()
	registry.switch_arena(&"bridgit")
	await _frames(2)
	_check(is_equal_approx(Engine.time_scale, 1.0) and not is_instance_valid(inner),
		"switching arenas mid-finisher restores 1.0")
	registry.queue_free()
	var box := Node3D.new()
	add_child(box)
	var other := _new_juice(box)
	other.start_finisher()
	remove_child(box)
	var out: bool = is_equal_approx(Engine.time_scale, 1.0)
	add_child(box)
	EventBus.publish_round_end([1] as Array[int])
	_check(out and other.finisher_active(), "taking the scene out of the tree restores 1.0; back in, it listens again")
	box.queue_free()
	await _frames(1)
	_check(is_equal_approx(Engine.time_scale, 1.0), "and freeing it restores 1.0")


func _extremes() -> void:
	_juice.reset()
	var ok: bool = not _juice.hitstop(null, 0.1)
	var victim := _player(Vector3(0, 2.4, 3))
	await _frames(1)
	for seconds: float in [0.0, -1.0, NAN, INF, -INF]:
		ok = ok and not _juice.hitstop(victim, seconds)
	_juice.hitstop(victim, 999.0)
	ok = ok and _juice.hitstop_left(victim) <= 1.0
	_check(ok, "hitstop: null, 0, −1, NaN and ±INF refused; 999 s capped at 1 s")
	_juice.reset()
	for value: float in [0.0, -500.0, 999999.0, NAN, INF]:
		_juice.add_shake(Vector3.ZERO, value)
		_juice.add_shake(Vector3(NAN, 0, 0), 1.0)
		_juice.add_shake(Vector3(INF, 0, 0), 1.0)
		_juice.advance(STEP)
	_check(is_finite(_juice.shake_amount()) and _juice.shake_amount() <= _feel.camera_shake_max
		and is_finite(_camera.h_offset) and is_finite(_camera.v_offset),
		"shake intensity 0, −500, 999999, NaN, INF and non-finite positions: capped and finite")
	_check(not EventBus.publish_explosion(Vector3.ZERO, -500.0) and not EventBus.publish_explosion(Vector3.ZERO, 0.0),
		"EventBus rejects zero and negative blast radii before the shake")
	var saved: FeelConfig = _juice.feel
	_juice.feel = null
	_juice.add_shake(_camera.goal_focus(), 5.0)
	_juice.advance(STEP)
	var no_feel: bool = is_finite(_juice.shake_amount()) and is_finite(_juice.hitstop_seconds(50.0))
	var broken := FeelConfig.new()
	broken.camera_shake_max = NAN
	broken.hitstop_duration = NAN
	_juice.feel = broken
	_juice.add_shake(_camera.goal_focus(), 5.0)
	_juice.advance(STEP)
	_check(no_feel and is_finite(_juice.shake_amount()) and _juice.hitstop_seconds(50.0) == 0.0,
		"no FeelConfig or NaN feel values: finite, NaN hitstop is skipped")
	_juice.feel = saved
	_juice.camera = null
	_camera.current = false
	_juice.add_shake(Vector3.ZERO, 5.0)
	_juice.advance(STEP)
	_camera.current = true
	_juice.camera = _camera
	_check(is_finite(_juice.shake_amount()) and _juice.shake_amount() > 0.0, "no camera at all: shake is still computed, without errors")
	_juice.reset()
	ok = true
	for scale: float in [0.0, -1.0, NAN]:
		_juice.epic_scale = scale
		_juice.set_epic(true)
		ok = ok and Engine.time_scale > 0.0 and is_finite(Engine.time_scale)
		_juice.set_epic(false)
	_juice.epic_scale = 0.32
	_juice.finisher_seconds = 0.0
	var zero_finisher: bool = not _juice.start_finisher()
	_juice.finisher_seconds = NAN
	zero_finisher = zero_finisher and not _juice.start_finisher()
	_juice.finisher_seconds = 0.35
	_check(ok and zero_finisher and is_equal_approx(Engine.time_scale, 1.0),
		"Epic scale 0, −1 or NaN never sets time_scale ≤ 0; finisher 0 s or NaN is refused")
	_juice.start_finisher()
	_juice.advance(0.5)
	_juice.advance(NAN)
	_juice.advance(-1.0)
	_juice.advance(1000.0)
	_juice._process(0.5)
	_check(is_equal_approx(Engine.time_scale, 1.0) and _juice.frozen_count() == 0, "lag spikes (0.5 s, 1000 s, NaN, −1): clean restore")
	victim.queue_free()
	await _frames(1)


func _rapid() -> void:
	_juice.reset()
	var victim := _player(Vector3(-2, 2.4, -3))
	var attacker := _player(Vector3(2, 2.4, -3))
	await _frames(2)
	var visuals := victim.get_node("Visuals") as Node3D
	var local: Transform3D = visuals.transform
	var ok: bool = true
	for i: int in 30:
		EventBus.entity_damaged.emit(victim, 4.6 if i % 2 == 0 else 59.9, 0.0, attacker, &"punch")
		EventBus.publish_explosion(victim.global_position, 2.0)
		_juice.advance(0.05)
		ok = ok and _juice.frozen_count() <= 2 and is_finite(_juice.shake_amount())
	_juice.advance(0.1)
	_check(ok and _juice.frozen_count() == 0 and visuals.transform.is_equal_approx(local) and not visuals.top_level,
		"30 hits and blasts at 0.05 s: at most 2 held, Visuals restored")
	victim.queue_free()
	attacker.queue_free()
	await _frames(2)


## 100 blasts and 100 hits in one frame: handler cost.
func _load() -> void:
	_juice.reset()
	var focus: Vector3 = _camera.goal_focus()
	var start: int = Time.get_ticks_usec()
	for i: int in 100:
		EventBus.explosion_occurred.emit(focus + Vector3(i % 10, 0, floorf(i / 10.0)), 2.0)
		EventBus.entity_damaged.emit(_camera, 50.0, 0.0, null, &"bomb")
	_juice.advance(STEP)
	var cost: int = Time.get_ticks_usec() - start
	print("T-602 LOAD 100 blasts + 100 hits in one frame: %d us" % cost)
	_check(cost < 2000 and _juice.shake_amount() <= _feel.camera_shake_max, "100 blasts + 100 hits in one frame cost %d µs (< 2 ms)" % cost)
	_juice.reset()


func _cycles() -> void:
	_juice.reset()
	await _frames(2)
	var before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var listeners: int = EventBus.explosion_occurred.get_connections().size()
	for i: int in 50:
		var juice := _new_juice()
		juice.set_epic(i % 2 == 0)
		juice.start_finisher()
		EventBus.publish_explosion(_camera.goal_focus(), 2.0)
		juice.advance(STEP)
		juice.queue_free()
		await _frames(1)
	await _frames(2)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - before
	var growth: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - nodes
	_check(orphans == 0 and growth == 0 and EventBus.explosion_occurred.get_connections().size() == listeners
		and is_equal_approx(Engine.time_scale, 1.0),
		"50 director create/free cycles: orphan growth %d, node growth %d, listeners back, time_scale 1.0" % [orphans, growth])


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if ok:
		print("T-602 PASS: %s" % label)
	else:
		_failures += 1
		print("T-602 FAIL: %s" % label)
