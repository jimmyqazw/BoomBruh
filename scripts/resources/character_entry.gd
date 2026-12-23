class_name CharacterEntry
extends Resource
## One playable character in the content catalog (T-700): config/characters/<id>.tres. A new character is its model
## folder plus one of these files; menus, the lobby and the game read ContentCatalog and need no change.

@export var character_id: StringName = &""
@export var display_name: String = ""
## The low-quality model; ModelQuality finds the _medium / _high files beside it.
@export_file("*.glb", "*.tscn") var model_path: String = ""
## Its picture in the character grid, made by tools/make_character_portraits.tscn; without one the card shows the name.
@export var portrait: Texture2D
## Menus list characters by this, then by id.
@export var order: int = 0
## Off keeps the character out of the menus (e.g. not yet unlocked) while the game can still load it.
@export var selectable: bool = true
@export_multiline var description: String = ""


func is_valid() -> bool:
	return not String(character_id).is_empty() and ResourceLoader.exists(model_path)


func title() -> String:
	return display_name if not display_name.is_empty() else String(character_id)
