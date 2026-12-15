class_name HealthComponent
extends Node
## Keeps damage and stun independent. EventBus hits target the character root.

signal died

const DEFAULT_CHARACTER: CharacterConfig = preload("res://config/character_config.tres")
const STUN_DECAY_SECONDS: float = 2.0
const MAX_STEP_SECONDS: float = 0.05

@export var character_config: CharacterConfig = DEFAULT_CHARACTER

var current_health: float = 0.0
var current_stun: float = 0.0
var is_dead: bool = false

@onready var _actor: CharacterBody3D = get_parent() as CharacterBody3D
@onready var _ragdoll: RagdollComponent = get_node_or_null("../Ragdoll") as RagdollComponent
var _stun_threshold: float


func _ready() -> void:
	if not _actor_is_live():
		set_physics_process(false)
		return
	var config: CharacterConfig = character_config
	if not is_instance_valid(config) or not config.is_valid():
		config = DEFAULT_CHARACTER
	current_health = config.max_health
	_stun_threshold = config.stun_threshold
	if _has_ragdoll():
		_ragdoll.configure(config)
		_ragdoll.recovered.connect(_on_recovered)
	EventBus.entity_hit.connect(_on_entity_hit)
	EventBus.entity_fell_out.connect(_on_entity_fell_out)


func apply_hit(damage: float, stun_amount: float) -> bool:
	if is_dead or not _actor_is_live():
		return false
	if not is_finite(damage) or damage < 0.0 or not is_finite(stun_amount) or stun_amount < 0.0:
		return false
	current_health -= minf(current_health, damage)
	if current_health <= 0.0:
		_die()
		return true
	if _has_ragdoll() and _ragdoll.is_ragdolled():
		if stun_amount > 0.0 and _stun_threshold > 0.0:
			_ragdoll.interrupt_recovery(minf(stun_amount, _stun_threshold) / _stun_threshold)
	else:
		# Bound the addition before computing it so extreme values cannot overflow.
		current_stun += minf(stun_amount, _stun_threshold - current_stun)
		if current_stun >= _stun_threshold and _has_ragdoll():
			_ragdoll.knock_down()
	return true


func _physics_process(delta: float) -> void:
	if is_dead or not _actor_is_live() or not is_finite(delta) or delta <= 0.0:
		return
	if _has_ragdoll() and _ragdoll.is_ragdolled():
		return
	var decay_fraction: float = minf(delta, MAX_STEP_SECONDS) / STUN_DECAY_SECONDS
	current_stun = maxf(0.0, current_stun - _stun_threshold * decay_fraction)


func _on_entity_hit(entity: Node3D, damage: float, stun_amount: float) -> void:
	if is_instance_valid(entity) and entity == _actor:
		apply_hit(damage, stun_amount)


func _on_entity_fell_out(entity: Node3D) -> void:
	if is_instance_valid(entity) and entity == _actor and _actor_is_live() and not is_dead:
		_die()


func _on_recovered() -> void:
	current_stun = 0.0


func _die() -> void:
	is_dead = true
	current_health = 0.0
	set_physics_process(false)
	if _has_ragdoll():
		_ragdoll.prevent_recovery()
	died.emit()


func _actor_is_live() -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and is_instance_valid(_actor) \
		and _actor.is_inside_tree() and not _actor.is_queued_for_deletion()


func _has_ragdoll() -> bool:
	return is_instance_valid(_ragdoll) and _ragdoll.is_inside_tree() and not _ragdoll.is_queued_for_deletion()
