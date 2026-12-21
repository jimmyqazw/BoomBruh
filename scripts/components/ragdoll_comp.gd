class_name RagdollComponent
extends Node
## Knockdown state of a SpazBody. The body is always physical: going down only switches its muscles
## off (balance, stand joint and ball), and they come back when the knockout runs out.

signal recovered

@onready var _actor: SpazBody = get_parent() as SpazBody

var _recovery_seconds: float = 1.0
var _down: bool = false


func configure(config: CharacterConfig) -> void:
	if is_instance_valid(config) and config.is_valid():
		_recovery_seconds = config.ragdoll_recovery_seconds


func is_ragdolled() -> bool:
	return _down


## The body others grab and push.
func get_physics_body() -> RigidBody3D:
	return _actor.torso() if _usable(_actor) else null


func set_carried(carried: bool) -> bool:
	if not _usable(_actor) or (carried and _actor.dead):
		return false
	_actor.carried = carried
	if carried:
		# The only effect of a pickup in the original (spaz_node.cc:1671): the balance drops to zero
		# and then comes back as usual. The held character is not knocked out and keeps its hands, so
		# two characters holding each other get back up.
		_actor.balance = 0.0
	return true


func is_carried() -> bool:
	return _usable(_actor) and _actor.carried


## Hands disabled: knocked out. Being carried does not count (spaz_node.cc:1671).
func is_out() -> bool:
	return _down


## Down and still out cold.
func is_knocked_out() -> bool:
	return _usable(_actor) and _actor.is_knocked_out()


## seconds < 0 uses the configured recovery time. Repeated calls keep the longer time.
func knock_down(seconds: float = -1.0) -> void:
	if not _usable(_actor):
		return
	var duration: float = seconds if is_finite(seconds) and seconds >= 0.0 else _recovery_seconds
	if duration <= 0.0:
		return
	_actor.knock_out(duration)
	_down = true


## Frozen characters break apart: joints release and the parts scatter (ice shatter).
func shatter(speed: float = 3.0) -> void:
	prevent_recovery()
	if not _usable(_actor) or _actor.parts.is_empty():
		return
	_actor.break_apart()
	var center: Vector3 = _actor.torso().global_position
	var strength: float = clampf(speed, 0.0, _actor.config.max_speed) if is_finite(speed) else 0.0
	for index: int in _actor.parts.size():
		var outward: Vector3 = _actor.parts[index].global_position - center
		outward.y = maxf(outward.y, 0.0) + 0.6
		_actor.apply_part_velocity(index, outward.normalized() * strength)


## Gives the whole body one velocity, e.g. when a carried character is thrown.
func set_rig_velocity(velocity: Vector3) -> void:
	if _usable(_actor):
		_actor.velocity = velocity


func interrupt_recovery(stun_fraction: float) -> void:
	if _down and is_finite(stun_fraction) and stun_fraction > 0.0:
		knock_down(_recovery_seconds * minf(1.0, stun_fraction))


func prevent_recovery() -> void:
	_down = true
	if _usable(_actor):
		_actor.dead = true


func _physics_process(_delta: float) -> void:
	if _down and _usable(_actor) and not _actor.is_knocked_out():
		_down = false
		recovered.emit()


func _usable(node: Node) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()
