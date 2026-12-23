class_name PowerupSpawner
extends Node3D
## Drops weighted powerup boxes at its Marker3D children: one at start, then every 8 s (original).
## A curse is always followed by a health pack, as in the original draw.

## In a match (for_match) every ItemPoints marker of the arena keeps its own irregular time instead: as many boxes as in
## the original, which fills all its points every 8 s, but nobody can count down to the next one (PO 2026-12-23).

signal box_spawned(box: PowerupBox)

const BOX: PackedScene = preload("res://scenes/items/powerup_box.tscn")
const MAX_BOXES: int = 32
## A point's next box comes after the interval times one of these.
const EARLY: float = 0.75
const LATE: float = 1.25
## The first boxes come within this many seconds of the start.
const FIRST_WITHIN: float = 3.0
## No box falls onto one that still lies there.
const CLEAR_DISTANCE: float = 1.0

var spawn_registry: ArenaRegistry
@export var catalog: Array[PowerupResource] = StatusComponent.DEFAULT_CATALOG
@export var interval_seconds: float = 8.0
@export var drop_height: float = 3.0
@export var spawn_on_start: bool = true
@export var active: bool = true
@export var random_seed: int = 0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _left: float = 0.0
var _force_health: bool = false
var _boxes: Array[PowerupBox] = []
var _match: MatchDirector
## Match only: item point -> seconds until its next box.
var _waits: Dictionary[Node3D, float] = {}


## The boxes of one match, dropped only while it is played. Null when its mode has none (option `powerups` false).
static func for_match(director: MatchDirector) -> PowerupSpawner:
	if not is_instance_valid(director) or not director.active_rule().option_bool(&"powerups", true):
		return null
	var made: PowerupSpawner = PowerupSpawner.new()
	made.name = "Powerups"
	made._match = director
	return made


func _ready() -> void:
	add_to_group(&"round_reset")
	if random_seed != 0:
		_rng.seed = random_seed
	else:
		_rng.randomize()
	_left = 0.0 if spawn_on_start else _interval()


## Weighted draw. Entries with weight 0 (speed boots) never drop. Returns null for an empty catalog.
func pick_powerup() -> PowerupResource:
	if _force_health:
		_force_health = false
		var health: PowerupResource = _find(&"health")
		if health != null:
			return health
	var total: float = 0.0
	for powerup: PowerupResource in catalog:
		if _usable(powerup):
			total += powerup.spawn_weight
	if total <= 0.0:
		return null
	var roll: float = _rng.randf() * total
	var chosen: PowerupResource = null
	for powerup: PowerupResource in catalog:
		if not _usable(powerup):
			continue
		chosen = powerup
		roll -= powerup.spawn_weight
		if roll < 0.0:
			break
	if chosen != null and chosen.status_effect == &"curse":
		_force_health = true
	return chosen


func spawn_box(at: Vector3, powerup: PowerupResource = null) -> PowerupBox:
	if not is_inside_tree() or not at.is_finite():
		return null
	_boxes = _live_boxes()
	if _boxes.size() >= MAX_BOXES:
		return null
	var chosen: PowerupResource = powerup if _usable(powerup) else pick_powerup()
	if chosen == null:
		return null
	var box: PowerupBox = BOX.instantiate() as PowerupBox
	box.powerup = chosen
	box.top_level = true
	box.position = at + Vector3.UP * (drop_height if is_finite(drop_height) else 3.0)
	add_child(box)
	_boxes.append(box)
	box_spawned.emit(box)
	return box


## A new round removes the old boxes and drops a fresh one at once (the original drops at start).
func reset_round() -> void:
	for box: PowerupBox in _live_boxes():
		box.queue_free()
	_boxes.clear()
	_force_health = false
	_left = 0.0 if spawn_on_start else _interval()
	_waits.clear()


func live_box_count() -> int:
	return _live_boxes().size()


func _physics_process(delta: float) -> void:
	if not active or not is_finite(delta) or delta <= 0.0:
		return
	if _match != null:
		_drop_for_match(minf(delta, 0.1))
		return
	_left -= minf(delta, 0.1)
	if _left > 0.0:
		return
	_left = _interval()
	if is_instance_valid(spawn_registry):
		var anchor := spawn_registry.reserve_spawn(ArenaRegistry.Kind.ITEM)
		if anchor != null:
			spawn_box(anchor.global_position)
		else:
			_left = 0.25
		return
	var anchors: Array[Marker3D] = []
	for child: Node in get_children():
		if child is Marker3D:
			anchors.append(child)
	if anchors.is_empty():
		return
	spawn_box(anchors[_rng.randi_range(0, anchors.size() - 1)].global_position)


func _drop_for_match(step: float) -> void:
	if not is_instance_valid(_match) or not _match.is_playing():
		return
	for point: Node3D in _match.anchors(&"ItemPoints"):
		if not _waits.has(point):
			_waits[point] = _rng.randf_range(0.0, FIRST_WITHIN)
		_waits[point] -= step
		if _waits[point] > 0.0:
			continue
		var at: Vector3 = point.global_position
		if _live_boxes().any(func(box: PowerupBox) -> bool: return box.global_position.distance_to(at) < CLEAR_DISTANCE):
			_waits[point] = 0.5
			continue
		spawn_box(at)
		_waits[point] = _interval() * _rng.randf_range(EARLY, LATE)


func _interval() -> float:
	return clampf(interval_seconds, 0.5, 600.0) if is_finite(interval_seconds) else 8.0


func _find(effect: StringName) -> PowerupResource:
	for powerup: PowerupResource in catalog:
		if _usable(powerup) and powerup.status_effect == effect:
			return powerup
	return null


func _usable(powerup: PowerupResource) -> bool:
	return is_instance_valid(powerup) and powerup.is_valid() and powerup.spawn_weight > 0.0


func _live_boxes() -> Array[PowerupBox]:
	var live: Array[PowerupBox] = []
	for box: Variant in _boxes:
		if is_instance_valid(box) and (box as Node).is_inside_tree() and not (box as Node).is_queued_for_deletion():
			live.append(box as PowerupBox)
	return live
