extends Node
## M1 M-GATE five-round brawl soak on the real graybox scene.
## GODOT_MCP_RUNTIME=0 godot --headless --path . --fixed-fps 60 res://tests/test_m1_gate_soak.tscn
## m1_gate_chaos.tscn runs the same brawl endlessly for perf_audit.gd (rounds = 0).

const MAIN: PackedScene = preload("res://scenes/main_graybox.tscn")
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const BASE_WEAPON: WeaponResource = preload("res://config/weapon_resource.tres")
const DIRECTIONS: Array[StringName] = [&"move_up", &"move_down", &"move_left", &"move_right"]
const MAX_LIVE_BOMBS: int = 8
const ROUND_TIMEOUT_SECONDS: float = 25.0
const SETTLE_SECONDS: float = 1.5
const MEMORY_DRIFT_BYTES: float = 1_048_576.0

## Rounds to play before reporting; 0 keeps brawling for an external audit.
@export var rounds: int = 5
@export var seed_value: int = 1107

var _main: GrayboxLoop
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _weapon: WeaponResource
var _bombs: Array[BombBase] = []
var _held: Dictionary[StringName, bool] = {}
var _winners: Array = []
var _non_finite: int = 0
var _forced_falls: int = 0
var _bombs_spawned: int = 0
var _punches: int = 0
var _throws: int = 0
var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	_rng.seed = seed_value
	_weapon = BASE_WEAPON.duplicate() as WeaponResource
	_weapon.fuse_seconds = 0.9
	_run.call_deferred()


func _run() -> void:
	EventBus.round_ended.connect(func(ids: Array[int]) -> void: _winners.append(ids.duplicate()))
	_main = MAIN.instantiate() as GrayboxLoop
	_main.respawn_delay = 0.6
	_main.round_reset_delay = 1.0
	add_child(_main)
	await _frames(10)
	if rounds <= 0:
		while is_inside_tree():
			await _brawl_tick()
		return

	var baseline_nodes: int = -1
	var baseline_orphans: int = -1
	var baseline_memory: float = 0.0
	var peak_node_drift: int = 0
	var peak_orphan_drift: int = 0
	var peak_memory_drift: float = 0.0
	var started_usec: int = Time.get_ticks_usec()
	for round_id: int in range(1, rounds + 1):
		var elapsed: float = 0.0
		while _winners.size() < round_id and elapsed < ROUND_TIMEOUT_SECONDS * 4.0:
			await _brawl_tick()
			elapsed += 1.0 / Engine.physics_ticks_per_second
			if elapsed > ROUND_TIMEOUT_SECONDS and _winners.size() < round_id:
				_force_fall()
		_check(_winners.size() == round_id, "round %d settles" % round_id)
		await _settle()
		var nodes: int = get_tree().get_node_count() - _powerup_box_nodes()
		var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
		var memory: float = Performance.get_monitor(Performance.MEMORY_STATIC)
		if round_id == 1:
			baseline_nodes = nodes
			baseline_orphans = orphans
			baseline_memory = memory
		peak_node_drift = maxi(peak_node_drift, absi(nodes - baseline_nodes))
		peak_orphan_drift = maxi(peak_orphan_drift, orphans - baseline_orphans)
		peak_memory_drift = maxf(peak_memory_drift, memory - baseline_memory)
		print("T-199 ROUND %d winners=%s nodes=%d orphans=%d static=%d" % [round_id, str(_winners.back()), nodes, orphans, int(memory)])
		_check(not _main.is_round_over() and _main.get_score(1) == 0 and _main.get_score(2) == 0,
			"round %d resets to a fresh match" % round_id)
		_check(_main.get_actor(1) != null and _main.get_actor(2) != null, "round %d respawns both players" % round_id)

	_check(_winners.size() == rounds, "exactly %d settlements" % rounds)
	_check(peak_node_drift == 0, "node count stable across rounds (drift %d)" % peak_node_drift)
	_check(peak_orphan_drift <= 0, "no orphan growth (drift %d)" % peak_orphan_drift)
	_check(peak_memory_drift <= MEMORY_DRIFT_BYTES, "static memory drift %.0f B <= 1 MiB" % peak_memory_drift)
	_check(_non_finite == 0, "all player and bomb transforms stay finite (%d bad)" % _non_finite)
	_check(_bombs_spawned > 50 and _punches > 50 and _throws > 5, "brawl exercised bombs/punches/throws")
	print("T-199 SOAK bombs=%d punches=%d throws=%d forced_falls=%d wall=%.1fs" % [
		_bombs_spawned, _punches, _throws, _forced_falls, (Time.get_ticks_usec() - started_usec) / 1_000_000.0])
	print("T-199 SOAK %d/%d checks passed" % [_checks - _failures, _checks])
	_release_all()
	get_tree().quit(0 if _failures == 0 else 1)


func _brawl_tick() -> void:
	_prune_bombs()
	for slot: int in [1, 2]:
		var actor: CharacterBody3D = _main.get_actor(slot)
		if actor == null:
			continue
		if not actor.global_position.is_finite() or not actor.velocity.is_finite():
			_non_finite += 1
		_steer(slot, actor)
		if _rng.randf() < 0.04:
			var punch: PunchComponent = actor.get_node_or_null("Punch") as PunchComponent
			if is_instance_valid(punch) and punch.try_punch():
				_punches += 1
		if _rng.randf() < 0.02:
			_tap(StringName("p%d_bomb" % slot))
			_throws += 1
		if _rng.randf() < 0.01:
			_tap(StringName("p%d_jump" % slot))
		if _rng.randf() < 0.03 and _bombs.size() < MAX_LIVE_BOMBS:
			_drop_bomb(actor)
	for bomb: BombBase in _bombs:
		if not bomb.global_position.is_finite() or not bomb.linear_velocity.is_finite():
			_non_finite += 1
	await get_tree().physics_frame


func _steer(slot: int, actor: CharacterBody3D) -> void:
	# Bias each player toward the centre so fights happen and edges stay risky.
	if _rng.randf() > 0.05:
		return
	var prefix: String = "p%d_" % slot
	for direction: StringName in DIRECTIONS:
		_set_action(StringName(prefix + direction), false)
	var pos: Vector3 = actor.global_position
	var horizontal: StringName = &"move_right" if pos.x < 0.0 else &"move_left"
	var vertical: StringName = &"move_down" if pos.z < 0.0 else &"move_up"
	if _rng.randf() < 0.35:
		horizontal = DIRECTIONS[_rng.randi_range(0, 3)]
	_set_action(StringName(prefix + horizontal), true)
	if _rng.randf() < 0.5:
		_set_action(StringName(prefix + vertical), true)
	_set_action(StringName(prefix + "run"), _rng.randf() < 0.5)


func _drop_bomb(actor: CharacterBody3D) -> void:
	var bomb: BombBase = BOMB.instantiate() as BombBase
	bomb.weapon = _weapon
	bomb.top_level = true
	var offset: Vector2 = Vector2(_rng.randf_range(-1.4, 1.4), _rng.randf_range(-1.4, 1.4))
	bomb.position = actor.global_position + Vector3(offset.x, 1.2, offset.y)
	_main.add_child(bomb)
	_bombs.append(bomb)
	_bombs_spawned += 1


func _prune_bombs() -> void:
	var live: Array[BombBase] = []
	for bomb: Variant in _bombs:
		if is_instance_valid(bomb) and (bomb as BombBase).is_inside_tree():
			live.append(bomb as BombBase)
	_bombs = live


## Boxes drop on their own 8 s clock, so a box may or may not be lying around when counting.
func _powerup_box_nodes() -> int:
	var count: int = 0
	for node: Node in _main.find_children("*", "", true, false):
		if node is PowerupBox:
			count += 1 + node.find_children("*", "", true, false).size()
	return count


## Counts every bomb in play, including ones players pulled out with the bomb key.
func _live_bomb_count() -> int:
	var count: int = 0
	for parent: Node in [_main, _main.get_node("Players")]:
		for child: Node in parent.get_children():
			if child is BombBase and not child.is_queued_for_deletion():
				count += 1
	return count


func _force_fall() -> void:
	var actor: CharacterBody3D = _main.get_actor(_rng.randi_range(1, 2))
	if actor != null:
		actor.global_position = Vector3(0.0, -10.0, 0.0)
		_forced_falls += 1


func _settle() -> void:
	# Stop driving, let bombs expire and the reset finish so counts compare like for like.
	_release_all()
	var waited: int = 0
	while waited < 600 and (_main.is_round_over() or _live_bomb_count() > 0):
		await get_tree().physics_frame
		_prune_bombs()
		waited += 1
	await _frames(int(SETTLE_SECONDS * Engine.physics_ticks_per_second))
	# Characters may have died to late blasts; replace them so node counts compare fairly.
	_main.spawn_player(1)
	_main.spawn_player(2)
	await _frames(10)


func _release_all() -> void:
	for action: StringName in _held.keys():
		_set_action(action, false)


func _set_action(action: StringName, pressed: bool) -> void:
	if _held.get(action, false) == pressed:
		return
	_held[action] = pressed
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = pressed
	event.strength = 1.0 if pressed else 0.0
	Input.parse_input_event(event)


func _tap(action: StringName) -> void:
	_set_action(action, true)
	_set_action(action, false)


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("T-199 FAIL: ", label)
	else:
		print("T-199 PASS: ", label)
