class_name GrayboxLoop
extends Node3D
## Two-player graybox deathmatch: spawns both local players, scores deaths and respawns.
## A death awards one point to every other slot. Reaching the rule's target ends the round.

signal scores_changed(scores: Dictionary)
signal player_spawned(slot: int, actor: CharacterBody3D)

const DEFAULT_PLAYER: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const DEFAULT_RULE: GameModeRule = preload("res://config/game_mode_rule.tres")
const SLOTS: Array[int] = [1, 2]
## HUD text stays ASCII: CJK glyphs pull a ~90 MB system fallback font past the 350 MB budget.
const SLOT_COLORS: Array[Color] = [Color(0.48, 0.61, 0.73), Color(0.82, 0.42, 0.40)]
const MAX_DELAY_SECONDS: float = 30.0
const MAX_STEP_SECONDS: float = 0.05
## Safety net for bodies flung past the arena's fall zone.
const OUT_OF_BOUNDS_Y: float = -80.0
const OUT_OF_BOUNDS_RADIUS: float = 240.0

@export var player_scene: PackedScene = DEFAULT_PLAYER
@export var rule: GameModeRule = DEFAULT_RULE
@export_range(0.0, 30.0) var respawn_delay: float = 2.0
@export_range(0.0, 30.0) var round_reset_delay: float = 3.0
var spawn_registry: ArenaRegistry
@export var spawn_points: Node3D
@export var players_root: Node3D
@export var score_label: Label
@export var banner_label: Label

var _actors: Dictionary[int, CharacterBody3D] = {}
var _scores: Dictionary[int, int] = {}
var _respawn_left: Dictionary[int, float] = {}
var _reset_left: float = -1.0
var _round_over: bool = false
var _round_number: int = 0
var _time_left: float = 0.0
var _reported_seconds: int = -1


func _ready() -> void:
	if not is_instance_valid(players_root):
		players_root = self
	for slot: int in SLOTS:
		_scores[slot] = 0
	_update_hud()
	for slot: int in SLOTS:
		spawn_player(slot)
	_start_round()


## Remaining round time from GameModeRule.round_seconds. Reported only; the graybox ends rounds by score.
func time_left() -> float:
	return _time_left


func round_number() -> int:
	return _round_number


func _start_round() -> void:
	_round_number += 1
	_time_left = _rule().round_seconds
	_reported_seconds = -1
	EventBus.publish_round_start(_round_number)
	for slot: int in SLOTS:
		EventBus.publish_score(slot, _scores.get(slot, 0))
	_report_time()


func _report_time() -> void:
	var whole: int = ceili(maxf(_time_left, 0.0))
	if whole != _reported_seconds:
		_reported_seconds = whole
		EventBus.publish_time_remaining(float(whole))


func get_actor(slot: int) -> CharacterBody3D:
	var actor: CharacterBody3D = _actors.get(slot) as CharacterBody3D
	return actor if _usable(actor) else null


func get_score(slot: int) -> int:
	return _scores.get(slot, 0)


func is_round_over() -> bool:
	return _round_over


## Replaces the slot's character with a fresh instance at its spawn point.
func spawn_player(slot: int) -> CharacterBody3D:
	if not SLOTS.has(slot) or not is_inside_tree() or not _usable(players_root):
		return null
	var anchor: Marker3D
	if is_instance_valid(spawn_registry):
		anchor = spawn_registry.reserve_spawn(ArenaRegistry.Kind.TEAM, slot)
		if anchor == null:
			_respawn_left[slot] = 0.05
			return null
	_respawn_left.erase(slot)
	_remove_actor(slot)
	var scene: PackedScene = player_scene if is_instance_valid(player_scene) else DEFAULT_PLAYER
	var instance: Node = scene.instantiate()
	var actor: CharacterBody3D = instance as CharacterBody3D
	var movement: MovementComponent = null
	var health: HealthComponent = null
	if is_instance_valid(actor):
		movement = actor.get_node_or_null("Movement") as MovementComponent
		health = actor.get_node_or_null("Health") as HealthComponent
	if not is_instance_valid(movement) or not is_instance_valid(health):
		if is_instance_valid(instance):
			instance.free()
		push_warning("GrayboxLoop: player scene needs Movement and Health components")
		return null
	movement.player_slot = slot
	actor.name = "Player%d" % slot
	actor.transform = _spawn_transform(slot, anchor)
	_tint(actor, slot)
	players_root.add_child(actor)
	health.grant_spawn_protection()
	health.died.connect(_on_player_died.bind(slot, actor), CONNECT_ONE_SHOT)
	_actors[slot] = actor
	player_spawned.emit(slot, actor)
	EventBus.publish_character_spawned(actor, slot)
	return actor


func _physics_process(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	var step: float = minf(delta, MAX_STEP_SECONDS)
	_check_bounds()
	if not _round_over and _time_left > 0.0:
		_time_left = maxf(0.0, _time_left - step)
		_report_time()
	for slot: int in _respawn_left.keys():
		_respawn_left[slot] -= step
		if _respawn_left[slot] <= 0.0 and not _round_over:
			spawn_player(slot)
	if _reset_left >= 0.0:
		_reset_left -= step
		if _reset_left < 0.0:
			_reset_round()


func _on_player_died(slot: int, actor: CharacterBody3D) -> void:
	# A stale actor that was already replaced must not score again.
	if _actors.get(slot) != actor or _respawn_left.has(slot):
		return
	_respawn_left[slot] = _delay(respawn_delay)
	if _round_over:
		return
	var winners: Array[int] = []
	var config: GameModeRule = _rule()
	for other: int in SLOTS:
		if other == slot:
			continue
		_scores[other] += 1
		EventBus.publish_score(other, _scores[other])
		if config.has_winning_score(_scores[other]):
			winners.append(other)
	_update_hud()
	scores_changed.emit(_scores.duplicate())
	if not winners.is_empty():
		_end_round(winners)


func _check_bounds() -> void:
	for slot: int in SLOTS:
		var actor: CharacterBody3D = get_actor(slot)
		if actor == null or _respawn_left.has(slot):
			continue
		var at: Vector3 = actor.global_position
		var flat: Vector2 = Vector2(at.x, at.z)
		if is_instance_valid(spawn_registry) and is_instance_valid(spawn_registry.arena):
			var map: Node3D = spawn_registry.arena
			var local: Vector3 = map.to_local(at)
			var bounds: Vector2 = map.get_meta(&"bounds_size")
			if absf(local.x) > bounds.x * 0.5 or absf(local.z) > bounds.y * 0.5:
				EventBus.publish_entity_fell_out(actor)
				continue
		if not at.is_finite() or at.y < OUT_OF_BOUNDS_Y or flat.length_squared() > OUT_OF_BOUNDS_RADIUS * OUT_OF_BOUNDS_RADIUS:
			EventBus.publish_entity_fell_out(actor)


func _end_round(winners: Array[int]) -> void:
	_round_over = true
	_reset_left = _delay(round_reset_delay)
	EventBus.publish_round_end(winners)
	if is_instance_valid(banner_label):
		var names: PackedStringArray = []
		for winner: int in winners:
			names.append("P%d" % winner)
		banner_label.text = "%s WINS!" % " & ".join(names)
		banner_label.show()


func _reset_round() -> void:
	_reset_left = -1.0
	_round_over = false
	for slot: int in SLOTS:
		_scores[slot] = 0
	if is_instance_valid(banner_label):
		banner_label.hide()
	_update_hud()
	scores_changed.emit(_scores.duplicate())
	for slot: int in SLOTS:
		spawn_player(slot)
	_start_round()
	# Round-scoped systems (e.g. PowerupSpawner) reset themselves without a direct dependency.
	if is_inside_tree():
		get_tree().call_group(&"round_reset", &"reset_round")


func _remove_actor(slot: int) -> void:
	var old: CharacterBody3D = _actors.get(slot) as CharacterBody3D
	_actors.erase(slot)
	if is_instance_valid(old) and not old.is_queued_for_deletion():
		old.queue_free()


func _spawn_transform(slot: int, marker: Node3D = null) -> Transform3D:
	if marker == null and is_instance_valid(spawn_points):
		marker = spawn_points.get_node_or_null("Player%d" % slot) as Node3D
	var origin: Vector3 = Vector3(-3.0 if slot == 1 else 3.0, 1.0, 0.0)
	if is_instance_valid(marker) and marker.is_inside_tree():
		origin = marker.global_position
	# Face the arena centre on the horizontal plane; forward is -Z.
	var to_center: Vector3 = Vector3(-origin.x, 0.0, -origin.z)
	var basis: Basis = Basis.IDENTITY
	if to_center.length_squared() > 0.0001:
		basis = Basis.looking_at(to_center.normalized(), Vector3.UP)
	return players_root.global_transform.affine_inverse() * Transform3D(basis, origin)


func _tint(actor: CharacterBody3D, slot: int) -> void:
	var body_mesh: MeshInstance3D = actor.get_node_or_null("Visuals/BodyMesh") as MeshInstance3D
	if not is_instance_valid(body_mesh):
		return
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = SLOT_COLORS[clampi(slot - 1, 0, SLOT_COLORS.size() - 1)]
	body_mesh.material_override = material


func _update_hud() -> void:
	if is_instance_valid(score_label):
		score_label.text = "P1  %d   :   %d  P2    (FIRST TO %d)" % [get_score(1), get_score(2), _rule().target_score]


func _rule() -> GameModeRule:
	return rule if is_instance_valid(rule) and rule.is_valid() else DEFAULT_RULE


func _delay(seconds: float) -> float:
	return clampf(seconds, 0.0, MAX_DELAY_SECONDS) if is_finite(seconds) else 0.0


func _usable(node: Node) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()
