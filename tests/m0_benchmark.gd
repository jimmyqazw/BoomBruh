extends Node3D
## Eight awake Jolt bodies with visible geometry for the M0 Mobile benchmark.

const THEME = preload("res://scripts/resources/theme_config.gd")
const DEFAULT_THEME: THEME = preload("res://config/theme_config.tres")
const BODY_COUNT: int = 8

var _meshes: Array[MeshInstance3D] = []

@onready var _lighting: WorldEnvironment = $Lighting
@onready var _key_light: DirectionalLight3D = $KeyLight


func _ready() -> void:
	var shape: SphereShape3D = SphereShape3D.new()
	shape.radius = 0.225
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = shape.radius
	mesh.height = shape.radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	for index: int in range(BODY_COUNT):
		var body: RigidBody3D = RigidBody3D.new()
		body.position = Vector3(float(index) - 3.5, 1.0 + float(index) * 0.2, 0.0)
		body.collision_layer = 1 << 2
		body.collision_mask = 1
		body.can_sleep = false
		var collision: CollisionShape3D = CollisionShape3D.new()
		collision.shape = shape
		body.add_child(collision)
		var instance: MeshInstance3D = MeshInstance3D.new()
		instance.mesh = mesh
		body.add_child(instance)
		_meshes.append(instance)
		add_child(body)
	apply_theme(DEFAULT_THEME)


func apply_theme(theme: THEME) -> bool:
	if theme == null or not theme.is_valid() or not is_node_ready():
		return false
	if not is_instance_valid(_lighting) or not _lighting.is_inside_tree():
		return false
	if not is_instance_valid(_key_light) or not _key_light.is_inside_tree():
		return false
	var environment: Environment = theme.environment
	if environment == null:
		environment = Environment.new()
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.ambient_light_color = theme.ambient_color
	_lighting.environment = environment
	_key_light.light_color = theme.key_light_color
	_key_light.light_energy = theme.key_light_energy
	var material: Material = theme.character_material
	if material == null:
		var palette_material: StandardMaterial3D = StandardMaterial3D.new()
		palette_material.albedo_color = theme.primary_color
		material = palette_material
	for instance: MeshInstance3D in _meshes:
		if is_instance_valid(instance) and instance.is_inside_tree():
			instance.material_override = material
	return true
