extends Node
## T-700: the content catalog. Characters and arenas come from config/ files, the arena registry follows them, and a
## new file is picked up (and a broken one skipped) with no code change.
##   godot --headless --path . res://tests/test_catalog.tscn

const TMP: String = "user://catalog_test/"

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	_shipped()
	_drop_in()
	print("T-700 CATALOG %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


## What ships: every character folder and arena scene has its entry, and the registry is the catalog.
func _shipped() -> void:
	var characters: Array[CharacterEntry] = ContentCatalog.characters()
	_check(characters.size() == 9, "nine characters (%d)" % characters.size())
	var folders: PackedStringArray = DirAccess.get_directories_at("res://assets/models/characters")
	var listed: bool = true
	for folder: String in folders:
		listed = listed and ContentCatalog.character(StringName(folder)) != null
	_check(listed, "every character model folder has a catalog entry")
	_check(characters.all(func(c: CharacterEntry) -> bool: return not c.display_name.is_empty() and load(c.model_path) is PackedScene), "every character has a name and a model that loads")
	_check(characters[0].character_id == &"teddy_bear", "listed by order (teddy bear first)")
	var arenas: Array[ArenaEntry] = ContentCatalog.arenas()
	_check(arenas.size() == 8 and ArenaRegistry.MAPS.size() == arenas.size(), "eight arenas, all in the registry (%d / %d)" % [arenas.size(), ArenaRegistry.MAPS.size()])
	var same_order: bool = true
	for i: int in arenas.size():
		same_order = same_order and ArenaRegistry.MAPS.keys()[i] == arenas[i].arena_id
	_check(same_order, "registry keeps the catalog's order")
	_check(arenas.all(func(a: ArenaEntry) -> bool: return not a.display_name.is_empty() and ArenaLook.of(a.arena_id) != null and not ArenaModes.matches(a.arena_id).is_empty()), "every arena has a name, a look and matches")
	_check(ContentCatalog.modes().size() == 11, "eleven modes (%d)" % ContentCatalog.modes().size())
	_check(ContentCatalog.powerups().size() >= 10 and ContentCatalog.powerups().all(func(p: PowerupResource) -> bool: return p != null), "powerups listed, the curse blast (a weapon) left out (%d)" % ContentCatalog.powerups().size())
	_check(ContentCatalog.bots().size() == 7, "seven bot kinds (%d)" % ContentCatalog.bots().size())


## Adding content is adding a file: a new entry shows up in order, a broken file or an incomplete entry is skipped.
func _drop_in() -> void:
	DirAccess.make_dir_recursive_absolute(TMP)
	for file: String in DirAccess.get_files_at(TMP):
		DirAccess.remove_absolute(TMP + file)
	var late := CharacterEntry.new()
	late.character_id = &"late_bear"
	late.display_name = "晚來的熊"
	late.model_path = "res://assets/models/characters/teddy_bear/teddy_bear.glb"
	late.order = 99
	ResourceSaver.save(late, TMP + "a_late.tres")
	var early := late.duplicate() as CharacterEntry
	early.character_id = &"early_bear"
	early.order = 1
	ResourceSaver.save(early, TMP + "z_early.tres")
	var empty := CharacterEntry.new()
	ResourceSaver.save(empty, TMP + "empty.tres")
	var broken: FileAccess = FileAccess.open(TMP + "broken.tres", FileAccess.WRITE)
	broken.store_string("[gd_resource type=\"Resource\" format=3]\n[resource\nthis is not a resource")
	broken.close()
	var wrong := ArenaEntry.new()
	wrong.arena_id = &"x"
	wrong.scene_path = "res://scenes/arenas/arena_rail.tscn"
	ResourceSaver.save(wrong, TMP + "wrong_kind.tres")
	var found: Array[Resource] = ContentCatalog.scan(TMP, "CharacterEntry")
	_check(found.size() == 2, "two good files found, the empty, broken and wrong-kind ones skipped (%d)" % found.size())
	_check(found.size() == 2 and (found[0] as CharacterEntry).character_id == &"early_bear", "sorted by order, not by file name")
	_check(ContentCatalog.scan("user://no_such_folder/", "CharacterEntry").is_empty(), "a missing folder gives an empty list")
	ContentCatalog.reload()
	_check(ContentCatalog.characters().size() == 9, "reload reads the shipped folder again")
	for file: String in DirAccess.get_files_at(TMP):
		DirAccess.remove_absolute(TMP + file)


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL ", what)
