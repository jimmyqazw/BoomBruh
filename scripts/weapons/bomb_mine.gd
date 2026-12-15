class_name BombMine
extends BombBase
## Land mine: no fuse. Starts arming 1.25 s after it leaves a hand and becomes live 0.25 s later.
## A live mine goes off when a player or loose object touches its sensor (other mines do not count).
## Punches and blasts set it off at any time (blasts after the original 0.1–0.2 s chain delay).

const ARM_DELAY: float = 1.25
const LIVE_DELAY: float = 0.25
const MIN_AGE: float = 0.2

var _since_release: float = 0.0
var _armed: bool = false
var _chain_left: float = -1.0

@onready var _sensor: Area3D = get_node_or_null("Sensor") as Area3D


func _ready() -> void:
	super._ready()
	_fuse_remaining = INF
	EventBus.entity_hit.connect(_on_hit)
	if is_instance_valid(_sensor):
		_sensor.monitoring = false
		_sensor.body_entered.connect(_on_sensor_entered)


func is_armed() -> bool:
	return _armed


func is_arming() -> bool:
	return not _armed and _since_release >= ARM_DELAY


func on_punched() -> void:
	request_explosion()


func _physics_process(delta: float) -> void:
	if is_finite(delta) and delta > 0.0:
		if _chain_left > 0.0:
			_chain_left -= delta
			if _chain_left <= 0.0:
				request_explosion()
		if has_meta(&"bombgame_carry_owner"):
			_since_release = 0.0
		elif not _armed:
			_since_release = minf(_since_release + delta, 3600.0)
			if _since_release >= ARM_DELAY + LIVE_DELAY:
				_armed = true
				if is_instance_valid(_sensor):
					_sensor.set_deferred(&"monitoring", true)
	var marker: Node3D = get_node_or_null("FuseMarker") as Node3D
	if is_instance_valid(marker):
		marker.visible = _armed or (is_arming() and int(_since_release * 10.0) % 2 == 0) or not is_arming()
	super._physics_process(delta)


func _on_sensor_entered(body: Node) -> void:
	if not _armed or has_meta(&"bombgame_carry_owner") or not is_instance_valid(body) or body == self:
		return
	if body is BombMine or body is StaticBody3D:
		return
	request_explosion()


func _on_hit(entity: Node3D, damage: float, _stun: float) -> void:
	if entity == self and _chain_left < 0.0 and _can_explode() and is_finite(damage) and damage > 0.0:
		_chain_left = randf_range(0.1, 0.2)
