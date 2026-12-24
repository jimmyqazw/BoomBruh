class_name StatusLook
extends Node3D
## What a power-up looks like on the character wearing it (T-728): boxing gloves on both hands while the gloves last,
## and a clear purple ball around the body while a shield holds. It only reads the StatusComponent beside it every
## frame, so whatever ends an effect (time, damage, death, a new round) also ends its look, online too.

const GLOVE: PackedScene = preload("res://assets/models/items/boxing_glove/boxing_glove.glb")
const SHIELD: Shader = preload("res://assets/materials/vfx/shield_bubble.gdshader")
const HANDS: Array[int] = [SpazBody.Part.LOWER_ARM_L, SpazBody.Part.LOWER_ARM_R]
## The glove's wrist sits on the middle of the lower arm part, whose hand end is -Z and whose front is +Y while it hangs.
const GLOVE_TURN: Basis = Basis(Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, -1.0), Vector3(0.0, -1.0, 0.0))
const POP_SECONDS: float = 0.18
const BUBBLE_IN: float = 0.25
const BUBBLE_OUT: float = 0.3
const HIT_FADE: float = 4.0
## From the torso to the middle of the ball: the character's own middle.
const BUBBLE_MIDDLE: Vector3 = Vector3(0.0, -0.08, 0.0)
## Under this share of full health the shield is about to run out and flickers.
const BUBBLE_WEAK: float = 0.1
## A drop of this share of full health in one frame is a hit, not the slow loss over time.
const BUBBLE_HIT: float = 0.012

@export_range(0.1, 3.0) var glove_size: float = 1.0
@export_range(0.1, 3.0) var bubble_radius: float = 0.82

var _gloves: MultiMeshInstance3D
var _bubble: MeshInstance3D
var _glove_age: float = 0.0
var _clock: float = 0.0
var _share: float = 0.0
var _bubble_age: float = 0.0
var _bubble_gone: float = BUBBLE_OUT
var _hit: float = 0.0
static var _glove_mesh: Mesh
static var _bubble_mesh: SphereMesh

@onready var _actor: SpazBody = get_parent() as SpazBody
@onready var _status: StatusComponent = get_node_or_null(^"../Status") as StatusComponent
@onready var _health: HealthComponent = get_node_or_null(^"../Health") as HealthComponent


func _ready() -> void:
	top_level = true
	transform = Transform3D.IDENTITY
	process_priority = 1  # After SpazVisual has placed the arms.
	_gloves = MultiMeshInstance3D.new()
	_gloves.name = &"Gloves"
	_gloves.multimesh = MultiMesh.new()
	_gloves.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	_gloves.multimesh.mesh = _glove()
	_gloves.multimesh.instance_count = HANDS.size()
	_gloves.visible = false
	add_child(_gloves)
	_bubble = MeshInstance3D.new()
	_bubble.name = &"Shield"
	_bubble.mesh = _ball()
	_bubble.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bubble.visible = false
	add_child(_bubble)


func gloves_shown() -> bool:
	return _gloves != null and _gloves.visible


func shield_shown() -> bool:
	return _bubble != null and _bubble.visible


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.1) if is_finite(delta) else 0.0
	_clock += dt
	if not is_instance_valid(_actor) or not is_instance_valid(_status) or _actor.visual == null or _actor.parts.is_empty():
		_gloves.visible = false
		_bubble.visible = false
		return
	var seen: bool = _actor.visual.is_visible_in_tree()
	_show_gloves(seen and not _actor.dead and _status.wears_gloves(), dt)
	_show_bubble(seen, dt)


func _show_gloves(on: bool, dt: float) -> void:
	_glove_age = _glove_age + dt if on else 0.0
	# The last seconds blink, faster and faster to the eye than the hurt blink.
	_gloves.visible = on and not (_status.gloves_ending() and fmod(_clock, 0.24) < 0.09)
	if not _gloves.visible or _actor.visual.hold:
		return
	for index: int in HANDS.size():
		var hand: Transform3D = glove_at(index)
		if hand.is_finite():
			_gloves.multimesh.set_instance_transform(index, hand)


## Where the left (0) or right (1) glove is drawn. A stretched arm carries it further out, but does not stretch it.
func glove_at(index: int) -> Transform3D:
	var arm: Transform3D = _actor.visual.drawn(HANDS[index])
	if not arm.is_finite() or is_zero_approx(arm.basis.determinant()):
		return Transform3D(Basis.IDENTITY, Vector3.INF)
	var size: float = glove_size * _pop(_glove_age / POP_SECONDS)
	return Transform3D(arm.basis.orthonormalized() * GLOVE_TURN * Basis.from_scale(Vector3.ONE * size), arm.origin)


func _show_bubble(seen: bool, dt: float) -> void:
	var full: float = _health.max_health() if is_instance_valid(_health) else 0.0
	var share: float = _status.shield_points() / full if full > 0.0 and not _actor.dead else 0.0
	if share > 0.0:
		_bubble_age = _bubble_age + dt if _share > 0.0 else 0.0
		_bubble_gone = 0.0
		if _share - share > BUBBLE_HIT:
			_hit = 1.0
	else:
		_bubble_gone = minf(_bubble_gone + dt, BUBBLE_OUT)
	_share = share
	_hit = maxf(0.0, _hit - HIT_FADE * dt)
	_bubble.visible = seen and _bubble_gone < BUBBLE_OUT
	if not _bubble.visible:
		return
	var middle: Vector3 = _actor.visual.drawn(SpazBody.Part.TORSO).origin + BUBBLE_MIDDLE
	if middle.is_finite():
		_bubble.global_position = middle
	# Swells up around the character; at the end it bursts outward while it fades.
	var out: float = _bubble_gone / BUBBLE_OUT
	_bubble.scale = Vector3.ONE * maxf(bubble_radius * _pop(_bubble_age / BUBBLE_IN) * (1.0 + 0.25 * out + 0.05 * _hit), 0.01)
	var weak: bool = share > 0.0 and share < BUBBLE_WEAK and fmod(_clock, 0.3) < 0.12
	_bubble.set_instance_shader_parameter(&"strength", (1.0 - out) * (0.45 if weak else 1.0))
	_bubble.set_instance_shader_parameter(&"hit", maxf(_hit, 1.0 - out if out > 0.0 else 0.0))


## 0 to 1 with a small overshoot.
static func _pop(t: float) -> float:
	if t >= 1.0:
		return 1.0
	var left: float = clampf(t, 0.0, 1.0) - 1.0
	return maxf(1.0 + 2.7 * left * left * left + 1.7 * left * left, 0.01)


static func _glove() -> Mesh:
	if _glove_mesh == null:
		var model: Node = GLOVE.instantiate()
		var found: Array[Node] = model.find_children("*", "MeshInstance3D", true, false)
		if model is MeshInstance3D:
			found.append(model)
		if not found.is_empty():
			_glove_mesh = (found[0] as MeshInstance3D).mesh.duplicate() as Mesh
			var leather := StandardMaterial3D.new()
			leather.vertex_color_use_as_albedo = true
			leather.roughness = 0.38
			leather.rim_enabled = true
			leather.rim = 0.25
			_glove_mesh.surface_set_material(0, leather)
		model.free()
	return _glove_mesh


static func _ball() -> Mesh:
	if _bubble_mesh == null:
		_bubble_mesh = SphereMesh.new()
		_bubble_mesh.radius = 1.0
		_bubble_mesh.height = 2.0
		_bubble_mesh.radial_segments = 32
		_bubble_mesh.rings = 16
		var skin := ShaderMaterial.new()
		skin.shader = SHIELD
		skin.render_priority = 1
		_bubble_mesh.material = skin
	return _bubble_mesh
