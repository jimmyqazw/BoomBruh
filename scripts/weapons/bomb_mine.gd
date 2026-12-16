class_name BombMine
extends BombBase
## Land mine: no fuse. Starts arming 1.25 s after it leaves a hand and becomes live 0.25 s later.
## A live mine goes off when a player or loose object touches its sensor (other mines do not count).
## Punches and blasts set it off at any time (blasts after the original 0.1–0.2 s chain delay).

const ARM_DELAY: float = 1.25
const LIVE_DELAY: float = 0.25
const MIN_AGE: float = 0.2
## Kick speed (m/s) → speed a character keeps. The original mine kick is a one-step spike that
## its ragdoll sheds at once (56 → 7 m/s within 24 ms at 10% of the radius), so a close mine
## throws a target about 2.6 m high, not 20 m. Points are set so the project's ragdoll reaches the
## original apex at 10% and 25% of the radius (T-298); kicks up to 50% are kept whole.
const KICK_CURVE: PackedVector2Array = [
	Vector2(0.0, 0.0), Vector2(16.8, 16.8), Vector2(35.0, 16.0), Vector2(51.4, 12.6)]

var _since_release: float = 0.0
var _armed: bool = false

@onready var _sensor: Area3D = get_node_or_null("Sensor") as Area3D


func _ready() -> void:
	super._ready()
	_fuse_remaining = INF
	if is_instance_valid(_sensor):
		_sensor.monitoring = false
		_sensor.body_entered.connect(_on_sensor_entered)


func _character_kick(kick: Vector3) -> Vector3:
	if not kick.is_finite():
		return Vector3.ZERO
	var speed: float = kick.length()
	if speed <= 0.0:
		return Vector3.ZERO
	var kept: float = KICK_CURVE[KICK_CURVE.size() - 1].y
	for i: int in range(1, KICK_CURVE.size()):
		var a: Vector2 = KICK_CURVE[i - 1]
		var b: Vector2 = KICK_CURVE[i]
		if speed <= b.x:
			kept = lerpf(a.y, b.y, (speed - a.x) / maxf(b.x - a.x, 0.001))
			break
	return kick * (kept / speed)


func is_armed() -> bool:
	return _armed


func is_arming() -> bool:
	return not _armed and _since_release >= ARM_DELAY


func on_punched() -> void:
	request_explosion()


func _physics_process(delta: float) -> void:
	if is_finite(delta) and delta > 0.0:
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

