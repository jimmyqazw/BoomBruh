extends Node3D
## Parity audit (T-200): runs the scenarios of tools/parity/bs_probe.py in this project
## through the real Input Map and writes traces read by tools/parity/metrics.py.
##
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/parity/parity_audit.tscn \
##     -- --out=/abs/project.json [--reps=20] [--only=run,jump]

const PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const FORMAT: int = 1
## M2 (T-298): bomb types, scenes and blast radii, matching tools/parity/bs_probe.py BOMB_TYPES.
const BOMB_TYPES: Dictionary = {
	"ice": ["res://scenes/weapons/bomb_ice.tscn", 2.4],
	"sticky": ["res://scenes/weapons/bomb_sticky.tscn", 2.0],
	"impact": ["res://scenes/weapons/bomb_impact.tscn", 1.4],
	"mine": ["res://scenes/weapons/bomb_mine.tscn", 1.4],
}
const CHAIN_COUNT: int = 10
const CHAIN_SPACING: float = 1.5
const BLAST_RADIUS: float = 2.0
const BLAST_FRACTIONS: Array[float] = [0.10, 0.25, 0.50, 0.75, 0.95]
const SCENARIOS: Array[String] = [
	"fall", "idle", "bomb_rest", "walk", "run", "run_reverse", "run_turn90", "jump", "run_jump",
	"air_control", "drop_run", "punch_stand", "punch_walk", "punch_run", "spawn_protect",
	"throw_stand", "throw_quick", "throw_run", "throw_back", "throw_aim", "carry_run", "grab_awake",
	"grab_reach", "fall_damage", "impact_8", "impact_14",
	"blast_10", "blast_25", "blast_50", "blast_75", "blast_95",
	"bt_ice_10", "bt_ice_25", "bt_ice_50", "bt_ice_75", "bt_ice_95",
	"bt_sticky_10", "bt_sticky_25", "bt_sticky_50", "bt_sticky_75", "bt_sticky_95",
	"bt_impact_10", "bt_impact_25", "bt_impact_50", "bt_impact_75", "bt_impact_95",
	"bt_mine_10", "bt_mine_25", "bt_mine_50", "bt_mine_75", "bt_mine_95",
	"chain_10",
	"scan_shroom", "scan_bridgit", "scan_hockey", "scan_football", "scan_crag", "scan_rampage",
	"hockey_run", "bot_params",
	"bots_brawler", "bots_bomber", "bots_charger", "bots_sticky", "bots_impact", "bots_explodey",
	"bots_heavy", "mode_rules", "av_rules",
]
## M3 (T-398): arenas and bots, matching tools/parity/bs_probe.py MAPS and BOT_TYPES.
const MAP_SCENES: Dictionary = {
	"shroom": "res://scenes/arenas/arena_shroom.tscn", "bridgit": "res://scenes/arenas/arena_bridgit.tscn",
	"hockey": "res://scenes/arenas/arena_hockey.tscn", "football": "res://scenes/arenas/arena_football.tscn",
	"crag": "res://scenes/arenas/arena_crag.tscn", "rampage": "res://scenes/arenas/arena_rampage.tscn",
}
const SCAN_STEP: float = 0.25
## Same radius as the original's scan spheres (bs_probe.py SCAN_RADIUS).
const SCAN_RADIUS: float = 0.12
const SCAN_MARGIN: float = 1.0
const HOCKEY_LANE_Z: float = -3.5
const BOT_FILES: Dictionary = {
	"brawler": "res://config/bots/tier1_brawler.tres", "bomber": "res://config/bots/tier1_bomber.tres",
	"charger": "res://config/bots/tier1_charger.tres", "sticky": "res://config/bots/tier2_sticky.tres",
	"impact": "res://config/bots/tier2_impact.tres", "explodey": "res://config/bots/tier2_explodey.tres",
	"heavy": "res://config/bots/tier2_heavy.tres",
}
const BOT_COUNT: int = 4
const BOT_RING: float = 5.0  # same as bs_probe.py (fits the football field)
const BOT_LIMIT_S: float = 40.0
## Scenarios with no randomness run once whatever --reps says.
const SINGLE_RUN: Array[String] = ["bot_params", "mode_rules", "av_rules"]
## M4 (T-498): co-op presets compared with tools/parity/rules.py COOP.
const COOP_PRESETS: Array[String] = ["onslaught_rookie", "onslaught_pro", "onslaught_uber",
	"runaround_rookie", "runaround_pro", "runaround_uber"]

var _fixtures: Node3D
var _dt: float = 1.0 / 60.0
var _t: float = 0.0
var _subjects: Dictionary[String, Node3D] = {}
var _samples: Dictionary = {}
var _events: Dictionary = {}
var _rag_offset: Dictionary[String, Vector3] = {}
var _last_stand: Dictionary[String, Vector3] = {}
## Standing half height per subject. A ragdolled character swaps its capsule for a small sphere
## proxy, so reading the shape then would shift every knocked-down sample by 0.21 m (T-298).
var _half: Dictionary[String, float] = {}
var _pressed: Dictionary[StringName, bool] = {}
var _floor: StaticBody3D
## Long M3 fights sample every n-th physics frame to keep traces small.
var _every: int = 1
var _tick: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	Input.use_accumulated_input = false
	_dt = 1.0 / float(Engine.physics_ticks_per_second)
	var args: Dictionary = _args()
	var out: String = String(args.get("out", "user://parity_project.json"))
	var reps: int = maxi(1, int(args.get("reps", "20")))
	var only: PackedStringArray = String(args.get("only", "")).split(",", false)
	var floor_body: StaticBody3D = StaticBody3D.new()
	var shape: CollisionShape3D = CollisionShape3D.new()
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(80.0, 1.0, 80.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	add_child(floor_body)
	_floor = floor_body
	if String(args.get("av", "0")) == "1":
		# T-698: every scenario with the M6 camera, juice, effects and sound attached, to show
		# they change only what is seen and heard (PLAN.md §10).
		var av_camera := GroupCamera.new()
		add_child(av_camera)
		av_camera.current = true
		var av_juice := JuiceDirector.new()
		av_juice.camera = av_camera
		add_child(av_juice)
		add_child(VfxPool.new())
		add_child(AudioManager.new())

	var runs: Array = []
	await _frames(2, false)
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes_before: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for scenario: String in SCENARIOS:
		if not only.is_empty() and not only.has(scenario):
			continue
		var count: int = 1 if scenario.begins_with("scan_") or SINGLE_RUN.has(scenario) else reps
		for rep: int in range(count):
			_begin()
			var error: String = await _play(scenario)
			_sample()
			if not error.is_empty():
				_events["error"] = error
			runs.append({"scenario": scenario, "rep": rep, "samples": _samples.duplicate(true),
				"events": _events.duplicate(true)})
			await _end()
	await _frames(3, false)
	var orphan_growth: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - orphans_before
	var node_growth: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)) - nodes_before
	var data: Dictionary = {
		"format": FORMAT, "source": "project", "version": Engine.get_version_info().string,
		"sample_s": _dt, "orphan_growth": orphan_growth, "node_growth": node_growth, "runs": runs,
	}
	var file: FileAccess = FileAccess.open(out, FileAccess.WRITE)
	if file == null:
		printerr("PARITY_AUDIT cannot write ", out)
		get_tree().quit(1)
		return
	file.store_string(JSON.stringify(data))
	file.close()
	print("PARITY_AUDIT wrote %d runs to %s (orphan growth %d, node growth %d)"
		% [runs.size(), ProjectSettings.globalize_path(out), orphan_growth, node_growth])
	get_tree().quit(0 if orphan_growth == 0 and node_growth == 0 else 1)


func _args() -> Dictionary:
	var out: Dictionary = {}
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			var parts: PackedStringArray = arg.substr(2).split("=", true, 1)
			out[parts[0]] = parts[1]
	return out


# ------------------------------------------------------------------ lifecycle
func _begin() -> void:
	_fixtures = Node3D.new()
	add_child(_fixtures)
	_t = 0.0
	_subjects.clear()
	_samples = {}
	_events = {}
	_rag_offset.clear()
	_last_stand.clear()
	_half.clear()
	_every = 1
	_tick = 0


func _end() -> void:
	for action: StringName in _pressed.keys():
		_release(action)
	_pressed.clear()
	_floor.collision_layer = 1
	_fixtures.queue_free()
	await _frames(3, false)


func _frames(count: int, sample: bool = true) -> void:
	for i: int in range(count):
		await get_tree().physics_frame
		_t += _dt
		_tick += 1
		if sample and _tick % _every == 0:
			_sample()


func _wait(seconds: float) -> void:
	await _frames(maxi(1, roundi(seconds / _dt)))


func _mark(event_name: String, value: Variant = null) -> void:
	_events[event_name] = snappedf(_t, 0.0001) if value == null else value


# --------------------------------------------------------------------- input
func _press(action: StringName, strength: float = 1.0) -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = true
	event.strength = strength
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	_pressed[action] = true


func _release(action: StringName) -> void:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	_pressed.erase(action)


func _tap(action: StringName, hold: float = 0.05) -> void:
	_press(action)
	await _wait(hold)
	_release(action)


func _move(x: float, z: float = 0.0) -> void:
	for pair: Array in [[&"p1_move_right", x], [&"p1_move_left", -x], [&"p1_move_down", z], [&"p1_move_up", -z]]:
		var action: StringName = pair[0]
		var value: float = pair[1]
		if value > 0.0:
			_press(action, value)
		elif _pressed.has(action):
			_release(action)


func _run_key(on: bool) -> void:
	if on:
		_press(&"p1_run")
	elif _pressed.has(&"p1_run"):
		_release(&"p1_run")


# ------------------------------------------------------------------- subjects
func _spawn(subject: String, x: float, facing_x: float = 1.0, foot_y: float = 0.0, slot: int = 1,
		z: float = 0.0, config: CharacterConfig = null) -> CharacterBody3D:
	var actor: CharacterBody3D = PLAYER.instantiate() as CharacterBody3D
	if config != null:
		(actor.get_node("Health") as HealthComponent).character_config = config
	(actor.get_node("Movement") as MovementComponent).player_slot = slot
	actor.position = Vector3(x, foot_y + _half_height(actor) + 0.02, z)
	# Forward is -Z; yaw -90 degrees faces +X.
	actor.rotation.y = -PI * 0.5 if facing_x >= 0.0 else PI * 0.5
	_fixtures.add_child(actor)
	_subjects[subject] = actor
	_samples[subject] = []
	return actor


func _bomb(subject: String, x: float, y: float = -1.0, scene: PackedScene = BOMB) -> BombBase:
	var bomb: BombBase = scene.instantiate() as BombBase
	bomb.position = Vector3(x, _bomb_radius(bomb) if y < 0.0 else y, 0.0)
	_fixtures.add_child(bomb)
	_subjects[subject] = bomb
	_samples[subject] = []
	return bomb


func _track(subject: String, body: Node3D) -> void:
	_subjects[subject] = body
	if not _samples.has(subject):
		_samples[subject] = []


func _half_height(actor: CharacterBody3D) -> float:
	var shape: CapsuleShape3D = (actor.get_node("Collision") as CollisionShape3D).shape as CapsuleShape3D
	return shape.height * 0.5 if shape != null else 0.8


func _bomb_radius(bomb: RigidBody3D) -> float:
	for child: Node in bomb.get_children():
		if child is CollisionShape3D and (child as CollisionShape3D).shape is SphereShape3D:
			return ((child as CollisionShape3D).shape as SphereShape3D).radius
	return 0.225


func _sample() -> void:
	for subject: String in _subjects.keys():
		var body: Node3D = _subjects[subject]
		if not _live(body) or not _samples.has(subject):
			continue
		var pos: Vector3 = body.global_position
		var vel: Vector3 = Vector3.ZERO
		var hp: float = 100.0
		var ko: float = 0.0
		var held: float = 0.0
		if body is CharacterBody3D:
			var actor: CharacterBody3D = body
			if not _half.has(subject) and (actor.get_node("Collision") as CollisionShape3D).shape is CapsuleShape3D:
				_half[subject] = _half_height(actor)
			var half: float = _half.get(subject, _half_height(actor))
			var ragdoll: RagdollComponent = actor.get_node_or_null("Ragdoll") as RagdollComponent
			var health: HealthComponent = actor.get_node_or_null("Health") as HealthComponent
			var carry: CarryComponent = actor.get_node_or_null("Carry") as CarryComponent
			var pelvis: RigidBody3D = ragdoll.get_physics_body() if _live(ragdoll) else null
			if _live(ragdoll) and ragdoll.is_ragdolled() and _live(pelvis):
				if not _rag_offset.has(subject):
					_rag_offset[subject] = pelvis.global_position - _last_stand.get(subject, pos)
				pos = pelvis.global_position - _rag_offset[subject]
				vel = pelvis.linear_velocity
				ko = 1.0
			else:
				_rag_offset.erase(subject)
				_last_stand[subject] = pos
				vel = actor.velocity
				if _live(ragdoll) and ragdoll.is_ragdolled():
					ko = 1.0
			pos.y -= half
			if _live(health):
				var max_hp: float = health.character_config.max_health if is_instance_valid(health.character_config) else 100.0
				hp = 100.0 * health.current_health / maxf(max_hp, 0.001)
			if _live(carry) and carry.held_body() != null:
				held = 1.0
		elif body is RigidBody3D:
			vel = (body as RigidBody3D).linear_velocity
		(_samples[subject] as Array).append([
			snappedf(_t, 0.0001), snappedf(pos.x, 0.0001), snappedf(pos.y, 0.0001), snappedf(pos.z, 0.0001),
			snappedf(vel.x, 0.0001), snappedf(vel.y, 0.0001), snappedf(vel.z, 0.0001), ko, snappedf(hp, 0.001), held])


func _live(node: Variant) -> bool:
	return is_instance_valid(node) and node is Node and (node as Node).is_inside_tree() \
		and not (node as Node).is_queued_for_deletion()


func _actor(subject: String) -> CharacterBody3D:
	return _subjects.get(subject) as CharacterBody3D


func _carry(subject: String) -> CarryComponent:
	return _actor(subject).get_node("Carry") as CarryComponent


# ------------------------------------------------------------------ scenarios
func _play(scenario: String) -> String:
	if scenario.begins_with("scan_"):
		return await _sc_scan(scenario.substr(5))
	if scenario == "hockey_run":
		return await _sc_hockey_run()
	if scenario == "bot_params":
		return _sc_bot_params()
	if scenario == "mode_rules":
		return _sc_mode_rules()
	if scenario == "av_rules":
		return await _sc_av_rules()
	if scenario.begins_with("bots_"):
		return await _sc_bots(scenario.substr(5))
	if scenario.begins_with("blast_"):
		await _sc_blast(float(scenario.substr(6)) / 100.0)
		return ""
	if scenario.begins_with("bt_"):
		var parts: PackedStringArray = scenario.split("_")
		var kind: Array = BOMB_TYPES.get(parts[1], [])
		if kind.is_empty():
			return "unknown bomb type"
		await _sc_blast(float(parts[2]) / 100.0, load(String(kind[0])) as PackedScene, float(kind[1]))
		return ""
	if scenario == "chain_10":
		await _sc_chain()
		return ""
	match scenario:
		"fall":
			_spawn("a", 0.0, 1.0, 3.0)
			_mark("start")
			await _wait(2.0)
		"idle":
			var a: CharacterBody3D = _spawn("a", 0.0)
			await _wait(2.5)
			_mark("head_top", snappedf(a.global_position.y + _half_height(a), 0.0001))
		"bomb_rest":
			_bomb("k", 0.0, 1.0)
			_mark("start")
			await _wait(1.2)
		"walk":
			_spawn("a", -10.0)
			await _wait(0.5)
			_mark("press")
			_move(1.0)
			await _wait(2.0)
			_mark("release")
			_move(0.0)
			await _wait(1.5)
		"run":
			_spawn("a", -11.5)
			await _wait(0.5)
			_mark("press")
			_run_key(true)
			_move(1.0)
			await _wait(4.0)
			_mark("release")
			_move(0.0)
			_run_key(false)
			await _wait(1.5)
		"run_reverse":
			_spawn("a", -11.5)
			await _wait(0.5)
			_run_key(true)
			_move(1.0)
			_mark("press")
			await _wait(3.0)
			_mark("turn")
			_move(-1.0)
			await _wait(2.0)
		"run_turn90":
			_spawn("a", -11.5)
			await _wait(0.5)
			_run_key(true)
			_move(1.0)
			_mark("press")
			await _wait(3.0)
			_mark("turn")
			_move(0.0, 1.0)
			await _wait(0.8)
			_move(0.0)
			_run_key(false)
			await _wait(0.5)
		"jump":
			_spawn("a", 0.0)
			await _wait(1.0)
			_mark("jump")
			await _tap(&"p1_jump", 0.1)
			await _wait(1.4)
		"run_jump":
			_spawn("a", -11.5)
			await _wait(0.5)
			_run_key(true)
			_move(1.0)
			await _wait(1.5)
			_mark("jump")
			await _tap(&"p1_jump", 0.1)
			await _wait(1.4)
		"air_control":
			_spawn("a", 0.0)
			await _wait(1.0)
			_mark("jump")
			_press(&"p1_jump")
			await _wait(0.05)
			_mark("press")
			_move(1.0)
			await _wait(0.05)
			_release(&"p1_jump")
			await _wait(1.4)
		"drop_run":
			_spawn("a", -11.5, 1.0, 2.0)
			_run_key(true)
			_move(1.0)
			_mark("press")
			await _wait(3.0)
		"punch_stand":
			await _sc_punch(0.0, 0.0)
		"punch_walk":
			await _sc_punch(0.0, 1.0)
		"punch_run":
			await _sc_punch(1.0, 1.0)
		"spawn_protect":
			var k: BombBase = _bomb("k", -0.5)
			await _wait(0.4)
			var fresh: CharacterBody3D = _spawn("b", 0.0, -1.0, 0.0, 2)
			# Mirrors the original probe's Spaz(start_invincible=True), as match spawners do.
			(fresh.get_node("Health") as HealthComponent).grant_spawn_protection()
			await _wait(0.3)
			_mark("blast")
			if _live(k):
				k.request_explosion()
			await _wait(1.0)
		"throw_stand":
			await _sc_throw(1.0, 0.0, 0.0, "bomb")
		"throw_quick":
			await _sc_throw(0.1, 0.0, 0.0, "bomb")
		"throw_run":
			await _sc_throw(0.6, 1.0, 1.0, "bomb")
		"throw_back":
			await _sc_throw(1.0, 0.0, 0.0, "back")
		"throw_aim":
			await _sc_throw_aim()
		"carry_run":
			_spawn("a", -11.5)
			await _wait(1.1)
			await _tap(&"p1_bomb")
			await _wait(0.1)
			_mark("press")
			_run_key(true)
			_move(1.0)
			await _wait(2.5)
			_move(0.0)
			_run_key(false)
			await _wait(0.3)
		"grab_awake":
			_spawn("a", -0.75)
			_spawn("b", 0.0, -1.0, 0.0, 2)
			await _wait(1.5)
			_mark("grab")
			await _tap(&"p1_grab", 0.1)
			await _wait(0.4)
			var held: RigidBody3D = _carry("a").held_body()
			_mark("grabbed", 1 if held != null else 0)
			await _wait(0.2)
		"grab_reach":
			await _sc_grab_reach()
		"fall_damage":
			var a: CharacterBody3D = _spawn("a", 0.0, 1.0, 6.0)
			await _wait(0.05)
			var health: HealthComponent = a.get_node("Health") as HealthComponent
			health.apply_hit(0.0, health.character_config.stun_threshold)
			_mark("start")
			await _wait(3.0)
		"impact_8":
			await _sc_impact(8.0)
		"impact_14":
			await _sc_impact(14.0)
		_:
			return "unknown scenario"
	return ""


func _sc_punch(run: float, move: float) -> void:
	var start: float = (-11.5 if run > 0.0 else -6.0) if move > 0.0 else -0.8
	var a: CharacterBody3D = _spawn("a", start)
	var b: CharacterBody3D = _spawn("b", 0.0, -1.0, 0.0, 2)
	await _wait(1.1)
	if move > 0.0:
		_run_key(run > 0.0)
		_move(move)
		_mark("press")
		var trigger: float = 1.05 if run > 0.0 else 0.9
		var guard: int = 0
		while _live(a) and _live(b) and b.global_position.x - a.global_position.x > trigger and guard < 600:
			await _frames(1)
			guard += 1
	_mark("punch")
	_mark("punch_speed", snappedf(absf(a.velocity.x), 0.0001))
	await _tap(&"p1_punch")
	await _wait(0.25)
	_move(0.0)
	_run_key(false)
	await _wait(2.5)


func _sc_blast(fraction: float, scene: PackedScene = BOMB, radius: float = BLAST_RADIUS) -> void:
	var b: CharacterBody3D = _spawn("b", 0.0, -1.0, 0.0, 2)
	await _wait(1.1)
	# Typed bombs use the original's 0.3 m spawn height (the land mine is flat, not a sphere).
	var k: BombBase = _bomb("k", -fraction * radius, -1.0 if scene == BOMB else 0.3, scene)
	# The original detonates in the spawn step. Here the blast runs one step later, so the bomb
	# gets no contacts meanwhile: at 10% of the radius it overlaps the target, which would
	# otherwise slide out of it first.
	k.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	k.freeze = true
	k.collision_layer = 0
	k.collision_mask = 0
	_mark("blast")
	_mark("blast_distance", snappedf(absf(b.global_position.x - k.global_position.x), 0.0001))
	if _live(k):
		k.request_explosion()
	await _wait(3.0)


func _sc_chain() -> void:
	var bombs: Array[BombBase] = []
	for i: int in range(CHAIN_COUNT):
		bombs.append(_bomb("k%d" % i, -float(i) * CHAIN_SPACING))
	await _wait(0.3)
	_mark("blast")
	if _live(bombs[0]):
		bombs[0].request_explosion()
	await _wait(4.0)


func _sc_throw(hold_s: float, run: float, move: float, throw_with: String) -> void:
	var a: CharacterBody3D = _spawn("a", -10.0 if move > 0.0 else 0.0)
	await _wait(1.1)
	if move > 0.0:
		_run_key(run > 0.0)
		_move(move)
		await _wait(1.5)
	_mark("bomb_press")
	_press(&"p1_bomb")
	if throw_with != "back":
		await _wait(0.05)
		_release(&"p1_bomb")
		await _wait(maxf(0.0, hold_s - 0.05))
	else:
		await _wait(hold_s)
	var held: RigidBody3D = _carry("a").held_body()
	if held != null:
		_track("k", held)
	_mark("throw")
	_mark("throw_speed", snappedf(absf(a.velocity.x), 0.0001))
	if throw_with == "bomb":
		await _tap(&"p1_bomb")
	else:
		await _tap(&"p1_grab")
		if throw_with == "back":
			_release(&"p1_bomb")
	await _wait(0.3)
	_move(0.0)
	_run_key(false)
	await _wait(2.0)


func _sc_throw_aim() -> void:
	var a: CharacterBody3D = _spawn("a", 0.0)
	await _wait(1.1)
	_mark("bomb_press")
	await _tap(&"p1_bomb")
	await _wait(0.95)
	var held: RigidBody3D = _carry("a").held_body()
	if held != null:
		_track("k", held)
	_move(1.0)
	await _wait(1.0 / 60.0)
	_mark("throw")
	_mark("throw_speed", snappedf(absf(a.velocity.x), 0.0001))
	await _tap(&"p1_bomb")
	_move(0.0)
	await _wait(2.0)


func _sc_grab_reach() -> void:
	# The carry component consumes the grab press, so the distances run one pair at a time.
	var hits: Array = []
	for i: int in range(12):
		var d: float = snappedf(0.5 + 0.1 * i, 0.01)
		var a: CharacterBody3D = _spawn("a%d" % i, -d)
		var b: CharacterBody3D = _spawn("b%d" % i, 0.0, -1.0, 0.0, 2)
		await _wait(1.1)
		var health: HealthComponent = b.get_node("Health") as HealthComponent
		health.apply_hit(0.0, health.character_config.stun_threshold)
		await _wait(0.8)
		if i == 0:
			_mark("grab")
		await _tap(&"p1_grab", 0.1)
		await _wait(0.4)
		if (a.get_node("Carry") as CarryComponent).held_body() != null:
			hits.append(d)
		if i > 0:
			_samples.erase("a%d" % i)
			_samples.erase("b%d" % i)
		_subjects.erase("a%d" % i)
		_subjects.erase("b%d" % i)
		a.queue_free()
		b.queue_free()
		await _frames(2)
	_mark("reach", hits.max() if not hits.is_empty() else 0.0)
	_mark("reach_hits", hits)


func _sc_impact(speed: float) -> void:
	var b: CharacterBody3D = _spawn("b", 0.0, -1.0, 0.0, 2)
	await _wait(1.1)
	var shape: CapsuleShape3D = (b.get_node("Collision") as CollisionShape3D).shape as CapsuleShape3D
	var head_y: float = b.global_position.y + _half_height(b) - (shape.radius if shape != null else 0.23)
	var gravity: float = absf(b.get_gravity().y)
	var flight: float = 2.0 / speed
	var k: BombBase = _bomb("k", -2.0, head_y)
	k.freeze = false
	k.linear_velocity = Vector3(speed, 0.5 * gravity * flight, 0.0)
	_mark("impact")
	await _wait(1.5)


# ------------------------------------------------------------------ M3 (T-398)
func _arena(key: String) -> Node3D:
	if not MAP_SCENES.has(key):
		return null
	var arena: Node3D = (load(MAP_SCENES[key]) as PackedScene).instantiate() as Node3D
	_fixtures.add_child(arena)
	_floor.collision_layer = 0  # only the arena's own ground counts
	await _frames(2, false)
	return arena


func _static_bounds(root: Node) -> AABB:
	var box: AABB = AABB()
	var first: bool = true
	for node: Node in root.find_children("*", "CollisionShape3D", true, false):
		var shape: CollisionShape3D = node
		if not (shape.get_parent() is StaticBody3D) or shape.shape == null:
			continue
		var local: AABB = shape.shape.get_debug_mesh().get_aabb()
		var world: AABB = shape.global_transform * local
		box = world if first else box.merge(world)
		first = false
	return box


func _surface_y(x: float, z: float) -> float:
	var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		Vector3(x, 40.0, z), Vector3(x, -40.0, z), 1)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
	return (hit.position as Vector3).y if not hit.is_empty() else 0.0


func _sc_scan(key: String) -> String:
	"""Sweep a 0.12 m sphere down over a grid and record the first contact, like the original's
	dropped spheres (bs_probe.py sc_ground_scan)."""
	var arena: Node3D = await _arena(key)
	if arena == null:
		return "unknown map"
	var box: AABB = _static_bounds(arena).grow(SCAN_MARGIN)
	if box.size.x > 120.0 or box.size.z > 120.0:
		return "arena collision too large to scan"
	var nx: int = int(box.size.x / SCAN_STEP) + 1
	var nz: int = int(box.size.z / SCAN_STEP) + 1
	var top: float = box.end.y + 1.0
	var drop: float = box.size.y + 2.0
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = SCAN_RADIUS
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.collision_mask = 1
	query.motion = Vector3(0.0, -drop, 0.0)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var heights: Array = []
	for iz: int in range(nz):
		for ix: int in range(nx):
			var origin: Vector3 = Vector3(box.position.x + ix * SCAN_STEP, top, box.position.z + iz * SCAN_STEP)
			query.transform = Transform3D(Basis.IDENTITY, origin)
			var frac: PackedFloat32Array = space.cast_motion(query)
			if frac.size() < 2 or frac[1] >= 1.0:
				heights.append(null)
				continue
			query.transform = Transform3D(Basis.IDENTITY, origin + query.motion * frac[1])
			var rest: Dictionary = space.get_rest_info(query)
			var y: float = (rest.point as Vector3).y if not rest.is_empty() \
				else origin.y + query.motion.y * frac[1] - SCAN_RADIUS
			heights.append(snappedf(y, 0.001))
	_mark("scan_step", SCAN_STEP)
	_mark("scan_radius", SCAN_RADIUS)
	_mark("scan_origin", [snappedf(box.position.x, 0.0001), snappedf(box.position.z, 0.0001)])
	_mark("scan_size", [nx, nz])
	_mark("heights", heights)
	var focus: Vector2 = arena.get_meta(&"focus_size", Vector2.ZERO)
	var bounds: Vector2 = arena.get_meta(&"bounds_size", Vector2.ZERO)
	_mark("aoi", [0.0, 0.0, 0.0, focus.x, 0.0, focus.y])
	_mark("bounds", [0.0, 0.0, 0.0, bounds.x, 0.0, bounds.y])
	_mark("spawns", _arena_points(arena))
	var goals: Array = []
	for node: Node in arena.find_children("*", "Area3D", true, false):
		if node is GoalZone:
			for child: Node in node.get_children():
				if child is CollisionShape3D and (child as CollisionShape3D).shape is BoxShape3D:
					var shape: CollisionShape3D = child
					var size: Vector3 = (shape.shape as BoxShape3D).size * shape.global_transform.basis.get_scale()
					var at: Vector3 = shape.global_position
					goals.append([at.x, at.y, at.z, size.x, size.y, size.z])
	_mark("goals", goals)
	return ""


func _arena_points(arena: Node3D) -> Dictionary:
	"""Same keys as the original map points: spawn1/spawn2 (team centroids), ffa_spawnN, powerup_spawnN."""
	var out: Dictionary = {}
	var teams: Dictionary = {1: [], 2: []}
	var folder: Node = arena.get_node_or_null("SpawnPoints")
	var n: int = 0
	if folder != null:
		for child: Node in folder.get_children():
			if child is Marker3D:
				var p: Vector3 = (child as Marker3D).global_position
				n += 1
				out["ffa_spawn%d" % n] = [p.x, p.y, p.z]
				var team: int = int(child.get_meta(&"team", 0))
				if teams.has(team):
					(teams[team] as Array).append(p)
	for team: int in [1, 2]:
		var pts: Array = teams[team]
		if not pts.is_empty():
			var sum: Vector3 = Vector3.ZERO
			for p: Vector3 in pts:
				sum += p
			sum /= float(pts.size())
			out["spawn%d" % team] = [sum.x, sum.y, sum.z]
	var items: Node = arena.get_node_or_null("ItemPoints")
	n = 0
	if items != null:
		for child: Node in items.get_children():
			if child is Marker3D:
				n += 1
				var p: Vector3 = (child as Marker3D).global_position
				out["powerup_spawn%d" % n] = [p.x, p.y, p.z]
	return out


func _sc_hockey_run() -> String:
	"""Run 2.5 s on the ice beside the goal mouths, then let go (bs_probe.py sc_hockey_run)."""
	var arena: Node3D = await _arena("hockey")
	if arena == null:
		return "no hockey arena"
	_spawn("a", -11.0, 1.0, _surface_y(-11.0, HOCKEY_LANE_Z), 1, HOCKEY_LANE_Z)
	await _wait(0.5)
	_mark("press")
	_run_key(true)
	_move(1.0)
	await _wait(2.5)
	_mark("release")
	_move(0.0)
	_run_key(false)
	await _wait(3.0)
	return ""


func _bot_profile(kind: String) -> Tier1BotProfile:
	return load(BOT_FILES[kind]) as Tier1BotProfile if BOT_FILES.has(kind) else null


func _sc_bot_params() -> String:
	var params: Dictionary = {}
	for kind: String in BOT_FILES:
		var bot: Tier1BotProfile = _bot_profile(kind)
		if bot == null:
			continue
		var tier2: Tier2BotProfile = bot as Tier2BotProfile
		var runs: bool = bot.tactic == Tier1BotProfile.Tactic.CHARGER or bot.run_to_range or bot.run_min_distance >= 0.0 \
			or (tier2 != null and tier2.rush)
		params[kind] = {
			"punch": bot.punch_chance, "throw": bot.throw_chance, "throw_min": bot.throw_min,
			"throw_max": bot.throw_max, "throw_rate": bot.throw_rate, "bombs": bot.bomb_capacity,
			"runs": 1 if runs else 0,
		}
	_mark("params", params)
	return ""


## M4 rule values from the project's configs (tools/parity/rules.py reads the original's).
func _sc_mode_rules() -> String:
	var rules: Dictionary = {}
	var base: GameModeRule = load("res://config/game_mode_rule.tres") as GameModeRule
	for size: int in [1, 2, 3, 4]:
		rules["respawn_%d" % size] = base.respawn_seconds(size)
	var dm: GameModeRule = _mode_rule("deathmatch")
	rules["dm_kills_per_player"] = dm.option_int(&"kills_per_player", 0, 0, 1000)
	rules["dm_time_limit"] = dm.time_limit()
	rules["dm_allow_negative"] = 1 if dm.option_bool(&"allow_negative_scores", false) else 0
	rules["dm_suicide_delta"] = DeathmatchMode.SUICIDE_DELTA
	rules["dm_suicide_floor"] = DeathmatchMode.SUICIDE_FLOOR
	var elim: GameModeRule = _mode_rule("elimination")
	var team_elim: GameModeRule = _mode_rule("team_elimination")
	rules["elim_lives"] = elim.lives_per_player()
	rules["elim_time_limit"] = elim.time_limit()
	rules["elim_solo"] = 1 if team_elim.option_bool(&"solo_mode", false) else 0
	rules["elim_balance"] = 1 if team_elim.option_bool(&"balance_total_lives", false) else 0
	var ctf: GameModeRule = _mode_rule("ctf")
	rules["ctf_score"] = ctf.target_score
	rules["ctf_idle_return"] = ctf.option_float(&"flag_idle_return_time", -1.0, -1.0, 9999.0)
	rules["ctf_touch_return"] = ctf.option_float(&"flag_touch_return_time", -1.0, -1.0, 9999.0)
	rules["ctf_time_limit"] = ctf.time_limit()
	var ka: GameModeRule = _mode_rule("keep_away")
	rules["ka_hold"] = ka.target_score
	rules["ka_flag_reset"] = ka.option_float(&"flag_reset_time", -1.0, -1.0, 9999.0)
	rules["koth_hold"] = _mode_rule("koth").target_score
	var meteor: GameModeRule = _mode_rule("meteor")
	rules["meteor_interval"] = meteor.option_float(&"meteor_interval", -1.0, -1.0, 99.0)
	rules["meteor_factor"] = meteor.option_float(&"speedup_factor", -1.0, -1.0, 99.0)
	rules["meteor_period"] = meteor.option_float(&"speedup_period", -1.0, -1.0, 99.0)
	rules["meteor_period_crowd"] = meteor.option_float(&"speedup_period_crowd", -1.0, -1.0, 99.0)
	var football: GameModeRule = _mode_rule("football")
	rules["football_score"] = football.target_score
	rules["football_touchdown"] = football.option_int(&"points_per_goal", 0, 0, 1000)
	var hockey: GameModeRule = _mode_rule("hockey")
	rules["hockey_score"] = hockey.target_score
	rules["hockey_goal"] = hockey.option_int(&"points_per_goal", 0, 0, 1000)
	var runaround: GameModeRule = load("res://config/waves/runaround_pro.tres") as GameModeRule
	rules["runaround_lives"] = runaround.option_int(&"lives", 0, 0, 999)
	var kinds: Dictionary = CoopWavesMode._load_json(CoopWavesMode.KINDS_FILE)
	for preset: String in COOP_PRESETS:
		var coop: GameModeRule = load("res://config/waves/%s.tres" % preset) as GameModeRule
		var table: Dictionary = CoopWavesMode._load_json(str(coop.options.get("wave_file", ""))).get("waves_by_players", {})
		for players: String in ["1", "2", "3", "4"]:
			var total: int = 0
			for wave: Variant in table.get(players, []) as Array:
				total += _wave_sum(wave as Array, kinds, false)
			rules["coop_%s_p%s_bots" % [preset, players]] = total
		var four: Array = table.get("4", []) as Array
		for index: int in four.size():
			rules["coop_%s_w%d_bots" % [preset, index + 1]] = _wave_sum(four[index] as Array, kinds, false)
			rules["coop_%s_w%d_points" % [preset, index + 1]] = _wave_sum(four[index] as Array, kinds, true)
	_mark("rules", rules)
	return ""


func _mode_rule(id: String) -> GameModeRule:
	return load("res://config/modes/%s.tres" % id) as GameModeRule


func _wave_sum(wave: Array, kinds: Dictionary, points: bool) -> int:
	var total: int = 0
	for entry: Variant in wave:
		var info: Dictionary = entry as Dictionary
		if info.has("bot"):
			total += int((kinds.get(str(info["bot"]), {}) as Dictionary).get("points", 0)) if points else 1
	return total


func _sc_bots(kind: String) -> String:
	"""BOT_COUNT bots of one kind against a dummy that never moves (bs_probe.py _bot_fight)."""
	var profile: Tier1BotProfile = _bot_profile(kind)
	if profile == null:
		return "unknown bot kind"
	_every = maxi(1, roundi(0.1 / _dt))
	# Stun build-up from light hits is a project rule (D class, PLAN.md §13): off for the
	# comparison, like bomb dodging, so only the original's single-hit knockdowns remain.
	var stats: CharacterConfig = (load("res://config/character_config.tres") as CharacterConfig).duplicate()
	stats.stun_threshold = 1.0e6
	var dummy: CharacterBody3D = _spawn("b", 0.0, -1.0, 0.0, ControlSource.MAX_SEATS, 0.0, stats)
	await _wait(1.1)
	var health: HealthComponent = dummy.get_node("Health") as HealthComponent
	var bots: Array[CharacterBody3D] = []
	var punches: Array = []
	var bombs: Array = []
	var hits: Array = []
	var on_damage: Callable = func(entity: Node3D, _damage: float, _stun: float, _source: Node3D,
			weapon_id: StringName) -> void:
		if entity == dummy:
			var kind_name: String = "punch" if weapon_id == PunchComponent.PUNCH_WEAPON_ID else "explosion"
			hits.append([snappedf(_t, 0.0001), kind_name, String(weapon_id)])
	var on_punch: Callable = func(attacker: Node3D) -> void:
		if bots.has(attacker):
			punches.append(snappedf(_t, 0.0001))
	var on_child: Callable = func(node: Node) -> void:
		if node is BombBase:
			bombs.append(snappedf(_t, 0.0001))
	EventBus.entity_damaged.connect(on_damage)
	EventBus.punch_thrown.connect(on_punch)
	_fixtures.child_entered_tree.connect(on_child)
	for i: int in range(BOT_COUNT):
		var angle: float = deg_to_rad(45.0 + 90.0 * i)
		var bot: CharacterBody3D = AIBrain.spawn(_fixtures,
			Vector3(BOT_RING * cos(angle), 0.0, BOT_RING * sin(angle)), profile)
		if bot == null:
			continue
		bot.position.y = _half_height(bot) + 0.02
		var brain: AIBrain = bot.get_node("Brain") as AIBrain
		brain.dodge_bombs = false  # project-only behaviour, off for the comparison (PLAN.md §7)
		# bs_probe counts every press past the cooldown, and a press while holding a bomb throws
		# it: count those here too (real punches come from EventBus.punch_thrown).
		var carry: CarryComponent = bot.get_node("Carry") as CarryComponent
		brain.input.action_pressed.connect(func(action: StringName) -> void:
			if action == ControlSource.PUNCH and _live(carry) and carry.held_body() != null:
				punches.append(snappedf(_t, 0.0001)))
		bots.append(bot)
		_track("a%d" % i, bot)
	_mark("start")
	var start: float = _t
	while _t - start < BOT_LIMIT_S and _live(health) and not health.is_dead:
		await _frames(3)
	_mark("end")
	_mark("killed", 1 if not _live(health) or health.is_dead else 0)
	_mark("punches", punches)
	_mark("bombs", bombs)
	_mark("hits", hits)
	var fell: int = 0
	var dead: int = 0
	for bot: CharacterBody3D in bots:
		if not _live(bot):
			dead += 1
			continue
		if bot.global_position.y < -1.0:
			fell += 1
		var bot_health: HealthComponent = bot.get_node_or_null("Health") as HealthComponent
		if _live(bot_health) and bot_health.is_dead:
			dead += 1
	_mark("bots_fell", fell)
	_mark("bots_dead", dead)
	EventBus.entity_damaged.disconnect(on_damage)
	EventBus.punch_thrown.disconnect(on_punch)
	_fixtures.child_entered_tree.disconnect(on_child)
	return ""


# ------------------------------------------------------------------ M6 (T-698, PLAN.md §10)
## Camera, juice, effect and sound values measured on the live M6 nodes, compared with
## tools/parity/rules.py original_av(). Blast timings use the median light scale 0.75.
func _sc_av_rules() -> String:
	var av: Dictionary = {}
	var view := SubViewport.new()
	view.size = Vector2i(1280, 720)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_fixtures.add_child(view)
	var arena := (load(MAP_SCENES["shroom"]) as PackedScene).instantiate() as Node3D
	_fixtures.add_child(arena)
	var camera := GroupCamera.new()
	camera.arena = arena
	camera.track_spawns = false
	view.add_child(camera)
	camera.current = true
	await _frames(2, false)
	var base: Vector2 = camera.view_tangents(-1.0)
	av["fov_x"] = rad_to_deg(2.0 * atan(base.x))
	av["fov_y"] = rad_to_deg(2.0 * atan(base.y))
	av["zoom_out_half_s"] = camera.expand_half_life
	av["zoom_in_half_s"] = camera.shrink_half_life
	var lone := _av_marker(Vector3(0, 2.3, 0), camera)
	camera.snap()
	var near: float = camera.current_distance()
	var far := _av_marker(Vector3(8, 2.3, 5), camera)
	var out_steps: int = _av_steps(camera, near)
	var wide: float = camera.current_distance()
	camera.remove_target(far)
	far.queue_free()
	var in_steps: int = _av_steps(camera, wide)
	av["zoom_ratio"] = float(in_steps) / maxf(1.0, float(out_steps))
	camera.remove_target(lone)
	lone.queue_free()
	var size: Vector2 = arena.get_meta(&"focus_size")
	var spots: Array[Vector3] = [Vector3.ZERO, Vector3(-size.x * 0.4, 0, -size.y * 0.4), Vector3(size.x * 0.4, 0, size.y * 0.4),
		Vector3(-size.x * 0.4, 0, size.y * 0.4), Vector3(size.x * 0.4, 0, -size.y * 0.4), Vector3(0, 0, -size.y * 0.4),
		Vector3(0, 0, size.y * 0.4), Vector3(size.x * 0.4, 0, 0)]
	for count: int in [1, 2, 4, 8]:
		var group: Array[Node3D] = []
		for i: int in count:
			group.append(_av_marker(spots[i] + Vector3(0, 2.3, 0), camera))
		camera.snap()
		var top: Vector2 = camera.unproject_position(group[0].global_position + Vector3(0, 0.59, 0))
		var bottom: Vector2 = camera.unproject_position(group[0].global_position - Vector3(0, 0.59, 0))
		av["screen_height_%d" % count] = absf(bottom.y - top.y) / 720.0 * 100.0
		for node: Node3D in group:
			camera.remove_target(node)
			node.queue_free()
	var juice := JuiceDirector.new()
	juice.camera = camera
	_fixtures.add_child(juice)
	juice.set_epic(true)
	av["epic_speed"] = Engine.time_scale
	av["epic_pitch"] = AudioServer.playback_speed_scale
	var music := MusicManager.new()
	_fixtures.add_child(music)
	music.advance(0.0)
	av["epic_music_pitch"] = music._players[0].pitch_scale * AudioServer.playback_speed_scale
	av["epic_announcer_pitch"] = music._announcer.pitch_scale * AudioServer.playback_speed_scale
	juice.reset()
	EventBus.publish_explosion(camera.goal_focus(), 2.0)
	juice.advance(0.0)
	av["shake_normal"] = juice.shake_amount() / juice.shake_unit
	juice.reset()
	EventBus.publish_explosion(camera.goal_focus(), 2.9)
	juice.advance(0.0)
	av["shake_tnt"] = juice.shake_amount() / juice.shake_unit
	juice.reset()
	av["hitstop_s"] = juice.hitstop_seconds(100.0)
	var pool := VfxPool.new()
	_fixtures.add_child(pool)
	pool.set_process(false)
	var blast: Dictionary = _av_blast(pool, 2.0, 0.75)
	for key: String in blast:
		av[key] = blast[key]
	var tnt: Dictionary = _av_blast(pool, 2.9, 0.75 * VfxPool.TNT_SCL)
	av["blast_tnt_light_radius"] = (float(tnt["blast_flash_radius"]) * 2.9) / (float(blast["blast_flash_radius"]) * 2.9)
	av["blast_tnt_scl"] = float(tnt["blast_flash_end_s"]) / float(blast["blast_flash_end_s"])
	var audio := AudioManager.new()
	_fixtures.add_child(audio)
	av["punch_sound_normal_share"] = audio.punch_normal_share
	av["punch_sound_strong_share"] = audio.punch_strong_share
	av["vol_punch_to_blast"] = db_to_linear(audio.level_db(&"punch") - audio.level_db(&"explosion"))
	av["vol_weak_to_strong"] = db_to_linear(audio.level_db(&"punch_weak") - audio.level_db(&"punch_strong"))
	var heard: Array[int] = []
	audio.played.connect(func(_id: StringName, _usec: int) -> void: heard.append(Engine.get_process_frames()))
	await get_tree().process_frame
	var hit_frame: int = Engine.get_process_frames()
	var dummy := Node3D.new()
	_fixtures.add_child(dummy)
	EventBus.entity_damaged.emit(dummy, 59.9, 0.0, null, &"punch")
	av["hit_sound_frames"] = float(heard[0] - hit_frame) if not heard.is_empty() else 99.0
	_events["av"] = av
	return ""


func _av_marker(at: Vector3, camera: GroupCamera) -> Node3D:
	var marker := Node3D.new()
	_fixtures.add_child(marker)
	marker.global_position = at
	camera.add_target(marker)
	return marker


## Frames of 1/60 s until 90% of the distance gap is closed.
func _av_steps(camera: GroupCamera, start: float) -> int:
	camera.step(0.0)
	var goal: float = camera.goal_distance()
	for i: int in 600:
		camera.step(1.0 / 60.0)
		if absf(camera.current_distance() - goal) <= absf(goal - start) * 0.1:
			return i + 1
	return 600


## Plays one pooled blast with a fixed light scale and times its flash, smoke and sparks.
func _av_blast(pool: VfxPool, radius: float, scl: float) -> Dictionary:
	pool.clear()
	pool.play_explosion(Vector3(0, 2, 0), radius)
	var entry: Dictionary = pool._active.back()
	entry["scl"] = scl
	entry["life"] = maxf(scl * VfxPool.LIGHT_INTENSITY[-1].x, float(entry["life"]))
	var node := entry["node"] as Node3D
	var flash := node.get_node("Flash") as MeshInstance3D
	var smoke := node.get_node("Smoke") as MeshInstance3D
	var sparks := node.get_node("Sparks") as GPUParticles3D
	var step: float = 0.0025
	var t: float = 0.0
	var result: Dictionary = {"blast_brightest_s": 0.0, "blast_flash_end_s": 0.0, "blast_smoke_end_s": 0.0,
		"blast_flash_radius": 0.0, "blast_spark_delay_s": -1.0}
	var peak: float = -1.0
	pool.advance(0.0)
	while pool.active_count(VfxPool.Kind.EXPLOSION) > 0 and t < 10.0:
		var bright: float = 1.0 - flash.transparency if flash.visible else 0.0
		if bright > peak + 1e-6:
			peak = bright
			result["blast_brightest_s"] = t
		if flash.visible:
			result["blast_flash_end_s"] = t
			result["blast_flash_radius"] = maxf(float(result["blast_flash_radius"]), flash.scale.x / radius)
		if smoke.visible:
			result["blast_smoke_end_s"] = t
		if float(result["blast_spark_delay_s"]) < 0.0 and sparks.emitting:
			result["blast_spark_delay_s"] = t
		pool.advance(step)
		t += step
	pool.clear()
	return result

