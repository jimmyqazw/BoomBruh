class_name ContentCatalog
extends RefCounted
## Everything the game can offer, read from data files (T-700): each kind of content is a folder of .tres files under
## config/, and adding content is adding a file. Menus, the lobby and the match only ever ask this catalog.
##   ContentCatalog.characters()  ContentCatalog.arenas()  ContentCatalog.modes()  ContentCatalog.powerups()  ContentCatalog.bots()
## Lists are sorted by `order` (when the resource has one), then by id or file name. A file that does not load, is of
## fails its own is_valid() is skipped with a warning, one of another kind quietly, so one bad file never breaks a menu.

const FOLDERS: Dictionary[StringName, String] = {
	&"characters": "res://config/characters/",
	&"arenas": "res://config/arenas/",
	&"modes": "res://config/modes/",
	&"powerups": "res://config/powerups/",
	&"bots": "res://config/bots/",
	&"input": "res://config/input/",
}

static var _cache: Dictionary[StringName, Array] = {}


## Selectable characters (or all of them), in menu order.
static func characters(include_hidden: bool = false) -> Array[CharacterEntry]:
	var out: Array[CharacterEntry] = []
	for item: Resource in _kind(&"characters", "CharacterEntry"):
		var entry: CharacterEntry = item as CharacterEntry
		if include_hidden or entry.selectable:
			out.append(entry)
	return out


static func character(id: StringName) -> CharacterEntry:
	for entry: CharacterEntry in characters(true):
		if entry.character_id == id:
			return entry
	return null


static func arenas(include_hidden: bool = false) -> Array[ArenaEntry]:
	var out: Array[ArenaEntry] = []
	for item: Resource in _kind(&"arenas", "ArenaEntry"):
		var entry: ArenaEntry = item as ArenaEntry
		if include_hidden or entry.selectable:
			out.append(entry)
	return out


static func arena(id: StringName) -> ArenaEntry:
	for entry: ArenaEntry in arenas(true):
		if entry.arena_id == id:
			return entry
	return null


static func modes() -> Array[GameModeRule]:
	var out: Array[GameModeRule] = []
	for item: Resource in _kind(&"modes", "GameModeRule"):
		out.append(item as GameModeRule)
	return out


static func powerups() -> Array[PowerupResource]:
	var out: Array[PowerupResource] = []
	for item: Resource in _kind(&"powerups", "PowerupResource"):
		out.append(item as PowerupResource)
	return out


static func bots() -> Array[Resource]:
	return _kind(&"bots", "")


## Forget what was read (tests, or after content is added while running).
static func reload() -> void:
	_cache.clear()


## Every usable resource in `folder` whose class is `type_name` (empty takes any), sorted.
static func scan(folder: String, type_name: String = "") -> Array[Resource]:
	var found: Array[Resource] = []
	if not folder.ends_with("/"):
		folder += "/"
	if not DirAccess.dir_exists_absolute(folder) and not ResourceLoader.exists(folder):
		push_warning("ContentCatalog: no folder %s" % folder)
		return found
	for file: String in ResourceLoader.list_directory(folder):
		if not (file.ends_with(".tres") or file.ends_with(".res")):
			continue
		var item: Resource = ResourceLoader.load(folder + file, "", ResourceLoader.CACHE_MODE_REUSE) if ResourceLoader.exists(folder + file) else null
		if item == null:
			push_warning("ContentCatalog: skipped %s%s (does not load)" % [folder, file])
			continue
		if not _is_kind(item, type_name):
			continue                                                 # another kind kept beside them (the curse's blast among the powerups)
		if item.has_method(&"is_valid") and not bool(item.call(&"is_valid")):
			push_warning("ContentCatalog: skipped %s%s (incomplete: missing id or file)" % [folder, file])
			continue
		if item.resource_path.is_empty():
			item.resource_path = folder + file
		found.append(item)
	found.sort_custom(_before)
	return found


static func _kind(kind: StringName, type_name: String) -> Array[Resource]:
	if not _cache.has(kind):
		_cache[kind] = scan(FOLDERS[kind], type_name)
	var out: Array[Resource] = []
	out.assign(_cache[kind])
	return out


static func _is_kind(item: Resource, type_name: String) -> bool:
	if type_name.is_empty():
		return true
	var script: Script = item.get_script() as Script
	while script != null:
		if script.get_global_name() == StringName(type_name):
			return true
		script = script.get_base_script()
	return item.is_class(type_name)


static func _before(a: Resource, b: Resource) -> bool:
	var oa: Variant = a.get(&"order")
	var ob: Variant = b.get(&"order")
	if oa is int and ob is int and int(oa) != int(ob):
		return int(oa) < int(ob)
	return a.resource_path.get_file() < b.resource_path.get_file()
