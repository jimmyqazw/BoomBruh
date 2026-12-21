class_name ArenaModes
extends RefCounted
## Which matches each arena is played with, from config/arena_modes.json: the original's play types per map, with
## the arena's signature match first. Entries have the playlists' format, so PlaylistManager.build_rule reads both.

const PATH: String = "res://config/arena_modes.json"

static var _arenas: Dictionary = {}


## The arena's matches, signature first. Empty for an unknown arena or an unreadable file.
static func matches(arena_id: StringName) -> Array[Dictionary]:
	if _arenas.is_empty():
		_arenas = _read()
	var found: Array[Dictionary] = []
	var arena: Variant = _arenas.get(String(arena_id))
	if arena is Dictionary and (arena as Dictionary).get("matches") is Array:
		for entry: Variant in (arena as Dictionary)["matches"] as Array:
			if entry is Dictionary:
				found.append(entry)
	return found


## Match number `index` (wraps round); an empty Dictionary when the arena has none.
static func match_at(arena_id: StringName, index: int) -> Dictionary:
	var list: Array[Dictionary] = matches(arena_id)
	return {} if list.is_empty() else list[posmod(index, list.size())]


## The rule for one match, or null when its mode is missing or invalid.
static func rule_for(entry: Dictionary) -> GameModeRule:
	return null if entry.is_empty() else PlaylistManager.build_rule(entry)


static func _read() -> Dictionary:
	if not FileAccess.file_exists(PATH):
		push_warning("ArenaModes: missing %s" % PATH)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	var arenas: Variant = (parsed as Dictionary).get("arenas") if parsed is Dictionary else null
	return arenas if arenas is Dictionary else {}
