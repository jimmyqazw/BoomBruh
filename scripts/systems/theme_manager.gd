class_name ThemeManager
extends RefCounted
## Character themes: which one each player wears, their own colours on top, and painting it on the models.
## Themes are the ThemeConfig files in config/themes/; adding a file adds a theme. A change shows at once on every
## character that was dressed for that owner, and again on each respawn. Only looks: bodies and rules do not know it.
##   ThemeManager.dress(body, "P1")          once per spawned character
##   ThemeManager.choose("P1", &"denim")     ThemeManager.set_colors("P1", red, white)     ThemeManager.set_rim("P1", 0.5)
## Owners are free names: a seat ("P1") or one name for all bots. Nothing is written to disk until restore() is called.

const FOLDER: String = "res://config/themes/"
const MASK_LIGHTS: String = "res://assets/materials/character_masks.json"
const ORIGINAL: StringName = &"original"
const MAX_RIM: float = 2.0
const SECTION: String = "character_themes"
## Smooth plush for own colours on the "original" theme, which has none itself.
const PLUSH_RIM: float = 0.2


class Choice extends RefCounted:
	var theme_id: StringName = ORIGINAL
	## Own colours in place of the theme's.
	var own_colors: bool = false
	var primary: Color = Color.WHITE
	var secondary: Color = Color.WHITE
	## Own rim light; below 0 the theme's.
	var rim: float = -1.0


## Empty: choices are not kept for the next start. T-702 (player profiles) takes this over.
static var save_path: String = ""
static var _themes: Array[ThemeConfig] = []
static var _choices: Dictionary[String, Choice] = {}
static var _looks: Dictionary[String, ThemeConfig] = {}
static var _worn: Dictionary[int, String] = {}
static var _lights: Dictionary = {}


## Every usable theme, in order; the first is always the original look.
static func themes() -> Array[ThemeConfig]:
	if not _themes.is_empty():
		return _themes
	for file: String in ResourceLoader.list_directory(FOLDER):
		if not file.ends_with(".tres"):
			continue
		var theme: ThemeConfig = load(FOLDER + file) as ThemeConfig
		if theme == null or not theme.is_valid():
			push_warning("ThemeManager: %s is not a usable theme" % file)
			continue
		_themes.append(theme)
	_themes.sort_custom(func(a: ThemeConfig, b: ThemeConfig) -> bool:
		return a.order < b.order if a.order != b.order else String(a.theme_id) < String(b.theme_id))
	if _find(ORIGINAL) == null:
		var plain: ThemeConfig = ThemeConfig.new()
		plain.theme_id = ORIGINAL
		plain.rim_light_energy = 0.0
		_themes.push_front(plain)
	return _themes


## The theme with that id, or the original look.
static func theme(id: StringName) -> ThemeConfig:
	themes()
	var found: ThemeConfig = _find(id)
	return found if found != null else _find(ORIGINAL)


static func _find(id: StringName) -> ThemeConfig:
	for entry: ThemeConfig in _themes:
		if entry.theme_id == id:
			return entry
	return null


static func choice(owner: String) -> Choice:
	if not _choices.has(owner):
		_choices[owner] = Choice.new()
	return _choices[owner]


## Puts a theme on, with its own colours and rim light. Unknown ids give the original look.
static func choose(owner: String, id: StringName) -> void:
	var fresh: Choice = Choice.new()
	fresh.theme_id = theme(id).theme_id
	_choices[owner] = fresh
	_changed(owner)


static func next(owner: String, step: int = 1) -> void:
	var ids: Array = themes().map(func(entry: ThemeConfig) -> StringName: return entry.theme_id)
	choose(owner, ids[posmod(ids.find(choice(owner).theme_id) + step, ids.size())] as StringName)


## Own colours over the theme's cloth. Broken colours are ignored.
static func set_colors(owner: String, primary: Color, secondary: Color) -> void:
	if not _usable(primary) or not _usable(secondary):
		return
	var mine: Choice = choice(owner)
	mine.own_colors = true
	mine.primary = Color(clampf(primary.r, 0.0, 1.0), clampf(primary.g, 0.0, 1.0), clampf(primary.b, 0.0, 1.0))
	mine.secondary = Color(clampf(secondary.r, 0.0, 1.0), clampf(secondary.g, 0.0, 1.0), clampf(secondary.b, 0.0, 1.0))
	_changed(owner)


static func set_rim(owner: String, strength: float) -> void:
	if not is_finite(strength):
		return
	choice(owner).rim = clampf(strength, 0.0, MAX_RIM)
	_changed(owner)


## The colours the owner sees now: their own, or the theme's.
static func colors(owner: String) -> Array[Color]:
	var look: ThemeConfig = look_for(owner)
	return [look.primary_color, look.secondary_color]


## What the owner's characters wear: the theme with the owner's changes. Shared, do not write to it.
static func look_for(owner: String) -> ThemeConfig:
	if _looks.has(owner):
		return _looks[owner]
	var mine: Choice = choice(owner)
	var look: ThemeConfig = theme(mine.theme_id)
	if mine.own_colors or mine.rim >= 0.0:
		look = look.duplicate() as ThemeConfig
		if mine.own_colors:
			if not look.recolor:
				look.rim_light_energy = PLUSH_RIM
			look.recolor = true
			look.primary_color = mine.primary
			look.secondary_color = mine.secondary
		if mine.rim >= 0.0:
			look.rim_light_energy = mine.rim
	_looks[owner] = look
	return look


## From now on `body` wears what `owner` chooses.
static func dress(body: SpazBody, owner: String) -> void:
	if not is_instance_valid(body):
		return
	for id: int in _worn.keys():
		if not is_instance_id_valid(id):
			_worn.erase(id)
	_worn[body.get_instance_id()] = owner
	body.theme = look_for(owner)


static func _changed(owner: String) -> void:
	_looks.erase(owner)
	for id: int in _worn.keys():
		var body: SpazBody = instance_from_id(id) as SpazBody if is_instance_id_valid(id) else null
		if body == null or body.is_queued_for_deletion():
			_worn.erase(id)
		elif _worn[id] == owner:
			body.theme = look_for(owner)
	_save()


## Sets the theme on a material of spaz_parts.gdshader. `model_path` is the .glb it is drawn on; its colour
## areas are in <name>_mask.png beside it. Without one only the finish and the rim light change.
static func paint(material: ShaderMaterial, look: ThemeConfig, model_path: String) -> void:
	if material == null:
		return
	if look == null or not look.is_valid():
		look = theme(ORIGINAL)
	var mask_path: String = model_path.get_basename() + "_mask.png"
	var dyed: bool = look.recolor and not model_path.is_empty() and ResourceLoader.exists(mask_path)
	material.set_shader_parameter(&"recolor", 1.0 if dyed else 0.0)
	material.set_shader_parameter(&"mask_map", load(mask_path) as Texture2D if dyed else null)
	material.set_shader_parameter(&"mask_light", _light_of(model_path.get_file().get_basename()))
	material.set_shader_parameter(&"primary", look.primary_color)
	material.set_shader_parameter(&"secondary", look.secondary_color)
	material.set_shader_parameter(&"pattern_map", look.pattern)
	material.set_shader_parameter(&"pattern_strength", look.pattern_strength if look.pattern != null else 0.0)
	material.set_shader_parameter(&"pattern_bump", look.pattern_bump)
	material.set_shader_parameter(&"pattern_tiles", look.pattern_tiles)
	material.set_shader_parameter(&"roughness_value", look.roughness)
	material.set_shader_parameter(&"specular_value", look.specular)
	material.set_shader_parameter(&"metallic_value", look.metallic)
	material.set_shader_parameter(&"rim_color", look.rim_color)
	material.set_shader_parameter(&"rim_strength", minf(look.rim_light_energy, MAX_RIM))
	material.set_shader_parameter(&"rim_power", look.rim_power)


static func _light_of(model: String) -> Vector2:
	if _lights.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MASK_LIGHTS))
		_lights = parsed if parsed is Dictionary else {"": []}
	var pair: Array = _lights.get(model, []) as Array
	return Vector2(maxf(float(pair[0]), 0.01), maxf(float(pair[1]), 0.01)) if pair.size() == 2 else Vector2(0.5, 0.5)


## Reads the choices of the last time and keeps later ones in the same file. Damaged entries fall back to the original.
static func restore(path: String = "user://character_themes.cfg") -> void:
	save_path = path
	var file: ConfigFile = ConfigFile.new()
	if not FileAccess.file_exists(path) or file.load(path) != OK or not file.has_section(SECTION):
		return
	for owner: String in file.get_section_keys(SECTION):
		var entry: Variant = file.get_value(SECTION, owner)
		if not entry is Dictionary:
			continue
		var saved: Dictionary = entry
		var mine: Choice = Choice.new()
		mine.theme_id = theme(StringName(str(saved.get("theme", ORIGINAL)))).theme_id
		var first: Variant = saved.get("primary")
		var second: Variant = saved.get("secondary")
		if first is Color and second is Color and _usable(first as Color) and _usable(second as Color):
			mine.own_colors = true
			mine.primary = first
			mine.secondary = second
		var rim: Variant = saved.get("rim", -1.0)
		if (rim is float or rim is int) and is_finite(float(rim)) and float(rim) >= 0.0:
			mine.rim = minf(float(rim), MAX_RIM)
		_choices[owner] = mine
		_looks.erase(owner)


static func _save() -> void:
	if save_path.is_empty():
		return
	var file: ConfigFile = ConfigFile.new()
	for owner: String in _choices:
		var mine: Choice = _choices[owner]
		var entry: Dictionary = {"theme": String(mine.theme_id)}
		if mine.own_colors:
			entry["primary"] = mine.primary
			entry["secondary"] = mine.secondary
		if mine.rim >= 0.0:
			entry["rim"] = mine.rim
		file.set_value(SECTION, owner, entry)
	if file.save(save_path) != OK:
		push_warning("ThemeManager: could not write %s" % save_path)


## Forgets every choice (tests).
static func clear() -> void:
	save_path = ""
	_choices.clear()
	_looks.clear()
	_worn.clear()


static func _usable(color: Color) -> bool:
	return Vector4(color.r, color.g, color.b, color.a).is_finite()
