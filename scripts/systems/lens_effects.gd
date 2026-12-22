class_name LensEffects
extends CanvasLayer
## What the lens adds on top of the 3D picture (T-7xx look pass): the original's per-map vignette and a
## depth-of-field blur that keeps whatever the camera is following sharp and softens the far
## background. Follows the viewport's current camera; a GroupCamera gives its focus point, any other
## camera focuses where it looks at the ground. ModelQuality LOW turns the blur off (the vignette is
## one cheap multiply and stays).

const SHADER: Shader = preload("res://assets/materials/screen/vignette.gdshader")
## Sharp this far (m) beyond the focus, then soft over `blur_transition`.
@export_range(0.0, 50.0) var blur_margin: float = 6.0
@export_range(0.1, 100.0) var blur_transition: float = 14.0
@export_range(0.0, 1.0) var blur_amount: float = 0.08
@export var blur_enabled: bool = true

var inner: Color = Color.WHITE
var outer: Color = Color.WHITE
var _rect: ColorRect
var _paint: ShaderMaterial
var _attributes: CameraAttributesPractical
var _camera: Camera3D
var _focus_distance: float = 20.0


func _init() -> void:
	name = &"LensEffects"
	layer = -1


func _ready() -> void:
	_paint = ShaderMaterial.new()
	_paint.shader = SHADER
	_rect = ColorRect.new()
	_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _paint
	add_child(_rect)
	_attributes = CameraAttributesPractical.new()
	_attributes.dof_blur_near_enabled = false
	set_vignette(inner, outer)


## The original map's vignette colours (multipliers at the centre and at the corners).
func set_vignette(centre: Color, corners: Color) -> void:
	inner = centre if Vector3(centre.r, centre.g, centre.b).is_finite() else Color.WHITE
	outer = corners if Vector3(corners.r, corners.g, corners.b).is_finite() else Color.WHITE
	if _paint != null:
		_paint.set_shader_parameter(&"inner", Vector3(inner.r, inner.g, inner.b))
		_paint.set_shader_parameter(&"outer", Vector3(outer.r, outer.g, outer.b))


## Whether the far blur is on now.
func blurring() -> bool:
	return _attributes != null and _attributes.dof_blur_far_enabled


## Distance from the camera to the sharp point (m).
func focus_distance() -> float:
	return _focus_distance


func _process(delta: float) -> void:
	var size: Vector2 = get_viewport().get_visible_rect().size
	if _paint != null and size.y > 0.0:
		_paint.set_shader_parameter(&"aspect", size.x / size.y)
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera != _camera:
		if is_instance_valid(_camera) and _camera.attributes == _attributes:
			_camera.attributes = null
		_camera = camera
		if is_instance_valid(_camera) and _camera.attributes == null:
			_camera.attributes = _attributes
	if not is_instance_valid(_camera):
		return
	var on: bool = blur_enabled and ModelQuality.level != ModelQuality.Level.LOW and _camera.attributes == _attributes
	_attributes.dof_blur_far_enabled = on
	if not on:
		return
	var goal: float = _focus_of(_camera)
	if is_finite(goal) and goal > 0.0:
		var rate: float = 1.0 - exp(-6.0 * clampf(delta, 0.0, 0.1)) if is_finite(delta) else 1.0
		_focus_distance = lerpf(_focus_distance, goal, rate)
	_attributes.dof_blur_far_distance = maxf(_focus_distance + blur_margin, 0.1)
	_attributes.dof_blur_far_transition = blur_transition
	_attributes.dof_blur_amount = blur_amount


func _exit_tree() -> void:
	if is_instance_valid(_camera) and _camera.attributes == _attributes:
		_camera.attributes = null
	_camera = null


func _focus_of(camera: Camera3D) -> float:
	var from: Vector3 = camera.global_position
	var group: GroupCamera = camera as GroupCamera
	if group != null:
		return from.distance_to(group.current_focus())
	# Another camera: where its view centre meets the ground plane at the floor height, else 20 m.
	var ahead: Vector3 = -camera.global_basis.z
	if ahead.y < -0.05:
		return clampf(from.y / -ahead.y, 1.0, 200.0)
	return 20.0
