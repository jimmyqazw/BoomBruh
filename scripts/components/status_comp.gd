class_name StatusComponent
extends Node
## Owns every timed state on one character: freeze, shield, gloves, bomb capacity and type,
## land mine charges, curse and speed. Other components only read it through the queries below.

signal status_changed(effect: StringName, active: bool)
## Emitted once per timed effect when its warning window starts (original: 18 of 20 s).
signal status_warning(effect: StringName)
signal shattered

const DEFAULT_CATALOG: Array[PowerupResource] = [
	preload("res://config/powerups/triple_bombs.tres"),
	preload("res://config/powerups/ice_bombs.tres"),
	preload("res://config/powerups/gloves.tres"),
	preload("res://config/powerups/impact_bombs.tres"),
	preload("res://config/powerups/sticky_bombs.tres"),
	preload("res://config/powerups/land_mines.tres"),
	preload("res://config/powerups/shield.tres"),
	preload("res://config/powerups/health.tres"),
	preload("res://config/powerups/curse.tres"),
	preload("res://config/powerups/speed.tres"),
]
const DEFAULT_CURSE_BLAST: WeaponResource = preload("res://config/powerups/curse_blast.tres")
const CURSE_BOMB: PackedScene = preload("res://scenes/weapons/bomb_basic.tscn")
const FREEZE_SECONDS: float = 5.0
## A frozen character shatters when one hit takes more than this share of max health (original 200 / 1000).
const SHATTER_DAMAGE_PERCENT: float = 20.0
const MAX_STEP_SECONDS: float = 0.05
const MAX_SECONDS: float = 600.0
const MAX_CAPACITY: int = 16

@export var catalog: Array[PowerupResource] = DEFAULT_CATALOG

@onready var _actor: SpazBody = get_parent() as SpazBody
@onready var _health: HealthComponent = get_node_or_null("../Health") as HealthComponent

## effect -> seconds left (timed effects only)
var _timers: Dictionary[StringName, float] = {}
var _warned: Dictionary[StringName, bool] = {}
var _sources: Dictionary[StringName, PowerupResource] = {}
var _frozen_left: float = 0.0
var _shield: float = 0.0
var _shield_max: float = 0.0
var _shield_decay: float = 0.0
var _shield_buffer: float = 0.0
var _curse_left: float = 0.0
var _curse_blast: WeaponResource
var _mine_charges: int = 0
var _mine_scene: PackedScene


@export var base_gloves: PowerupResource
@export_range(1, MAX_CAPACITY) var base_bomb_capacity: int = 1


func _ready() -> void:
	if not _live(_actor):
		set_physics_process(false)
		return
	EventBus.powerup_picked_up.connect(_on_powerup_picked_up)
	if _live(_health):
		_health.died.connect(clear_all)


# ------------------------------------------------------------------ queries
func is_frozen() -> bool:
	return _frozen_left > 0.0


func is_cursed() -> bool:
	return _curse_left > 0.0


func curse_time_left() -> float:
	return _curse_left


func shield_points() -> float:
	return _shield


func has_effect(effect: StringName) -> bool:
	return _timers.has(effect) or (effect == &"shield" and _shield > 0.0) or (effect == &"curse" and is_cursed()) \
		or (effect == &"freeze" and is_frozen()) or (effect == &"land_mines" and _mine_charges > 0)


func time_left(effect: StringName) -> float:
	return float(_timers.get(effect, 0.0))


## Gloves on the hands: from a power-up, or a character that always has them.
func wears_gloves() -> bool:
	return _timers.has(&"gloves") or base_gloves != null


## The power-up's gloves are in their warning seconds.
func gloves_ending() -> bool:
	return base_gloves == null and _timers.has(&"gloves") and _warned.get(&"gloves", false)


func punch_multiplier() -> float:
	var gloves: PowerupResource = _active_source(&"gloves")
	if gloves == null:
		gloves = base_gloves
	return clampf(gloves.punch_multiplier, 0.0, 10.0) if gloves != null else 1.0


func punch_cooldown(base_seconds: float) -> float:
	var gloves: PowerupResource = _active_source(&"gloves")
	if gloves == null:
		gloves = base_gloves
	if gloves != null and gloves.punch_cooldown_seconds >= 0.0:
		return clampf(gloves.punch_cooldown_seconds, 0.0, 5.0)
	return base_seconds


func speed_multiplier() -> float:
	var boots: PowerupResource = _active_source(&"speed")
	return clampf(boots.magnitude, 0.1, 3.0) if boots != null else 1.0


func bomb_capacity() -> int:
	var triple: PowerupResource = _active_source(&"triple_bombs")
	var capacity: int = triple.bomb_capacity if triple != null else 1
	return clampi(maxi(base_bomb_capacity, capacity), 1, MAX_CAPACITY)


## The scene for the next bomb, or null for the carrier's default. Land mines come first.
func next_bomb_scene() -> PackedScene:
	if _mine_charges > 0 and is_instance_valid(_mine_scene):
		return _mine_scene
	var bomb_type: PowerupResource = _active_source(&"bomb_type")
	return bomb_type.bomb_scene if bomb_type != null and is_instance_valid(bomb_type.bomb_scene) else null


## Called by the carrier after it really spawned the scene from next_bomb_scene().
func consume_bomb(scene: PackedScene) -> void:
	if _mine_charges > 0 and scene == _mine_scene:
		_mine_charges -= 1
		if _mine_charges == 0:
			status_changed.emit(&"land_mines", false)


func land_mine_charges() -> int:
	return _mine_charges


# ------------------------------------------------------------------ changes
func apply_powerup(powerup: PowerupResource) -> bool:
	if not is_instance_valid(powerup) or not powerup.is_valid() or not _can_change():
		return false
	match powerup.status_effect:
		&"shield":
			var max_health: float = _max_health()
			_shield_max = max_health * powerup.shield_percent / 100.0
			_shield = _shield_max
			_shield_decay = max_health * powerup.shield_decay_percent_per_second / 100.0
			_shield_buffer = max_health * powerup.shield_break_buffer_percent / 100.0
			status_changed.emit(&"shield", true)
		&"health":
			if _live(_health):
				_health.heal(_max_health() * powerup.heal_percent / 100.0)
			lift_curse()
		&"curse":
			if is_cursed():
				return true  # The original does not restart a running curse.
			_curse_left = clampf(powerup.curse_seconds, 0.05, MAX_SECONDS)
			_curse_blast = powerup.curse_blast if is_instance_valid(powerup.curse_blast) else DEFAULT_CURSE_BLAST
			status_changed.emit(&"curse", true)
		&"land_mines":
			_mine_scene = powerup.bomb_scene
			_mine_charges = mini(_mine_charges + powerup.charges, maxi(powerup.charges, 1) * powerup.stack_limit)
			status_changed.emit(&"land_mines", _mine_charges > 0)
		_:
			_start_timer(powerup.status_effect, powerup)
	return true


## Ice blasts call this. Returns false when protection, a shield or an active freeze refuses it.
func freeze(seconds: float = FREEZE_SECONDS) -> bool:
	if not _can_change() or is_frozen() or _shield > 0.0:
		return false
	if _live(_health) and _health.is_invincible():
		return false
	_frozen_left = clampf(seconds, 0.0, MAX_SECONDS) if is_finite(seconds) else 0.0
	if _frozen_left <= 0.0:
		return false
	_actor.set_frozen(true)
	status_changed.emit(&"freeze", true)
	var owner_body: Node3D = get_parent() as Node3D
	if is_instance_valid(owner_body):
		EventBus.publish_frozen(owner_body, _frozen_left)
	return true


func lift_curse() -> void:
	if is_cursed():
		_curse_left = 0.0
		status_changed.emit(&"curse", false)


func clear_all() -> void:
	for effect: StringName in _timers.keys():
		status_changed.emit(effect, false)
	_timers.clear()
	_warned.clear()
	_sources.clear()
	if is_frozen():
		_actor.set_frozen(false)
		status_changed.emit(&"freeze", false)
	_frozen_left = 0.0
	_shield = 0.0
	lift_curse()
	_mine_charges = 0


## HealthComponent passes each hit through here. Returns the damage left for health points.
func absorb_damage(damage: float) -> float:
	if not is_finite(damage) or damage <= 0.0:
		return 0.0
	if _shield <= 0.0:
		return damage
	var overflow: float = damage - _shield
	_shield = maxf(0.0, _shield - damage)
	if _shield > 0.0:
		return 0.0
	status_changed.emit(&"shield", false)
	# Original: a breaking shield still soaks up a fixed buffer of the spill-over.
	return maxf(0.0, overflow - _shield_buffer)


## HealthComponent asks after applying damage: frozen characters shatter on heavy hits.
func should_shatter(damage: float) -> bool:
	return is_frozen() and is_finite(damage) and damage > _max_health() * SHATTER_DAMAGE_PERCENT / 100.0


func notify_shattered() -> void:
	shattered.emit()


# ------------------------------------------------------------------- update
func _physics_process(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or not _live(_actor):
		return
	var step: float = minf(delta, MAX_STEP_SECONDS)
	if _frozen_left > 0.0:
		_frozen_left = maxf(0.0, _frozen_left - step)
		if _frozen_left <= 0.0:
			_actor.set_frozen(false)
			status_changed.emit(&"freeze", false)
	if _shield > 0.0 and _shield_decay > 0.0:
		_shield = maxf(0.0, _shield - _shield_decay * step)
		if _shield <= 0.0:
			status_changed.emit(&"shield", false)
	for effect: StringName in _timers.keys():
		var left: float = _timers[effect] - step
		var source: PowerupResource = _sources.get(effect)
		var warning: float = source.warning_seconds if source != null else 0.0
		if left <= warning and not _warned.get(effect, false):
			_warned[effect] = true
			status_warning.emit(effect)
		if left <= 0.0:
			_timers.erase(effect)
			_warned.erase(effect)
			_sources.erase(effect)
			status_changed.emit(effect, false)
		else:
			_timers[effect] = left
	if _curse_left > 0.0:
		_curse_left = maxf(0.0, _curse_left - step)
		if _curse_left <= 0.0 or _touching_other_character():
			_curse_left = 0.0
			_curse_explode()


## The original curse also goes off when its carrier bumps into another character. Bodies push each
## other apart, so look for overlaps with a slightly larger sphere at chest height, only while cursed.
const CURSE_TOUCH_RADIUS: float = 0.42
const CHARACTER_LAYER_MASK: int = 4


func _touching_other_character() -> bool:
	if not _live(_actor) or _actor.get_world_3d() == null:
		return false
	var origin: Vector3 = _actor.global_position
	if not origin.is_finite():
		return false
	var sphere: SphereShape3D = SphereShape3D.new()
	sphere.radius = CURSE_TOUCH_RADIUS
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = sphere
	query.transform = Transform3D(Basis.IDENTITY, origin)
	query.collision_mask = CHARACTER_LAYER_MASK
	query.exclude = _actor.rids()
	for hit: Dictionary in _actor.get_world_3d().direct_space_state.intersect_shape(query, 16):
		var other: SpazBody = SpazBody.of(hit.get("collider"))
		if not _live(other) or other == _actor:
			continue
		if _actor.is_in_group(&"ai_bots") and other.is_in_group(&"ai_bots"):
			continue
		var health := other.get_node_or_null("Health") as HealthComponent
		if _live(health) and not health.is_dead:
			return true
	return false



func _start_timer(effect: StringName, powerup: PowerupResource) -> void:
	var seconds: float = clampf(powerup.duration_seconds, 0.0, MAX_SECONDS)
	_sources[effect] = powerup
	_timers[effect] = seconds if seconds > 0.0 else MAX_SECONDS
	_warned[effect] = false
	status_changed.emit(effect, true)


func _active_source(effect: StringName) -> PowerupResource:
	return _sources.get(effect) if _timers.has(effect) else null


func _curse_explode() -> void:
	status_changed.emit(&"curse", false)
	if not _live(_actor):
		return
	var parent: Node = _actor.get_parent()
	var blast: WeaponResource = _curse_blast if is_instance_valid(_curse_blast) else DEFAULT_CURSE_BLAST
	if _live(parent):
		var bomb: BombBase = CURSE_BOMB.instantiate() as BombBase
		if is_instance_valid(bomb):
			bomb.weapon = blast
			bomb.collision_layer = 0
			bomb.collision_mask = 0
			bomb.freeze = true
			bomb.top_level = true
			bomb.position = _actor.global_position
			bomb.visible = false
			parent.add_child(bomb)
			bomb.request_explosion()
	# The original curse kills its carrier.
	if _live(_health):
		_health.kill()


func _on_powerup_picked_up(entity: Node3D, powerup_id: StringName) -> void:
	if not is_instance_valid(entity) or entity != _actor:
		return
	for powerup: PowerupResource in catalog:
		if is_instance_valid(powerup) and powerup.powerup_id == powerup_id:
			apply_powerup(powerup)
			return


func _can_change() -> bool:
	return _live(_actor) and (not _live(_health) or not _health.is_dead)


func _max_health() -> float:
	var config: CharacterConfig = _health.character_config if _live(_health) else null
	return config.max_health if is_instance_valid(config) and config.is_valid() else 100.0


func _live(node: Node) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()
