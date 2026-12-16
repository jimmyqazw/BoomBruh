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
]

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

	var runs: Array = []
	await _frames(2, false)
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var nodes_before: int = int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	for scenario: String in SCENARIOS:
		if not only.is_empty() and not only.has(scenario):
			continue
		for rep: int in range(reps):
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


func _end() -> void:
	for action: StringName in _pressed.keys():
		_release(action)
	_pressed.clear()
	_fixtures.queue_free()
	await _frames(3, false)


func _frames(count: int, sample: bool = true) -> void:
	for i: int in range(count):
		await get_tree().physics_frame
		_t += _dt
		if sample:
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
		z: float = 0.0) -> CharacterBody3D:
	var actor: CharacterBody3D = PLAYER.instantiate() as CharacterBody3D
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
