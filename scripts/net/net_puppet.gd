class_name NetPuppet
extends SpazBody
## A character on a player's machine (T-905): looks like any other, but no physics runs in it. Its body parts are
## put where the server says; the drawing code does the rest.

const SCENE: PackedScene = preload("res://scenes/characters/player_graybox.tscn")

## A press shown before the server's answer: the arm goes out, or the trunk ducks, at once and stays there until the
## body itself does it (T-729). Only a look: where the character is and what it hits is the server's.
const OUT_SECONDS: float = 0.06
const BACK_SECONDS: float = 0.07
## After the server's word for a punch, until its own arm is out (FeelConfig.punch_windup_seconds and a little).
const ARM_FOLLOWS: float = 0.1
const DUCK_DEPTH: float = 0.05

## The hand of its last punch: the trail follows it.
var punched_right: bool = true
var _breath_clock: float = 0.0
@onready var _fist: Node3D = get_node(^"Visuals/PunchFist") as Node3D
var _reach_side: Vector2 = Vector2.ZERO
var _reach_share: float = 0.0
var _reach_left: float = 0.0
var _duck_share: float = 0.0
var _duck_left: float = 0.0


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


## Throws out the left (x) and right (y) arm, for `seconds` at most unless the server's word comes (arm_answered).
func throw_out(sides: Vector2, seconds: float) -> void:
	_reach_side = sides
	_reach_left = clampf(seconds, 0.0, 1.0)


## This hand punches now; the trail about to start is on it.
func swing(right: bool) -> void:
	punched_right = right
	_follow_hand()


func _follow_hand() -> void:
	var hand: Transform3D = visual.drawn(Part.LOWER_ARM_R if punched_right else Part.LOWER_ARM_L) if visual != null else Transform3D(Basis.IDENTITY, Vector3.INF)
	if hand.is_finite():
		_fist.global_position = hand * SpazVisual.HAND


## The server swings this arm now.
func arm_answered(right: bool) -> void:
	punched_right = right
	if _reach_left > 0.0:
		_reach_side = Vector2(0.0, 1.0) if right else Vector2(1.0, 0.0)
		_reach_left = ARM_FOLLOWS


## Ducks to jump or to throw.
func duck_down(seconds: float) -> void:
	_duck_left = clampf(seconds, 0.0, 1.0)


func duck_answered() -> void:
	_duck_left = 0.0


func _show_early(delta: float) -> void:
	if dead or frozen:
		_reach_left = 0.0
		_duck_left = 0.0
	_reach_share = move_toward(_reach_share, 1.0 if _reach_left > 0.0 else 0.0, delta / (OUT_SECONDS if _reach_left > 0.0 else BACK_SECONDS))
	_duck_share = move_toward(_duck_share, 1.0 if _duck_left > 0.0 else 0.0, delta / (OUT_SECONDS if _duck_left > 0.0 else BACK_SECONDS))
	_reach_left = maxf(_reach_left - delta, 0.0)
	_duck_left = maxf(_duck_left - delta, 0.0)
	visual.reach = _reach_side * smoothstep(0.0, 1.0, _reach_share)
	visual.duck = DUCK_DEPTH * smoothstep(0.0, 1.0, _duck_share)
	_follow_hand()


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


func _follow_torso() -> void:
	var torso_at: Transform3D = parts[Part.TORSO].global_transform
	var ahead: Vector3 = Vector3(-torso_at.basis.z.x, 0.0, -torso_at.basis.z.z)
	global_transform = Transform3D(Basis.looking_at(ahead.normalized(), Vector3.UP) if ahead.length_squared() > 0.04 else global_basis, torso_at.origin)


## Moves all of it by `by`: takes away the jerk after the way was guessed for a moment (NetClient).
func slide(by: Vector3) -> void:
	for part: RigidBody3D in parts:
		part.global_position += by
	global_position += by


## The own character as NetLead has it, `share` of the way from where the server had it.
func wear(poses: Array[Transform3D], share: float) -> void:
	for index: int in parts.size():
		parts[index].global_transform = poses[index] if share >= 1.0 else parts[index].global_transform.interpolate_with(poses[index], share)
	_follow_torso()


## Stands between two states, `blend` 0..1, or a little more: the next one is late and the way is guessed.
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
	(get_node(^"Status") as NetStatus).show_state(to.shield * health.max_health(), to.curse,
		to.flags & NetProtocol.GLOVES != 0, to.flags & NetProtocol.GLOVES_ENDING != 0, to.flags & NetProtocol.FAST != 0)
	_follow_torso()
	var still: bool = not dead and from.poses[Part.TORSO].origin.distance_to(to.poses[Part.TORSO].origin) < 0.004
	_breath_clock = fposmod(_breath_clock + config.breath_rate * delta, TAU) if still else 0.0
	if visual != null:
		visual.live = true
		visual.swell = sin(_breath_clock) * config.breath_swell
		_show_early(delta)


## The hands close round the held character's part or flag; null or anything else lets go.
func grip(body: RigidBody3D) -> void:
	if visual == null:
		return
	var width: float = _grip_width(body) if body != null else 0.0
	visual.grip_body = body if width > 0.0 else null
	visual.grip_width = width
	if width > 0.0:
		visual.grip_at = _grip_at(body)
