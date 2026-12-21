class_name ThemeConfig
extends Resource
## Optional environment and material with fallback lighting and palette values, and the character theme that
## ThemeManager offers the players (config/themes/): colours, cloth pattern, finish and rim light.

@export var theme_id: StringName = &"graybox"
@export var display_name: String = ""
## Place in the list of themes.
@export var order: int = 0
@export var environment: Environment
@export var character_material: Material
@export var ambient_color: Color = Color(0.55, 0.62, 0.72)
@export var key_light_color: Color = Color(1.0, 0.94, 0.84)
@export var key_light_energy: float = 1.0
@export var rim_light_energy: float = 0.3
@export var primary_color: Color = Color(0.18, 0.52, 0.8)
@export var secondary_color: Color = Color(0.91, 0.61, 0.27)
@export_group("Character")
## Paint the fur in primary_color and the belly, muzzle and paws in secondary_color. Off: the model's own colours.
@export var recolor: bool = false
## A tiling picture from tools/blender/theme_masks.py; empty for smooth cloth.
@export var pattern: Texture2D
@export_range(0.0, 1.0) var pattern_strength: float = 0.0
@export_range(0.0, 2.0) var pattern_bump: float = 0.0
## Repeats per metre; a character is about 1.2 m tall.
@export_range(0.5, 32.0) var pattern_tiles: float = 4.0
@export_range(0.0, 1.0) var roughness: float = 0.9
@export_range(0.0, 1.0) var specular: float = 0.5
@export_range(0.0, 1.0) var metallic: float = 0.0
@export var rim_color: Color = Color.WHITE
## Low is a wide sheen (velvet), high a thin edge.
@export_range(0.5, 8.0) var rim_power: float = 3.0


func is_valid() -> bool:
	for color: Color in [ambient_color, key_light_color, primary_color, secondary_color, rim_color]:
		if not Vector4(color.r, color.g, color.b, color.a).is_finite():
			return false
	for share: float in [pattern_strength, roughness, specular, metallic]:
		if not is_finite(share) or share < 0.0 or share > 1.0:
			return false
	return (
		not theme_id.is_empty()
		and is_finite(key_light_energy) and key_light_energy >= 0.0
		and is_finite(rim_light_energy) and rim_light_energy >= 0.0
		and is_finite(pattern_bump) and pattern_bump >= 0.0
		and is_finite(pattern_tiles) and pattern_tiles > 0.0
		and is_finite(rim_power) and rim_power > 0.0
	)
