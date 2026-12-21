class_name HealthComponent
extends Node
## Keeps damage and stun independent. EventBus hits target the character root.

signal died

const DEFAULT_CHARACTER: CharacterConfig = preload("res://config/character_config.tres")
const MAX_STEP_SECONDS: float = 0.05
## Impact knockouts go through the original's 'knockout' message, capped at 40 ticks of 5 steps
## of 8 ms (spaz_node.cc kKnockout: min(40, ...)), not the 26-tick cap of hits.
const IMPACT_MAX_KNOCKOUT_SECONDS: float = 40.0 * 5.0 * 0.008
## A lethal impact takes 200 of 1000 less, and leaves at least 10 of 1000 (spaz.py, hit_type 'impact').
const IMPACT_LETHAL_RELIEF_PERCENT: float = 20.0
const IMPACT_LETHAL_LEFT_PERCENT: float = 1.0

@export var character_config: CharacterConfig = DEFAULT_CHARACTER

var current_health: float = 0.0
var current_stun: float = 0.0
var is_dead: bool = false
var _config: CharacterConfig = DEFAULT_CHARACTER
var _protection_left: float = 0.0
## Seconds since the last hit that added stun; draining waits for stun_decay_delay_seconds.
var _since_stun: float = 0.0

@onready var _actor: SpazBody = get_parent() as SpazBody
@onready var _ragdoll: RagdollComponent = get_node_or_null("../Ragdoll") as RagdollComponent
@onready var _status: StatusComponent = get_node_or_null("../Status") as StatusComponent

var _last_attacker: WeakRef
var _stun_threshold: float


func _ready() -> void:
	if not _actor_is_live():
		set_physics_process(false)
		return
	var config: CharacterConfig = character_config
	if not is_instance_valid(config) or not config.is_valid():
		config = DEFAULT_CHARACTER
	_config = config
	current_health = config.max_health
	_stun_threshold = config.stun_threshold
	if _has_ragdoll():
		_ragdoll.configure(config)
		_ragdoll.recovered.connect(_on_recovered)
	EventBus.entity_hit.connect(_on_entity_hit)
	EventBus.entity_fell_out.connect(_on_entity_fell_out)
	if _actor.has_signal(&"head_impact"):
		_actor.head_impact.connect(apply_impact_intensity)


## Match spawners call this (the original's start_invincible). seconds < 0 uses the config value.
func grant_spawn_protection(seconds: float = -1.0) -> void:
	var duration: float = seconds if is_finite(seconds) and seconds >= 0.0 else _config.spawn_protection_seconds
	_protection_left = clampf(duration, 0.0, 60.0)


## Spawn protection: hits and grabs are ignored.
func is_invincible() -> bool:
	return _protection_left > 0.0


func apply_hit(damage: float, stun_amount: float) -> bool:
	if is_dead or not _actor_is_live() or is_invincible():
		return false
	if not is_finite(damage) or damage < 0.0 or not is_finite(stun_amount) or stun_amount < 0.0:
		return false
	if _usable_status():
		var shattering: bool = _status.should_shatter(damage)
		damage = _status.absorb_damage(damage)
		if shattering and damage > 0.0:
			_status.notify_shattered()
			EventBus.publish_shattered(_actor)
			_die()
			if _has_ragdoll():
				_ragdoll.shatter()
			return true
	var damage_percent: float = damage / _config.max_health * 100.0 if _config.max_health > 0.0 else 0.0
	current_health -= minf(current_health, damage)
	if current_health <= 0.0:
		_die()
		return true
	# Original rule: a single heavy hit knocks down for a time that grows with its damage.
	var knockout: float = _config.knockout_seconds(damage_percent)
	if knockout > 0.0 and _has_ragdoll():
		_ragdoll.knock_down(knockout)
	if knockout > 0.0:
		pass  # This hit already set the knockdown time; stun does not extend it again.
	elif _has_ragdoll() and _ragdoll.is_ragdolled():
		if stun_amount > 0.0 and _stun_threshold > 0.0:
			_ragdoll.interrupt_recovery(minf(stun_amount, _stun_threshold) / _stun_threshold)
	else:
		# Bound the addition before computing it so extreme values cannot overflow.
		current_stun += minf(stun_amount, _stun_threshold - current_stun)
		if stun_amount > 0.0:
			_since_stun = 0.0
		if current_stun >= _stun_threshold and _has_ragdoll():
			_ragdoll.knock_down()
	return true


## Full health from the character config.
func max_health() -> float:
	return _config.max_health if is_instance_valid(_config) else 0.0


func heal(amount: float) -> void:
	if is_dead or not is_finite(amount) or amount <= 0.0:
		return
	current_health = minf(_config.max_health, current_health + amount)


## Immediate death that ignores protection (curse blasts, scripted kills).
func kill() -> void:
	if not is_dead and _actor_is_live():
		_die()


## A fast object struck this character's head; relative_speed is in m/s.
func apply_impact(relative_speed: float) -> bool:
	return apply_impact_intensity(_config.impact_intensity(relative_speed))


## Original _hit_self: an impact of `intensity` (a bomb on the head, or the head slamming into the
## ground or a wall) costs 5% of health per point and knocks out for 0.146 s per point, up to 1.6 s.
func apply_impact_intensity(intensity: float) -> bool:
	if is_dead or not _actor_is_live() or is_invincible():
		return false
	if not is_finite(intensity) or intensity <= 0.0:
		return false
	var damage: float = _config.max_health * _config.impact_damage_percent_per_intensity * intensity / 100.0
	if _usable_status():
		damage = _status.absorb_damage(damage)
	if damage >= current_health and current_health > 0.0:
		# The original rarely lets a fall alone kill: a lethal impact is softened.
		damage = maxf(damage - _config.max_health * IMPACT_LETHAL_RELIEF_PERCENT / 100.0,
			current_health - _config.max_health * IMPACT_LETHAL_LEFT_PERCENT / 100.0)
	current_health -= clampf(damage, 0.0, current_health)
	if current_health <= 0.0:
		_die()
		return true
	var seconds: float = minf(intensity * _config.impact_knockout_seconds_per_intensity, IMPACT_MAX_KNOCKOUT_SECONDS)
	if seconds >= _config.min_knockout_seconds and _has_ragdoll():
		_ragdoll.knock_down(seconds)
	return true


func _physics_process(delta: float) -> void:
	if is_dead or not _actor_is_live() or not is_finite(delta) or delta <= 0.0:
		return
	_protection_left = maxf(0.0, _protection_left - minf(delta, MAX_STEP_SECONDS))
	if _has_ragdoll() and _ragdoll.is_ragdolled():
		return
	var step: float = minf(delta, MAX_STEP_SECONDS)
	_since_stun = minf(_since_stun + step, 60.0)
	if _since_stun < _config.stun_decay_delay_seconds:
		return
	var decay_fraction: float = step / maxf(_config.stun_decay_seconds, 0.01)
	current_stun = maxf(0.0, current_stun - _stun_threshold * decay_fraction)


func _on_entity_hit(entity: Node3D, damage: float, stun_amount: float) -> void:
	if is_instance_valid(entity) and entity == _actor:
		var cause: Node3D = EventBus.hit_source
		# Teammates' hits are ignored when the match turns friendly fire off.
		if is_instance_valid(cause) and not TeamManager.damage_allowed(cause, _actor):
			return
		if is_instance_valid(cause) and cause != _actor and damage > 0.0 and not is_dead and not is_invincible():
			_last_attacker = weakref(cause)
		apply_hit(damage, stun_amount)


## The last other character that damaged this one in its current life, or null.
func last_attacker() -> Node3D:
	var attacker: Node3D = _last_attacker.get_ref() as Node3D if _last_attacker != null else null
	return attacker if is_instance_valid(attacker) and attacker.is_inside_tree() else null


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
	if is_instance_valid(_actor):
		EventBus.publish_character_died(_actor, last_attacker())


func _actor_is_live() -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and is_instance_valid(_actor) \
		and _actor.is_inside_tree() and not _actor.is_queued_for_deletion()


func _usable_status() -> bool:
	return is_instance_valid(_status) and _status.is_inside_tree() and not _status.is_queued_for_deletion()


func _has_ragdoll() -> bool:
	return is_instance_valid(_ragdoll) and _ragdoll.is_inside_tree() and not _ragdoll.is_queued_for_deletion()
