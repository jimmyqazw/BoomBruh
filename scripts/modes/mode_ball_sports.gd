class_name BallSportsMode
extends GameMode
## Bomb Football and Hockey (original football.py / hockey.py) on arenas with GoalZone areas.
## A ball (or puck) entering a goal gives the other team points_per_goal (own goals included).
## The scored ball is locked, removed after remove_after_goal (1 s) and a new one is placed in
## the middle after respawn_after_goal (3 s). A ball that leaves the arena comes back at once; one
## left without a holder for idle_reset_seconds (0: never) is put back. The last player to touch
## it, if on the scoring team, gets scorer_bonus personal points. Goals set off a harmless
## celebration burst. Ball physics come from the rule: ball_mass, ball_bounce, ball_friction,
## ball_linear_damp, ball_angular_damp override the scene's values.
## Football: 7 per goal, 21 to win, carryable ball. Hockey: 1 to win, puck cannot be grabbed.

const DEFAULT_BALL: String = "res://scenes/items/sport_ball.tscn"
const CELEBRATION_SECONDS: float = 0.6

var ball: RigidBody3D
var centre: Vector3
var goals: Array[GoalZone] = []
var last_toucher: TeamManager.Member
var goals_scored: int = 0
var _scene: PackedScene
var _scored: bool = false
var _respawn_left: float = -1.0
var _remove_left: float = -1.0
var _idle: float = 0.0


func setup() -> void:
	var path: String = str(rule.options.get(&"ball_scene", rule.options.get("ball_scene", DEFAULT_BALL)))
	_scene = load(path) as PackedScene if ResourceLoader.exists(path) else null
	if _scene == null:
		_scene = load(DEFAULT_BALL) as PackedScene
	var items: Array[Node3D] = director.anchors(&"ItemPoints")
	if items.is_empty():
		centre = director.arena_centre()
	else:
		centre = Vector3.ZERO
		for marker: Node3D in items:
			centre += marker.global_position
		centre /= float(items.size())
	goals.clear()
	if is_instance_valid(director.arena):
		for child: Node in director.arena.get_children():
			if child is GoalZone:
				goals.append(child)
	EventBus.goal_entered.connect(_on_goal_entered)
	EventBus.entity_damaged.connect(_on_ball_hit)


func _exit_tree() -> void:
	for event: Signal in [EventBus.goal_entered, EventBus.entity_damaged]:
		for callable: Callable in [Callable(self, &"_on_goal_entered"), Callable(self, &"_on_ball_hit")]:
			if event.is_connected(callable):
				event.disconnect(callable)


func round_started() -> void:
	goals_scored = 0
	ball = null
	_respawn_left = -1.0
	_remove_left = -1.0
	_spawn_ball()


func _spawn_ball() -> void:
	_scored = false
	_idle = 0.0
	last_toucher = null
	ball = _scene.instantiate() as RigidBody3D
	if ball == null:
		return
	_tune(ball)
	if rule.option_bool(&"grabbable", true):
		CarryComponent.register_grabbable(ball)
	ball.add_to_group(&"sport_ball")
	ball.body_entered.connect(_on_ball_contact)
	add_child(ball)
	ball.global_position = centre + Vector3.UP * 0.3


func _tune(body: RigidBody3D) -> void:
	body.mass = rule.option_float(&"ball_mass", body.mass, 0.05, 50.0)
	body.linear_damp = rule.option_float(&"ball_linear_damp", body.linear_damp, 0.0, 20.0)
	body.angular_damp = rule.option_float(&"ball_angular_damp", body.angular_damp, 0.0, 20.0)
	var base: PhysicsMaterial = body.physics_material_override
	var material: PhysicsMaterial = base.duplicate() as PhysicsMaterial if base != null else PhysicsMaterial.new()
	material.bounce = rule.option_float(&"ball_bounce", material.bounce, 0.0, 1.0)
	material.friction = rule.option_float(&"ball_friction", material.friction, 0.0, 1.0)
	body.physics_material_override = material


func ball_live() -> bool:
	return is_instance_valid(ball) and ball.is_inside_tree() and not ball.is_queued_for_deletion()


func tick(delta: float) -> void:
	if _remove_left >= 0.0:
		_remove_left -= delta
		if _remove_left < 0.0:
			if ball_live():
				ball.queue_free()
			ball = null
	if _respawn_left >= 0.0:
		_respawn_left -= delta
		if _respawn_left < 0.0 and director.state == MatchDirector.State.PLAYING:
			if ball_live():
				ball.queue_free()
			_spawn_ball()
		return
	if not ball_live():
		_respawn_left = 0.0
		return
	if _scored:
		return
	var holder: SpazBody = _holder()
	if holder != null:
		_touched_by(holder)
	if director.out_of_bounds(ball.global_position):
		_reset_ball(0.0)
		return
	for goal: GoalZone in goals:
		if _inside(goal, ball.global_position):
			score_goal(goal.defending_team)
			return
	var idle_limit: float = rule.option_float(&"idle_reset_seconds", 20.0, 0.0, 600.0)
	_idle = 0.0 if holder != null else _idle + delta
	if idle_limit > 0.0 and _idle >= idle_limit:
		_reset_ball(0.0)


func _reset_ball(after: float) -> void:
	if ball_live():
		ball.queue_free()
	ball = null
	_respawn_left = maxf(after, 0.0)


func _on_goal_entered(defending_team: int, body: Node3D) -> void:
	if live() and ball_live() and body == ball:
		score_goal(defending_team)


## The ball went into the goal `defending_team` guards. Each ball scores once.
func score_goal(defending_team: int) -> void:
	if _scored or not ball_live() or director.state != MatchDirector.State.PLAYING:
		return
	var scoring: int = 0
	for team: int in director.teams.team_ids():
		if team != defending_team:
			scoring = team
			break
	if scoring == 0:
		return
	_scored = true
	goals_scored += 1
	ball.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	ball.freeze = true
	CarryComponent.unregister_grabbable(ball)
	director.add_score(scoring, rule.option_int(&"points_per_goal", 1, 1, 1000))
	if last_toucher != null and last_toucher.team == scoring:
		last_toucher.score += rule.option_int(&"scorer_bonus", 0, 0, 100000)
	_celebrate(ball.global_position)
	_remove_left = rule.option_float(&"remove_after_goal", 1.0, 0.0, 30.0)
	_respawn_left = maxf(rule.option_float(&"respawn_after_goal", 3.0, 0.0, 30.0), _remove_left)
	if rule.has_winning_score(director.score(scoring)):
		director.request_end()


## Harmless burst: an EventBus explosion event for effects plus a short flash. No damage.
func _celebrate(at: Vector3) -> void:
	EventBus.publish_explosion(at, 2.0)
	var flash: MeshInstance3D = make_flash()
	add_child(flash)
	flash.global_position = at
	get_tree().create_timer(CELEBRATION_SECONDS, false, true).timeout.connect(_drop_flash.bind(weakref(flash)))


## Also drawn by an online player's machine (NetThings).
static func make_flash() -> MeshInstance3D:
	var flash: MeshInstance3D = MeshInstance3D.new()
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = 1.2
	mesh.height = 2.4
	mesh.radial_segments = 12
	mesh.rings = 6
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(1.0, 0.85, 0.3, 0.5)
	mesh.material = material
	flash.mesh = mesh
	flash.name = "Celebration"
	flash.set_meta(NetThings.KIND, "flash")
	return flash


func _drop_flash(ref: WeakRef) -> void:
	var flash: Node = ref.get_ref() as Node
	if is_instance_valid(flash) and not flash.is_queued_for_deletion():
		flash.queue_free()


func _inside(goal: GoalZone, point: Vector3) -> bool:
	if not is_instance_valid(goal) or not goal.is_inside_tree():
		return false
	var shape: CollisionShape3D = goal.get_node_or_null(^"Collision") as CollisionShape3D
	if shape == null or not (shape.shape is BoxShape3D):
		return false
	var local: Vector3 = shape.global_transform.affine_inverse() * point
	var half: Vector3 = (shape.shape as BoxShape3D).size * 0.5
	return absf(local.x) <= half.x and absf(local.y) <= half.y and absf(local.z) <= half.z


func _holder() -> SpazBody:
	if not ball_live() or not ball.has_meta(CarryComponent.HOLDER_META):
		return null
	var ref: WeakRef = ball.get_meta(CarryComponent.HOLDER_META) as WeakRef
	var carry: CarryComponent = ref.get_ref() as CarryComponent if ref != null else null
	if carry == null or not carry.is_inside_tree() or carry.held_body() != ball:
		return null
	return carry.get_parent() as SpazBody


func _on_ball_contact(body: Node) -> void:
	_touched_by(body)


func _on_ball_hit(entity: Node3D, _damage: float, _stun: float, source: Node3D, _weapon: StringName) -> void:
	if live() and ball_live() and entity == ball and is_instance_valid(source):
		_touched_by(source)


func _touched_by(node: Node) -> void:
	var member: TeamManager.Member = director.teams.member_of(node) if is_instance_valid(node) else null
	if member != null and not _scored:
		last_toucher = member


func hud_text() -> String:
	return "TO %d" % rule.target_score


func hud_targets() -> Dictionary[Node3D, Color]:
	var out: Dictionary[Node3D, Color] = {}
	if is_instance_valid(ball):
		out[ball] = Color(0.96, 0.94, 0.88)
	return out
