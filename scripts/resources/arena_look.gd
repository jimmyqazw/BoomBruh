class_name ArenaLook
extends Resource
## Light, background and fog of an arena (config/arena_looks/<arena>.tres). Bright enough on the ground that dark
## characters and bombs stay easy to see, calmer behind it.

const FOLDER: String = "res://config/arena_looks/%s.tres"

@export var background: Color = Color(0.28, 0.28, 0.28)
@export var fog: Color = Color(0.34, 0.34, 0.34)
@export var sun: Color = Color(1.0, 0.92, 0.80)
@export var ambient: Color = Color(0.70, 0.72, 0.78)
@export var sun_energy: float = 1.6
@export var ambient_energy: float = 0.78
@export var fog_begin: float = 28.0
@export var fog_end: float = 75.0


## The arena's look, or null for one without (the training platform).
static func of(arena_id: StringName) -> ArenaLook:
	var file: String = FOLDER % arena_id
	return load(file) as ArenaLook if ResourceLoader.exists(file) else null


func is_valid() -> bool:
	for color: Color in [background, fog, sun, ambient]:
		if not Vector4(color.r, color.g, color.b, color.a).is_finite():
			return false
	return is_finite(sun_energy) and sun_energy >= 0.0 and is_finite(ambient_energy) and ambient_energy >= 0.0 \
		and is_finite(fog_begin) and is_finite(fog_end) and fog_begin >= 0.0 and fog_end > fog_begin


func apply(environment: Environment, light: DirectionalLight3D) -> void:
	if not is_valid():
		return
	if environment != null:
		environment.background_mode = Environment.BG_COLOR
		environment.background_color = background
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		environment.ambient_light_color = ambient
		environment.ambient_light_energy = ambient_energy
		environment.tonemap_mode = Environment.TONE_MAPPER_ACES
		environment.tonemap_white = 6.0
		environment.fog_enabled = true
		environment.fog_mode = Environment.FOG_MODE_DEPTH
		environment.fog_density = 1.0
		environment.fog_sky_affect = 0.0
		environment.fog_light_color = fog
		environment.fog_depth_begin = fog_begin
		environment.fog_depth_end = fog_end
	if is_instance_valid(light):
		light.light_color = sun
		light.light_energy = sun_energy
		light.rotation_degrees = Vector3(-52.0, 32.0, 0.0)
		light.shadow_enabled = true
		light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		light.directional_shadow_max_distance = 60.0
