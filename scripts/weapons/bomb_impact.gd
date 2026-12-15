class_name BombImpact
extends BombBase
## Impact bomb: explodes on contact once both sides are older than 0.2 s. A 20 s backup fuse warns
## for its last 1.7 s. Ignores its thrower and the thrower's other impact bombs. Punches set it off.

const MIN_AGE: float = 0.2
const WARNING_SECONDS: float = 1.7

var thrower: Node3D
var _age: float = 0.0
var _chain_left: float = -1.0


func _ready() -> void:
	super._ready()
	body_entered.connect(_on_impact_contact)
	EventBus.entity_hit.connect(_on_hit)


func age() -> float:
	return _age


func is_warning() -> bool:
	return _fuse_remaining <= WARNING_SECONDS


func on_punched() -> void:
	request_explosion()


func _physics_process(delta: float) -> void:
	if is_finite(delta) and delta > 0.0:
		_age = minf(_age + delta, 3600.0)
		if _chain_left > 0.0:
			_chain_left -= delta
			if _chain_left <= 0.0:
				request_explosion()
	if has_meta(&"bombgame_carry_owner"):
		var owner_ref: WeakRef = get_meta(&"bombgame_carry_owner") as WeakRef
		var carrier: Node = owner_ref.get_ref() as Node if is_instance_valid(owner_ref) else null
		thrower = carrier.get_parent() as Node3D if is_instance_valid(carrier) else thrower
	var marker: Node3D = get_node_or_null("FuseMarker") as Node3D
	if is_instance_valid(marker) and is_warning():
		marker.visible = int(_fuse_remaining * 10.0) % 2 == 0
	super._physics_process(delta)


func _on_impact_contact(body: Node) -> void:
	if freeze or has_meta(&"bombgame_carry_owner") or _age < MIN_AGE or not is_instance_valid(body):
		return
	if is_instance_valid(thrower) and body == thrower:
		return
	if body is BombImpact:
		var other: BombImpact = body
		if other.age() < MIN_AGE or (is_instance_valid(thrower) and other.thrower == thrower):
			return
	request_explosion()


## Blasts that reach this bomb set it off after the original 0.1–0.2 s chain delay.
func _on_hit(entity: Node3D, damage: float, _stun: float) -> void:
	if entity == self and _chain_left < 0.0 and _can_explode() and is_finite(damage) and damage > 0.0:
		_chain_left = randf_range(0.1, 0.2)
