class_name NetPuppet
extends SpazBody
## A character on a player's machine (T-905): looks like any other, but no physics runs in it. Its body parts are
## put where the server says; the drawing code does the rest.

const SCENE: PackedScene = preload("res://scenes/characters/player_graybox.tscn")

var _breath_clock: float = 0.0


static func create(look: PackedScene, color: Color) -> NetPuppet:
	var node: Node = SCENE.instantiate()
	for part: String in ["Movement", "Ragdoll", "Punch", "Carry"]:
		node.get_node(NodePath(part)).free()
	node.get_node(^"Status").set_script(load("res://scripts/net/net_status.gd"))
	node.set_script(load("res://scripts/net/net_puppet.gd"))
	var puppet: NetPuppet = node as NetPuppet
	puppet.model = look
	puppet.body_color = color
	return puppet


func _ready() -> void:
	super()
	var health: HealthComponent = get_node(^"Health") as HealthComponent
	# Only a place to read the health from: hits are the server's business.
	health.set_physics_process(false)
	EventBus.entity_hit.disconnect(health._on_entity_hit)
	EventBus.entity_fell_out.disconnect(health._on_entity_fell_out)


## No joints and nothing to bump into: the parts are only markers for the drawing.
func _build_joints() -> void:
	for part: RigidBody3D in parts:
		part.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
		part.freeze = true
		part.collision_layer = 0
		part.collision_mask = 0


func _physics_process(delta: float) -> void:
	_clock += delta
	_update_hurt_glow()
	if visual != null:
		visual.set_dead_look(dead_age if dead else -1.0, frozen)


## Stands between two states, `blend` 0..1.
func pose(from: NetProtocol.Character, to: NetProtocol.Character, blend: float, delta: float) -> void:
	if parts.size() != NetProtocol.PARTS:
		return
	var jumped: bool = from.poses[Part.TORSO].origin.distance_squared_to(to.poses[Part.TORSO].origin) > 9.0
	for index: int in parts.size():
		parts[index].global_transform = to.poses[index] if jumped else from.poses[index].interpolate_with(to.poses[index], blend)
	dead = to.flags & NetProtocol.DEAD != 0
	frozen = to.flags & NetProtocol.FROZEN != 0
	dead_age = lerpf(from.dead_age, to.dead_age, blend) if dead else 0.0
	var health: HealthComponent = get_node(^"Health") as HealthComponent
	health.current_health = to.health * health.max_health()
	health.is_dead = dead or to.health <= 0.0
	(get_node(^"Status") as NetStatus).show_state(to.shield * health.max_health(), to.curse)
	var torso_at: Transform3D = parts[Part.TORSO].global_transform
	var ahead: Vector3 = Vector3(-torso_at.basis.z.x, 0.0, -torso_at.basis.z.z)
	global_transform = Transform3D(Basis.looking_at(ahead.normalized(), Vector3.UP) if ahead.length_squared() > 0.04 else global_basis, torso_at.origin)
	var still: bool = not dead and from.poses[Part.TORSO].origin.distance_to(to.poses[Part.TORSO].origin) < 0.004
	_breath_clock = fposmod(_breath_clock + config.breath_rate * delta, TAU) if still else 0.0
	if visual != null:
		visual.swell = sin(_breath_clock) * config.breath_swell


## The hands close round the held character's part or flag; null or anything else lets go.
func grip(body: RigidBody3D) -> void:
	if visual == null:
		return
	var width: float = _grip_width(body) if body != null else 0.0
	visual.grip_body = body if width > 0.0 else null
	visual.grip_width = width
	if width > 0.0:
		visual.grip_at = _grip_at(body)
