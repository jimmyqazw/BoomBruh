extends Node
## The player's own data on this device (T-702). Autoload `SaveManager`.
## Profiles (a name and a character; looks are ThemeManager's, kept under the profile's owner name) and settings
## (any JSON value under a key: volumes, quality, keys …) live in one JSON file. Every change is written at once, to a
## temporary file first, so a crash never leaves half a save. A file that cannot be read is kept beside it as
## `.bad` and the game starts from defaults; single bad fields (an unknown character, a wrong type) are mended.
##   var id := SaveManager.create_profile("小熊", &"teddy_bear")    SaveManager.set_setting("music_volume", 0.6)

signal profiles_changed
signal setting_changed(key: String, value: Variant)

const VERSION: int = 1
const MAX_NAME: int = 16
const MAX_PROFILES: int = 32
const OWNER_PREFIX: String = "profile:"

var save_path: String = "user://save.json"
## ThemeManager's file for the profiles' looks.
var looks_path: String = "user://character_themes.cfg"
## "" after a clean load, "corrupt" when the file had to be set aside.
var last_problem: String = ""

var _data: Dictionary = {}
var _loaded: bool = false


func _ready() -> void:
	load_save()


## Reads `path` (the default save when empty). Missing file: defaults. Unreadable file: set aside as .bad, defaults.
func load_save(path: String = "") -> void:
	if not path.is_empty():
		save_path = path
	_data = _defaults()
	_loaded = true
	last_problem = ""
	if not FileAccess.file_exists(save_path):
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not parsed is Dictionary:
		_set_aside()
		return
	var source: Dictionary = parsed
	var seen: Dictionary[String, bool] = {}
	var list: Variant = source.get("profiles", [])
	if list is Array:
		for item: Variant in list:
			var clean: Dictionary = _clean_profile(item)
			if not clean.is_empty() and not seen.has(clean["id"]) and seen.size() < MAX_PROFILES:
				seen[clean["id"]] = true
				(_data["profiles"] as Array).append(clean)
	var settings: Variant = source.get("settings", {})
	if settings is Dictionary:
		for key: Variant in settings:
			if key is String and _storable((settings as Dictionary)[key]):
				(_data["settings"] as Dictionary)[key] = (settings as Dictionary)[key]


## Gives ThemeManager the profiles' looks (the game calls this once before showing characters).
func restore_looks() -> void:
	ThemeManager.restore(looks_path)


func save() -> bool:
	if not _loaded:
		return false
	var temp: String = save_path + ".tmp"
	if not DirAccess.dir_exists_absolute(save_path.get_base_dir()):
		DirAccess.make_dir_recursive_absolute(save_path.get_base_dir())
	var file: FileAccess = FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		push_warning("SaveManager: cannot write %s" % temp)
		return false
	file.store_string(JSON.stringify(_data, " "))
	file.close()
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)
	if DirAccess.rename_absolute(temp, save_path) != OK:
		push_warning("SaveManager: cannot replace %s" % save_path)
		return false
	return true


# ---- profiles -------------------------------------------------------------------------------------------

func profiles() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item: Dictionary in _data["profiles"]:
		out.append(item.duplicate())
	return out


func profile(id: String) -> Dictionary:
	for item: Dictionary in _data["profiles"]:
		if item["id"] == id:
			return item.duplicate()
	return {}


## A new profile; "" when there are already MAX_PROFILES. An empty name becomes "玩家 N", an unknown character the
## first one in the catalog.
func create_profile(player_name: String = "", character: StringName = &"") -> String:
	var list: Array = _data["profiles"]
	if list.size() >= MAX_PROFILES:
		return ""
	var id: String = "p%d" % (Time.get_ticks_usec() % 1000000007)
	while not profile(id).is_empty():
		id += "x"
	var item: Dictionary = {"id": id, "name": "", "character": String(character)}
	item["name"] = _clean_name(player_name, list.size() + 1)
	item["character"] = String(_known_character(StringName(item["character"])))
	list.append(item)
	_changed()
	return id


func rename_profile(id: String, player_name: String) -> bool:
	var item: Dictionary = _find(id)
	if item.is_empty():
		return false
	item["name"] = _clean_name(player_name, (_data["profiles"] as Array).find(item) + 1)
	_changed()
	return true


func set_character(id: String, character: StringName) -> bool:
	var item: Dictionary = _find(id)
	if item.is_empty() or ContentCatalog.character(character) == null:
		return false
	item["character"] = String(character)
	_changed()
	return true


func delete_profile(id: String) -> bool:
	var item: Dictionary = _find(id)
	if item.is_empty():
		return false
	(_data["profiles"] as Array).erase(item)
	_changed()
	return true


## ThemeManager's owner name for a profile's looks.
static func owner_of(id: String) -> String:
	return OWNER_PREFIX + id


# ---- settings -------------------------------------------------------------------------------------------

func get_setting(key: String, fallback: Variant = null) -> Variant:
	return (_data["settings"] as Dictionary).get(key, fallback)


## Keeps any JSON value (no NaN or infinity, no objects). False when the value cannot be kept.
func set_setting(key: String, value: Variant) -> bool:
	if key.is_empty() or not _storable(value):
		return false
	(_data["settings"] as Dictionary)[key] = value
	save()
	setting_changed.emit(key, value)
	return true


# ---- inside ---------------------------------------------------------------------------------------------

func _defaults() -> Dictionary:
	return {"version": VERSION, "profiles": [], "settings": {}}


func _find(id: String) -> Dictionary:
	for item: Dictionary in _data["profiles"]:
		if item["id"] == id:
			return item
	return {}


func _changed() -> void:
	save()
	profiles_changed.emit()


func _set_aside() -> void:
	last_problem = "corrupt"
	var bad: String = save_path + ".bad"
	if FileAccess.file_exists(bad):
		DirAccess.remove_absolute(bad)
	DirAccess.rename_absolute(save_path, bad)
	push_warning("SaveManager: %s could not be read; kept as %s, starting from defaults" % [save_path, bad])


func _clean_profile(item: Variant) -> Dictionary:
	if not item is Dictionary:
		return {}
	var source: Dictionary = item
	var id: Variant = source.get("id")
	if not id is String or (id as String).is_empty() or (id as String).length() > 40:
		return {}
	var count: int = (_data["profiles"] as Array).size() + 1
	return {
		"id": id,
		"name": _clean_name(str(source.get("name", "")) if source.get("name") is String else "", count),
		"character": String(_known_character(StringName(str(source.get("character", ""))))),
	}


func _clean_name(player_name: String, number: int) -> String:
	var kept: String = ""
	for i: int in player_name.length():
		if player_name.unicode_at(i) >= 32:
			kept += player_name[i]
	kept = kept.strip_edges().left(MAX_NAME)
	return kept if not kept.is_empty() else "玩家 %d" % number


func _known_character(id: StringName) -> StringName:
	if ContentCatalog.character(id) != null:
		return id
	var all: Array[CharacterEntry] = ContentCatalog.characters()
	return all[0].character_id if not all.is_empty() else &""


static func _storable(value: Variant) -> bool:
	match typeof(value):
		TYPE_BOOL, TYPE_INT, TYPE_STRING, TYPE_NIL:
			return true
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_ARRAY:
			return (value as Array).all(_storable)
		TYPE_DICTIONARY:
			for key: Variant in value:
				if not key is String or not _storable((value as Dictionary)[key]):
					return false
			return true
	return false
