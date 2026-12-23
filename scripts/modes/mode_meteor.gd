class_name MeteorMode
extends GameMode
## Meteor Shower (original meteorshower.py). No punching, bombs or grabbing (rule abilities) and no
## respawn. Starting meteor_start_delay (3 s) after the round begins, clusters of 1-2 normal bombs
## fall 0.1 s apart from drop_height with a sideways push toward the other half. The wait between
## clusters is (1.0 + 0.2 * random) * T, T from 2 s, multiplied by 0.9 every 2.5 s (1-2 players) or
## 5 s (more), never below 0.01 s. Epic multiplies the start and speed-up delays by 0.25.
## A team's score is its longest individual survival in milliseconds; survivors at the end get
## 1 s extra. A versus round ends when one team is left, a single-team round when nobody is.
## Added for readability (not in the original): a warning ring where each bomb will land, and at
## most max_active_bombs meteors at once.

const BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const CLUSTER_GAP: float = 0.1
const MIN_INTERVAL: float = 0.01
const SURVIVOR_BONUS_MS: int = 1000
const RING_RADIUS: float = 0.9

var interval: float = 2.0
var dropped: int = 0
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _start_left: float = 3.0
var _next_cluster: float = -1.0
var _speedup_left: float = 2.5
var _speedup_period: float = 2.5
var _pending: Array[float] = []
var _drop_min: Vector2
var _drop_max: Vector2
var _drop_y: float = 11.0
var _floor_y: float = 0.0
var _max_active: int = 24
var _bombs: Array = []
var _rings: Array = []
var _survival_ms: Dictionary[int, int] = {}
var _ring_material: StandardMaterial3D


func setup() -> void:
	rng.randomize()
	_max_active = rule.option_int(&"max_active_bombs", 24, 1, 200)
	var points: Array[Node3D] = director.anchors(&"SpawnPoints")
	points.append_array(director.anchors(&"ItemPoints"))
	var low: Vector2 = Vector2(INF, INF)
	var high: Vector2 = Vector2(-INF, -INF)
	var spawn_y: float = director.arena_centre().y
	for marker: Node3D in points:
		var local: Vector3 = _local(marker.global_position)
		low = Vector2(minf(low.x, local.x), minf(low.y, local.z))
		high = Vector2(maxf(high.x, local.x), maxf(high.y, local.z))
		spawn_y = minf(spawn_y, local.y)
	if points.is_empty():
		low = Vector2(-4, -4)
		high = Vector2(4, 4)
	# drop_min/drop_max (arena-local x/z) apply on the arena named by drop_arena: the original
	# Rampage area is x -7.3..8.0 and 2.1 m deep. Other arenas use their markers padded 1.5 m.
	_drop_min = low - Vector2(1.5, 1.5)
	_drop_max = high + Vector2(1.5, 1.5)
	var named: String = str(rule.options.get(&"drop_arena", rule.options.get("drop_arena", "")))
	if not named.is_empty() and is_instance_valid(director.arena) and director.arena.scene_file_path.get_file().contains(named):
		_drop_min = _option_vector(&"drop_min", _drop_min)
		_drop_max = _option_vector(&"drop_max", _drop_max)
	_drop_y = maxf(rule.option_float(&"drop_height", 11.0, -100.0, 100.0), spawn_y + 4.0)
	_floor_y = spawn_y - 0.6
	_ring_material = ring_material()


func _option_vector(key: StringName, fallback: Vector2) -> Vector2:
	var value: Variant = rule.options.get(key, rule.options.get(String(key), fallback))
	return value if value is Vector2 and (value as Vector2).is_finite() else fallback


func _epic() -> float:
	return 0.25 if rule.option_bool(&"epic", false) else 1.0


func round_started() -> void:
	interval = rule.option_float(&"meteor_interval", 2.0, MIN_INTERVAL, 60.0)
	dropped = 0
	_pending.clear()
	_bombs.clear()
	_rings.clear()
	_survival_ms.clear()
	_start_left = rule.option_float(&"meteor_start_delay", 3.0, 0.0, 60.0) * _epic()
	_next_cluster = -1.0
	_speedup_period = (rule.option_float(&"speedup_period", 2.5, 0.1, 60.0) if director.teams.members.size() <= 2 \
		else rule.option_float(&"speedup_period_crowd", 5.0, 0.1, 60.0)) * _epic()
	_speedup_left = _speedup_period


func can_respawn(_member: TeamManager.Member) -> bool:
	return false


func tick(delta: float) -> void:
	_prune()
	if director.state != MatchDirector.State.PLAYING:
		return
	if _start_left > 0.0:
		_start_left -= delta
		if _start_left <= 0.0:
			_next_cluster = 0.0
		return
	_speedup_left -= delta
	while _speedup_left <= 0.0:
		_speedup_left += maxf(_speedup_period, 0.01)
		interval = maxf(MIN_INTERVAL, interval * rule.option_float(&"speedup_factor", 0.9, 0.1, 1.0))
	if _next_cluster >= 0.0:
		_next_cluster -= delta
		if _next_cluster <= 0.0:
			var count: int = rng.randi_range(1, 2)
			for i: int in count:
				_pending.append(float(i) * CLUSTER_GAP)
			_next_cluster = (1.0 + 0.2 * rng.randf()) * interval
	for i: int in range(_pending.size() - 1, -1, -1):
		_pending[i] -= delta
		if _pending[i] <= 0.0:
			_pending.remove_at(i)
			_drop()


func _drop() -> void:
	if _bombs.size() >= _max_active:
		return
	var x: float = rng.randf_range(_drop_min.x, _drop_max.x)
	var local: Vector3 = Vector3(x, _drop_y, rng.randf_range(_drop_min.y, _drop_max.y))
	var toward: float = -1.0 if x > (_drop_min.x + _drop_max.x) * 0.5 else 1.0
	var velocity: Vector3 = Vector3((-5.0 + rng.randf() * 30.0) * toward, rng.randf() * -6.0, 0.0)
	var bomb: BombBase = BOMB.instantiate() as BombBase
	bomb.name = "Meteor%d" % dropped
	add_child(bomb)
	bomb.global_position = _world(local)
	bomb.linear_velocity = _world_direction(velocity)
	_bombs.append(bomb)
	dropped += 1
	_warn(bomb, local, velocity)


## Ring where a ballistic drop meets the floor height; it goes when the bomb does.
func _warn(bomb: BombBase, local: Vector3, velocity: Vector3) -> void:
	var g: float = float(ProjectSettings.get_setting("physics/3d/default_gravity", 9.8)) * bomb.gravity_scale
	var drop: float = local.y - _floor_y
	var t: float = 0.0
	if g > 0.0 and drop > 0.0:
		t = (velocity.y + sqrt(velocity.y * velocity.y + 2.0 * g * drop)) / g
	var landing: Vector3 = Vector3(local.x + velocity.x * t, _floor_y + 0.03, local.z + velocity.z * t)
	var ring: MeshInstance3D = make_ring(_ring_material)
	ring.name = "Warning%d" % dropped
	add_child(ring)
	ring.global_position = _world(landing)
	_rings.append([ring, weakref(bomb)])


## Also drawn by an online player's machine (NetThings).
static func make_ring(material: StandardMaterial3D) -> MeshInstance3D:
	var ring: MeshInstance3D = MeshInstance3D.new()
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = RING_RADIUS
	mesh.bottom_radius = RING_RADIUS
	mesh.height = 0.02
	mesh.radial_segments = 16
	mesh.rings = 1
	mesh.material = material
	ring.mesh = mesh
	ring.set_meta(NetThings.KIND, "ring")
	return ring


static func ring_material() -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.25, 0.15, 0.45)
	return material


func _prune() -> void:
	for i: int in range(_bombs.size() - 1, -1, -1):
		var bomb: Variant = _bombs[i]
		if not is_instance_valid(bomb) or (bomb as Node).is_queued_for_deletion() or not (bomb as Node).is_inside_tree():
			_bombs.remove_at(i)
	for i: int in range(_rings.size() - 1, -1, -1):
		var pair: Array = _rings[i]
		var ring: Variant = pair[0]
		var owner_bomb: Variant = (pair[1] as WeakRef).get_ref()
		if not is_instance_valid(owner_bomb) or (owner_bomb as Node).is_queued_for_deletion():
			if is_instance_valid(ring):
				(ring as Node).queue_free()
			_rings.remove_at(i)


func on_member_died(member: TeamManager.Member, _killer: TeamManager.Member, _suicide: bool) -> void:
	_record(member, roundi(director.round_seconds() * 1000.0))
	var left: Array[int] = _teams_alive()
	var started: int = director.teams.team_ids().size()
	if (started > 1 and left.size() <= 1) or left.is_empty():
		director.request_end()


func _record(member: TeamManager.Member, ms: int) -> void:
	member.score = maxi(member.score, ms)
	if ms > _survival_ms.get(member.team, -1):
		_survival_ms[member.team] = ms
		director.set_score(member.team, ms)


func _teams_alive() -> Array[int]:
	var teams: Array[int] = []
	for member: TeamManager.Member in director.teams.members:
		if member.alive and member.actor() != null and not teams.has(member.team):
			teams.append(member.team)
	return teams


func decide_winners() -> Array[int]:
	var now: int = roundi(director.round_seconds() * 1000.0) + SURVIVOR_BONUS_MS
	for member: TeamManager.Member in director.teams.members:
		if member.alive and member.actor() != null:
			_record(member, now)
	return director.top_teams()


func hud_text() -> String:
	return "DODGE!" if _start_left <= 0.0 else "GET READY"


func _local(world: Vector3) -> Vector3:
	return director.arena.to_local(world) if is_instance_valid(director.arena) and director.arena.is_inside_tree() else world


func _world(local: Vector3) -> Vector3:
	return director.arena.to_global(local) if is_instance_valid(director.arena) and director.arena.is_inside_tree() else local


func _world_direction(local: Vector3) -> Vector3:
	return director.arena.global_basis * local if is_instance_valid(director.arena) and director.arena.is_inside_tree() else local
