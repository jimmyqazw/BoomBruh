class_name ArenaEntry
extends Resource
## One arena in the content catalog (T-700): config/arenas/<id>.tres. A new arena is its scene plus this file; its
## light comes from config/arena_looks/<id>.tres and its matches from config/arena_modes.json, both by the same id.

@export var arena_id: StringName = &""
@export var display_name: String = ""
## A second line for menus (what the place is made of).
@export var subtitle: String = ""
@export_file("*.tscn") var scene_path: String = ""
## Shown by the map picker; without one the picker renders the arena itself.
@export var preview: Texture2D
@export var order: int = 0
@export var selectable: bool = true


func is_valid() -> bool:
	return not String(arena_id).is_empty() and ResourceLoader.exists(scene_path)


func title() -> String:
	return display_name if not display_name.is_empty() else String(arena_id)


func scene() -> PackedScene:
	return load(scene_path) as PackedScene if ResourceLoader.exists(scene_path) else null
