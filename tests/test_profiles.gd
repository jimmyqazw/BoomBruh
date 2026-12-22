extends Node
## T-702: profiles and settings saved on the device (SaveManager), mended or set aside when damaged, the profile
## editor driving them, and looks kept per profile (ThemeManager).
##   godot --headless --path . res://tests/test_profiles.tscn

const DIR: String = "user://t702/"
const EDITOR: PackedScene = preload("res://scenes/ui/profile_editor.tscn")

var _checks: int = 0
var _failures: int = 0
var _real_save: String
var _real_looks: String


func _ready() -> void:
	_real_save = SaveManager.save_path
	_real_looks = SaveManager.looks_path
	DirAccess.make_dir_recursive_absolute(DIR)
	for file: String in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR + file)
	SaveManager.looks_path = DIR + "looks.cfg"
	ThemeManager.clear()
	_profiles()
	_settings()
	_damaged()
	await _editor()
	await _churn()
	ThemeManager.clear()
	SaveManager.looks_path = _real_looks
	SaveManager.load_save(_real_save)
	print("T-702 PROFILES %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _profiles() -> void:
	SaveManager.load_save(DIR + "save.json")
	_check(SaveManager.profiles().is_empty() and SaveManager.last_problem == "", "a new device starts with no profiles")
	var bear: String = SaveManager.create_profile("  小熊\n\t", &"teddy_bear")
	var nobody: String = SaveManager.create_profile("", &"no_such_character")
	var long: String = SaveManager.create_profile("一二三四五六七八九十一二三四五六七八", &"plush_dog")
	_check(SaveManager.profile(bear)["name"] == "小熊", "names lose control characters and spaces")
	_check(SaveManager.profile(nobody)["name"] == "玩家 2" and SaveManager.profile(nobody)["character"] == "teddy_bear", "an empty name and an unknown character get defaults")
	_check((SaveManager.profile(long)["name"] as String).length() == SaveManager.MAX_NAME, "names are cut to 16")
	_check(SaveManager.set_character(bear, &"plush_cow") and not SaveManager.set_character(bear, &"dragon") and SaveManager.profile(bear)["character"] == "plush_cow", "characters come from the catalog only")
	_check(SaveManager.rename_profile(nobody, "阿狗") and not SaveManager.rename_profile("nope", "x"), "rename")
	_check(SaveManager.delete_profile(long) and not SaveManager.delete_profile(long), "delete once")
	SaveManager.load_save(DIR + "save.json")
	var names: Array = SaveManager.profiles().map(func(p: Dictionary) -> String: return p["name"])
	_check(names == ["小熊", "阿狗"] and SaveManager.profile(bear)["character"] == "plush_cow", "everything is back after loading again (%s)" % [names])
	_check(not FileAccess.file_exists(DIR + "save.json.tmp"), "no temporary file left")


func _settings() -> void:
	_check(SaveManager.set_setting("music_volume", 0.6) and SaveManager.set_setting("keys", {"jump": [32], "ok": true}), "plain values are kept")
	_check(not SaveManager.set_setting("bad", NAN) and not SaveManager.set_setting("bad", INF) and not SaveManager.set_setting("bad", [1, Node]) and not SaveManager.set_setting("", 1), "NaN, infinity, objects and empty keys are refused")
	SaveManager.load_save(DIR + "save.json")
	_check(is_equal_approx(float(SaveManager.get_setting("music_volume", 0.0)), 0.6) and (SaveManager.get_setting("keys", {}) as Dictionary).get("ok") == true, "settings come back")
	_check(SaveManager.get_setting("missing", 7) == 7, "a missing setting gives the fallback")


## A save that is not JSON is set aside; bad fields inside a good file are mended one by one.
func _damaged() -> void:
	var file: FileAccess = FileAccess.open(DIR + "save.json", FileAccess.WRITE)
	file.store_string("{\"profiles\": [ this is not json")
	file.close()
	SaveManager.load_save(DIR + "save.json")
	_check(SaveManager.last_problem == "corrupt" and SaveManager.profiles().is_empty() and FileAccess.file_exists(DIR + "save.json.bad") and not FileAccess.file_exists(DIR + "save.json"), "an unreadable save is kept as .bad and the game starts fresh")
	var mixed: Array = [{"id": "a", "name": 42, "character": "plush_cat"}, {"id": "a", "name": "twin"}, "junk", {"name": "no id"},
		{"id": "b", "name": "好", "character": "gone_character"}]
	for i: int in 40:
		mixed.append({"id": "many%d" % i, "name": "x"})
	file = FileAccess.open(DIR + "save.json", FileAccess.WRITE)
	file.store_string(JSON.stringify({"version": 1, "profiles": mixed, "settings": {"ok": 1, "nested": {"bad": [1, 2]}}}))
	file.close()
	SaveManager.load_save(DIR + "save.json")
	var all: Array[Dictionary] = SaveManager.profiles()
	_check(SaveManager.last_problem == "" and all.size() == SaveManager.MAX_PROFILES, "bad entries dropped, duplicates once, at most 32 (%d)" % all.size())
	_check(all[0]["name"] == "玩家 1" and all[0]["character"] == "plush_cat" and all[1]["character"] == "teddy_bear", "a wrong name type and a lost character are mended")
	_check(SaveManager.create_profile("one too many") == "", "no 33rd profile")
	file = FileAccess.open(DIR + "save.json", FileAccess.WRITE)
	file.store_string("[1, 2, 3]")
	file.close()
	SaveManager.load_save(DIR + "save.json")
	_check(SaveManager.last_problem == "corrupt", "JSON of the wrong shape is set aside too")
	SaveManager.load_save(DIR + "fresh.json")


## The editor: add, rename, change character, dress, delete; keyboard focus inside; looks saved per profile.
func _editor() -> void:
	var editor: ProfileEditor = EDITOR.instantiate() as ProfileEditor
	add_child(editor)
	await get_tree().process_frame
	await get_tree().process_frame
	_check(get_viewport().gui_get_focus_owner() != null and editor.is_ancestor_of(get_viewport().gui_get_focus_owner()), "the keyboard / pad has focus in the editor")
	var id: String = editor.add_profile()
	_check(not id.is_empty() and editor.selected() == id, "add selects the new profile")
	editor._on_name("熊熊")
	_check(SaveManager.profile(id)["name"] == "熊熊", "the name field renames")
	var before: String = SaveManager.profile(id)["character"]
	editor.step_character(1)
	_check(SaveManager.profile(id)["character"] != before, "▶ picks the next character")
	editor.step_character(-1)
	_check(SaveManager.profile(id)["character"] == before, "◀ goes back")
	ThemeManager.choose(SaveManager.owner_of(id), &"denim")
	var looks: ConfigFile = ConfigFile.new()
	_check(looks.load(SaveManager.looks_path) == OK and looks.has_section_key(ThemeManager.SECTION, SaveManager.owner_of(id)), "the profile's look is saved under its own name")
	var ended: Array[bool] = []
	editor.done.connect(func() -> void: ended.append(true))
	var cancel: InputEventAction = InputEventAction.new()
	cancel.action = &"ui_cancel"
	cancel.pressed = true
	get_viewport().gui_release_focus()
	Input.parse_input_event(cancel)
	Input.flush_buffered_events()
	await get_tree().process_frame
	_check(ended == [true], "Esc / B finishes")
	editor._on_delete()
	_check(not SaveManager.profile(id).is_empty(), "the first delete press only asks")
	editor._on_delete()
	_check(SaveManager.profile(id).is_empty(), "the second deletes")
	editor.queue_free()
	await get_tree().process_frame


## Opening and closing the editor 20 times leaves no orphan nodes; 20 quick adds and deletes leave nothing.
func _churn() -> void:
	await get_tree().process_frame
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 20:
		var editor: ProfileEditor = EDITOR.instantiate() as ProfileEditor
		add_child(editor)
		await get_tree().process_frame
		editor.add_profile()
		editor.step_character(1)
		editor.queue_free()
		await get_tree().process_frame
	await get_tree().process_frame
	var left: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) - orphans
	_check(left <= 0, "20 editors opened and closed leave no orphan nodes (%d)" % left)
	_check(SaveManager.profiles().size() == 20, "20 profiles added")
	for item: Dictionary in SaveManager.profiles():
		SaveManager.delete_profile(item["id"])
	_check(SaveManager.profiles().is_empty(), "and all deleted")


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		print("FAIL ", what)
