class_name BombFuse
extends Node3D
## The burning fuse of a bomb model: the cord burns down from its tip with a spark on it and reaches
## the cap just as the bomb goes off (the original animates fuse_length 1 -> 0 over the fuse time,
## bomb.py). The cord is part of the model; its material is swapped for one that cuts it back.
## Made by BombBase when the scene sets `fuse_base`; sits at the bomb's origin.

const SHADER: Shader = preload("res://assets/materials/bomb_fuse.gdshader")
const STREAK_SHADER: Shader = preload("res://assets/materials/bomb_spark.gdshader")
const SPARK_COLOR: Color = Color(1.0, 0.75, 0.3)
const POINTS: int = 10
## AudioManager gives every burning fuse in this group its hiss.
const GROUP: StringName = &"burning_fuse"
## The cord is drawn this many times its modelled size (thicker and longer), grown from the cap.
const CORD_SCALE: float = 1.6
## And this many times longer upwards on top of that (PO 2026-12-23: a longer fuse).
const CORD_STRETCH: float = 1.9
## Spark glow width (m).
const GLOW_SIZE: float = 0.34
## Length of a fresh spark streak (m); it shrinks as the spark cools.
const STREAK_LENGTH: float = 0.16
## A small flickering light the burning tip throws on the bomb and the ground.
const LIGHT_ENERGY: float = 1.6
const LIGHT_RANGE: float = 1.6

## Model-space height where the cord leaves the cap.
var base: float = 0.0
## 1 while whole, 0 when burnt down to the cap.
var fraction: float = 1.0

var _bomb: BombBase
var _skin: ModelSkin
var _meshes: Array[GeometryInstance3D] = []
## The cord from cap to tip, in this node's space, and its length in the shader's measure.
var _path: PackedVector3Array = []
var _length: float = 0.0
var _glow: Sprite3D
var _sparks: CPUParticles3D
var _light: OmniLight3D
var _metal: float = 0.0

static var _materials: Dictionary[Material, ShaderMaterial] = {}
static var _spark_paint: StandardMaterial3D
static var _streak_paint: ShaderMaterial


func _init(bomb: BombBase, skin: ModelSkin, fuse_base: float, shell_metal: float = 0.0) -> void:
	_bomb = bomb
	_skin = skin
	base = fuse_base
	_metal = shell_metal
	name = &"Fuse"
	add_to_group(GROUP)


func _ready() -> void:
	# A sprite, not a mesh: the bomb's only meshes are its model's (test_m5_models).
	_glow = Sprite3D.new()
	_glow.texture = _paint().albedo_texture
	_glow.pixel_size = GLOW_SIZE / 32.0
	_glow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_glow.material_override = _paint()
	_glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_glow)
	# A fierce spray: many small hot sparks thrown fast in all directions, shrinking as they cool.
	_sparks = CPUParticles3D.new()
	_sparks.amount = 72
	_sparks.lifetime = 0.38
	_sparks.explosiveness = 0.0
	_sparks.randomness = 0.6
	_sparks.local_coords = false
	_sparks.particle_flag_align_y = true
	_sparks.direction = Vector3.UP
	_sparks.spread = 110.0
	_sparks.initial_velocity_min = 1.6
	_sparks.initial_velocity_max = 4.8
	_sparks.damping_min = 2.0
	_sparks.damping_max = 5.0
	_sparks.gravity = Vector3(0.0, -6.0, 0.0)
	_sparks.scale_amount_min = 0.25
	_sparks.scale_amount_max = 0.7
	var shrink: Curve = Curve.new()
	shrink.add_point(Vector2(0.0, 1.0))
	shrink.add_point(Vector2(1.0, 0.1))
	_sparks.scale_amount_curve = shrink
	var ramp: Gradient = Gradient.new()
	ramp.set_color(0, Color(1.7, 1.35, 0.7))
	ramp.add_point(0.3, Color(1.4, 0.75, 0.2))
	ramp.set_color(ramp.get_point_count() - 1, Color(1.0, 0.3, 0.04, 0.0))
	_sparks.color_ramp = ramp
	var streak: QuadMesh = QuadMesh.new()
	streak.size = Vector2(1.0, STREAK_LENGTH)
	streak.center_offset = Vector3(0.0, -STREAK_LENGTH * 0.5, 0.0)
	if _streak_paint == null:
		_streak_paint = ShaderMaterial.new()
		_streak_paint.shader = STREAK_SHADER
	streak.material = _streak_paint
	_sparks.mesh = streak
	_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_sparks)
	_light = OmniLight3D.new()
	_light.light_color = Color(1.0, 0.62, 0.25)
	_light.light_energy = LIGHT_ENERGY
	_light.omni_range = LIGHT_RANGE
	_light.shadow_enabled = false
	add_child(_light)
	if is_instance_valid(_skin):
		_skin.shown.connect(_dress)
	_dress()


## Takes the model's meshes again (after a ModelQuality change) and finds its cord.
func _dress() -> void:
	_meshes.clear()
	_path = PackedVector3Array()
	_length = 0.0
	if not is_instance_valid(_skin) or not _skin.has_model():
		_show(false)
		return
	var bins: Array[Vector3] = []
	var counts: Array[int] = []
	bins.resize(POINTS)
	counts.resize(POINTS)
	var found: Array[Array] = []
	for node: Node in _skin.find_children("*", "MeshInstance3D", true, false):
		var mesh_node: MeshInstance3D = node as MeshInstance3D
		if mesh_node.mesh == null:
			continue
		var place: Transform3D = _from_skin(mesh_node)
		for surface: int in mesh_node.mesh.get_surface_count():
			var source: Material = mesh_node.get_active_material(surface)
			if source is StandardMaterial3D:
				mesh_node.set_surface_override_material(surface, _material(source as StandardMaterial3D, _metal))
			for at: Vector3 in mesh_node.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
				if at.y > base and absf(at.z) < 0.05:
					var along: float = at.y - base + maxf(at.x, 0.0)
					_length = maxf(_length, along)
					var root: Vector3 = Vector3(0.0, base, 0.0)
					var off: Vector3 = (at - root) * CORD_SCALE
					off.y *= CORD_STRETCH
					found.append([along, place * (root + off)])
		mesh_node.set_instance_shader_parameter(&"fuse_base", base)
		mesh_node.set_instance_shader_parameter(&"fuse_scale", CORD_SCALE)
		mesh_node.set_instance_shader_parameter(&"fuse_stretch", CORD_STRETCH)
		mesh_node.set_instance_shader_parameter(&"fuse_left", 100.0)
		_meshes.append(mesh_node)
	if _length <= 0.0:
		_show(false)
		return
	for entry: Array in found:
		var slot: int = mini(floori(float(entry[0]) / _length * POINTS), POINTS - 1)
		bins[slot] += entry[1] as Vector3
		counts[slot] += 1
	var rest: Transform3D = _skin.transform
	for slot: int in POINTS:
		if counts[slot] > 0:
			_path.append(rest * (bins[slot] / counts[slot]))
	_burn()


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_bomb) or _length <= 0.0:
		return
	# The bomb counted its fuse down already this step: burn so the cord ends when the fuse does,
	# also after a nearby blast cut the fuse short.
	var left: float = _bomb.get_fuse_time_left()
	if left <= 0.0:
		fraction = 0.0
	elif is_finite(delta) and delta > 0.0:
		fraction *= left / (left + delta)
	_burn()


func _process(_delta: float) -> void:
	if _glow.visible:
		var flicker: float = randf_range(0.6, 1.5)
		_glow.scale = Vector3.ONE * flicker
		_light.light_energy = LIGHT_ENERGY * randf_range(0.55, 1.3)


func _burn() -> void:
	var left: float = fraction * _length
	for mesh_node: GeometryInstance3D in _meshes:
		if is_instance_valid(mesh_node):
			mesh_node.set_instance_shader_parameter(&"fuse_left", left)
	var burning: bool = fraction > 0.0 and _path.size() > 1
	_show(burning)
	if burning:
		var at: float = fraction * (_path.size() - 1)
		var index: int = mini(floori(at), _path.size() - 2)
		var tip: Vector3 = _path[index].lerp(_path[index + 1], at - index)
		_glow.position = tip
		_sparks.position = tip
		_light.position = tip


## Whether the cord still burns (for its sound; also without a model to show it on).
func is_burning() -> bool:
	return is_instance_valid(_bomb) and not _bomb.is_queued_for_deletion() and _bomb.get_fuse_time_left() > 0.0


## Where the spark is now, in the bomb's space (for tests).
func spark_position() -> Vector3:
	return _glow.position


func _show(on: bool) -> void:
	if _glow.visible != on:
		_glow.visible = on
		_sparks.emitting = on
		_light.visible = on


func _from_skin(node: Node3D) -> Transform3D:
	var place: Transform3D = Transform3D.IDENTITY
	var walk: Node = node
	while walk != null and walk != _skin:
		if walk is Node3D:
			place = (walk as Node3D).transform * place
		walk = walk.get_parent()
	return place


static func _material(source: StandardMaterial3D, metal: float = 0.0) -> ShaderMaterial:
	if _materials.has(source):
		return _materials[source]
	var paint: ShaderMaterial = ShaderMaterial.new()
	paint.shader = SHADER
	paint.set_shader_parameter(&"shell_metal", clampf(metal, 0.0, 1.0))
	paint.set_shader_parameter(&"albedo_color", source.albedo_color)
	if source.albedo_texture != null:
		paint.set_shader_parameter(&"albedo_tex", source.albedo_texture)
	paint.set_shader_parameter(&"use_normal", source.normal_enabled and source.normal_texture != null)
	if source.normal_texture != null:
		paint.set_shader_parameter(&"normal_tex", source.normal_texture)
	paint.set_shader_parameter(&"normal_scale", source.normal_scale)
	paint.set_shader_parameter(&"roughness", source.roughness)
	if source.roughness_texture != null:
		paint.set_shader_parameter(&"roughness_tex", source.roughness_texture)
		paint.set_shader_parameter(&"roughness_channel", _channel(source.roughness_texture_channel))
	paint.set_shader_parameter(&"metallic", source.metallic)
	if source.metallic_texture != null:
		paint.set_shader_parameter(&"metallic_tex", source.metallic_texture)
		paint.set_shader_parameter(&"metallic_channel", _channel(source.metallic_texture_channel))
	paint.set_shader_parameter(&"specular", source.metallic_specular)
	_materials[source] = paint
	return paint


static func _channel(channel: BaseMaterial3D.TextureChannel) -> Vector4:
	var pick: Vector4 = Vector4.ZERO
	pick[clampi(channel, 0, 3)] = 1.0
	return pick


static func _paint() -> StandardMaterial3D:
	if _spark_paint == null:
		_spark_paint = StandardMaterial3D.new()
		_spark_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_spark_paint.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		_spark_paint.billboard_keep_scale = true
		_spark_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_spark_paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_spark_paint.vertex_color_use_as_albedo = true
		_spark_paint.albedo_color = SPARK_COLOR
		var glow: GradientTexture2D = GradientTexture2D.new()
		glow.fill = GradientTexture2D.FILL_RADIAL
		glow.fill_from = Vector2(0.5, 0.5)
		glow.fill_to = Vector2(1.0, 0.5)
		var fade: Gradient = Gradient.new()
		fade.set_color(0, Color(1.0, 1.0, 1.0, 1.0))
		fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
		glow.gradient = fade
		glow.width = 32
		glow.height = 32
		_spark_paint.albedo_texture = glow
	return _spark_paint
