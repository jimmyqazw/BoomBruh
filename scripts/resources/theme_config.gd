class_name ThemeConfig
extends Resource
## Optional environment and material with fallback lighting and palette values.

@export var theme_id: StringName = &"graybox"
@export var environment: Environment
@export var character_material: Material
@export var ambient_color: Color = Color(0.55, 0.62, 0.72)
@export var key_light_color: Color = Color(1.0, 0.94, 0.84)
@export var key_light_energy: float = 1.0
@export var rim_light_energy: float = 0.3
@export var primary_color: Color = Color(0.18, 0.52, 0.8)
@export var secondary_color: Color = Color(0.91, 0.61, 0.27)


func is_valid() -> bool:
	for color: Color in [ambient_color, key_light_color, primary_color, secondary_color]:
		if not Vector4(color.r, color.g, color.b, color.a).is_finite():
			return false
	return (
		not theme_id.is_empty()
		and is_finite(key_light_energy) and key_light_energy >= 0.0
		and is_finite(rim_light_energy) and rim_light_energy >= 0.0
	)
