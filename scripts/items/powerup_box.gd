class_name PowerupBox
extends RigidBody3D
## A dropped powerup box: bounces when it lands, flashes from 5.5 s, shrinks away at 7 s.
## The first living character that touches it receives the powerup through EventBus.
## Punches leave it alone; blasts and other hits destroy it.

signal consumed(box: PowerupBox, entity: Node3D)
signal expired(box: PowerupBox)

const SHRINK_SECONDS: float = 0.1

@export var powerup: PowerupResource
@export var flash_at_seconds: float = 5.5
@export var lifetime_seconds: float = 7.0

var _age: float = 0.0
var _done: bool = false

@onready var _mesh: MeshInstance3D = get_node_or_null("BodyMesh") as MeshInstance3D
@onready var _pickup: Area3D = get_node_or_null("Pickup") as Area3D


func _ready() -> void:
	if is_instance_valid(_pickup):
		_pickup.body_entered.connect(_on_body_entered)
	EventBus.entity_hit.connect(_on_hit)
	_tint()


func age() -> float:
	return _age


func is_flashing() -> bool:
	return _age >= flash_at_seconds and not _done


func _physics_process(delta: float) -> void:
	if _done or not is_finite(delta) or delta <= 0.0:
		return
	_age += minf(delta, 0.1)
	var life: float = maxf(lifetime_seconds, 0.0) if is_finite(lifetime_seconds) else 7.0
	if is_instance_valid(_mesh):
		if _age >= life:
			var shrink: float = clampf(1.0 - (_age - life) / SHRINK_SECONDS, 0.0, 1.0)
			_mesh.scale = Vector3.ONE * maxf(shrink, 0.01)
		elif _age >= flash_at_seconds:
			_mesh.visible = int(_age * 8.0) % 2 == 0
	if _age >= life + SHRINK_SECONDS:
		_done = true
		expired.emit(self)
		queue_free()


func _on_body_entered(body: Node) -> void:
	if _done or _age >= lifetime_seconds or not is_instance_valid(powerup):
		return
	var actor: CharacterBody3D = body as CharacterBody3D
	if not is_instance_valid(actor) or not actor.is_inside_tree():
		return
	var health: HealthComponent = actor.get_node_or_null("Health") as HealthComponent
	if not is_instance_valid(health) or health.is_dead:
		return
	_done = true
	EventBus.publish_powerup_pickup(actor, powerup.powerup_id)
	consumed.emit(self, actor)
	queue_free()


func _on_hit(entity: Node3D, damage: float, _stun: float) -> void:
	if entity == self and not _done and is_finite(damage) and damage > 0.0:
		_done = true
		queue_free()


func _tint() -> void:
	if not is_instance_valid(_mesh) or not is_instance_valid(powerup):
		return
	var colors: Dictionary = {
		&"triple_bombs": Color(0.95, 0.85, 0.2), &"ice_bombs": Color(0.55, 0.8, 1.0), &"gloves": Color(0.9, 0.25, 0.2),
		&"impact_bombs": Color(0.95, 0.55, 0.15), &"sticky_bombs": Color(0.35, 0.75, 0.3), &"land_mines": Color(0.5, 0.5, 0.45),
		&"shield": Color(0.6, 0.4, 0.95), &"health": Color(0.95, 0.95, 0.95), &"curse": Color(0.2, 0.2, 0.2),
		&"speed": Color(0.3, 0.9, 0.9),
	}
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = colors.get(powerup.powerup_id, Color(0.8, 0.8, 0.8))
	_mesh.material_override = material
