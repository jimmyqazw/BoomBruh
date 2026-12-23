class_name ArenaLook
extends Resource
## Light, background and fog of an arena (config/arena_looks/<arena>.tres). Bright enough on the ground that dark
## characters and bombs stay easy to see, calmer behind it.
## Like the original maps (maps.py: ambient_color, vignette_inner / vignette_outer) the ambient light
## comes from a cool sky above and a warm ground below, the screen edges darken, and the sun's
## shadows are soft. Bright things (blasts, fuse sparks) glow a little.

const FOLDER: String = "res://config/arena_looks/%s.tres"

@export var background: Color = Color(0.28, 0.28, 0.28)
@export var fog: Color = Color(0.34, 0.34, 0.34)
@export var sun: Color = Color(1.0, 0.92, 0.80)
@export var ambient: Color = Color(0.70, 0.72, 0.78)
@export var sun_energy: float = 1.6
@export var ambient_energy: float = 0.78
@export var fog_begin: float = 28.0
@export var fog_end: float = 75.0
## Ambient light from above and from below (sides blend between them).
@export var sky_light: Color = Color(0.74, 0.78, 0.9)
@export var ground_light: Color = Color(0.62, 0.55, 0.48)
## The original map's vignette: picture multiplier in the middle and at the corners.
@export var vignette_inner: Color = Color(0.95, 0.95, 0.93)
@export var vignette_outer: Color = Color(0.63, 0.65, 0.7)
## Shadow edge softness (DirectionalLight3D.shadow_blur) and glow strength (0 = none).
@export_range(0.0, 8.0) var shadow_softness: float = 2.0
@export_range(0.0, 4.0) var glow: float = 0.5


## The arena's look, or null for one without (the training platform).
static func of(arena_id: StringName) -> ArenaLook:
	var file: String = FOLDER % arena_id
	return load(file) as ArenaLook if ResourceLoader.exists(file) else null


func is_valid() -> bool:
	for color: Color in [background, fog, sun, ambient, sky_light, ground_light, vignette_inner, vignette_outer]:
		if not Vector4(color.r, color.g, color.b, color.a).is_finite():
			return false
	return is_finite(sun_energy) and sun_energy >= 0.0 and is_finite(ambient_energy) and ambient_energy >= 0.0 \
		and is_finite(fog_begin) and is_finite(fog_end) and fog_begin >= 0.0 and fog_end > fog_begin \
		and is_finite(shadow_softness) and shadow_softness >= 0.0 and is_finite(glow) and glow >= 0.0


## Sets up the world's environment, its sun and, when given, the lens (vignette).
func apply(environment: Environment, light: DirectionalLight3D, lens: LensEffects = null) -> void:
	if not is_valid():
		return
	if environment != null:
		environment.background_mode = Environment.BG_COLOR
		environment.background_color = background
		# Ambient from a sky that is never drawn (the background stays a flat colour): cool from
		# above, warm from below, so shaded sides of characters keep their shape.
		var sky_paint := ProceduralSkyMaterial.new()
		sky_paint.sky_top_color = sky_light
		sky_paint.sky_horizon_color = sky_light.lerp(ground_light, 0.5)
		sky_paint.ground_horizon_color = sky_light.lerp(ground_light, 0.5)
		sky_paint.ground_bottom_color = ground_light
		sky_paint.sun_angle_max = 0.0
		var sky := Sky.new()
		sky.sky_material = sky_paint
		environment.sky = sky
		environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		environment.ambient_light_color = ambient
		environment.ambient_light_sky_contribution = 1.0
		environment.ambient_light_energy = ambient_energy
		environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		environment.glow_enabled = glow > 0.0
		environment.glow_intensity = glow
		environment.glow_strength = 1.0
		environment.glow_bloom = 0.0
		environment.glow_hdr_threshold = 1.0
		environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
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
		light.shadow_blur = shadow_softness
	if is_instance_valid(lens):
		lens.set_vignette(vignette_inner, vignette_outer)
