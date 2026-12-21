extends Node3D
## T-505 R2: character themes, own colours, rim light, saving, and the panel.
## GODOT_MCP_RUNTIME=0 godot --headless --fixed-fps 60 --path . res://tests/test_themes.tscn

const BODY: PackedScene = preload("res://scenes/characters/player_graybox.tscn")
const PICKER: PackedScene = preload("res://scenes/ui/theme_picker.tscn")
const PATH: String = "res://assets/models/characters/%s/%s.glb"
const CHARACTERS: Array[String] = ["teddy_bear", "plush_penguin", "plush_dog", "plush_cow", "plush_cat", "plush_raccoon", "tabby_cat", "chubby_penguin", "googly_penguin"]
const SAVE: String = "user://test_themes.cfg"

var _checks: int = 0
var _failures: int = 0


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	ThemeManager.clear()
	_files()
	await _on_bodies()
	_bad_values()
	_saving()
	await _panel()
	await _cycles()
	ThemeManager.clear()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	print("T-505 THEMES %d/%d checks passed" % [_checks - _failures, _checks])
	get_tree().quit(1 if _failures > 0 else 0)


func _files() -> void:
	var list: Array[ThemeConfig] = ThemeManager.themes()
	_check(list.size() >= 3 and list[0].theme_id == ThemeManager.ORIGINAL, "%d themes, the original first" % list.size())
	var ids: Dictionary[StringName, bool] = {}
	for entry: ThemeConfig in list:
		ids[entry.theme_id] = true
		_check(entry.is_valid() and not entry.display_name.is_empty(), "%s is valid and has a name" % entry.theme_id)
	_check(ids.size() == list.size(), "no id twice")
	_check(not list[0].recolor and list[0].rim_light_energy == 0.0 and list[0].pattern == null, "the original changes nothing")
	for id: String in CHARACTERS:
		for suffix: String in ModelQuality.SUFFIXES:
			var mask: Texture2D = load((PATH % [id, id + suffix]).get_basename() + "_mask.png") as Texture2D
			var light: Vector2 = ThemeManager._light_of(id + suffix)
			_check(mask != null and light != Vector2(0.5, 0.5), "%s%s: colour areas and their brightness %s" % [id, suffix, light])


func _on_bodies() -> void:
	var one: SpazBody = _spawn("teddy_bear", 0.0)
	var two: SpazBody = _spawn("plush_cat", 2.0)
	await _frames(5)
	ThemeManager.dress(one, "P1")
	ThemeManager.dress(two, "P2")
	_check(_param(one, &"recolor") == 0.0 and _param(one, &"rim_strength") == 0.0, "starts with the original look")
	ThemeManager.choose("P1", &"denim")
	var denim: ThemeConfig = ThemeManager.theme(&"denim")
	_check(_param(one, &"recolor") == 1.0 and _param(one, &"primary") == denim.primary_color and _param(one, &"pattern_map") == denim.pattern,
		"a chosen theme shows at once")
	_check(_param(two, &"recolor") == 0.0, "the other player keeps their look")
	ThemeManager.choose("P1", &"velvet")
	_check(_param(one, &"primary") == ThemeManager.theme(&"velvet").primary_color, "swapped for a second theme")
	ThemeManager.set_colors("P1", Color.RED, Color.BLUE)
	_check(_param(one, &"primary") == Color.RED and _param(one, &"secondary") == Color.BLUE, "own main and second colour")
	_check(_param(one, &"pattern_map") == ThemeManager.theme(&"velvet").pattern, "own colours keep the theme's cloth")
	_check(ThemeManager.theme(&"velvet").primary_color != Color.RED, "the theme file itself is untouched")
	ThemeManager.set_rim("P1", 0.7)
	_check(is_equal_approx(_param(one, &"rim_strength") as float, 0.7), "rim light changes at once")
	one.model = load(PATH % ["plush_dog", "plush_dog"]) as PackedScene
	_check(_param(one, &"primary") == Color.RED and (_param(one, &"mask_map") as Texture2D).resource_path.ends_with("plush_dog_mask.png"),
		"another character wears the same look with its own areas")
	one.visual.set_flash(1.0)
	_check(_param(one, &"flash") == 1.0, "the hit flash still works on a theme")
	one.model = null
	_check(_param(one, &"recolor") == 0.0, "graybox shapes wear no theme")
	one.model = load(PATH % ["teddy_bear", "teddy_bear"]) as PackedScene
	_check(_param(one, &"recolor") == 1.0, "back on the model")
	one.queue_free()
	await _frames(2)
	one = _spawn("teddy_bear", 0.0)
	await _frames(2)
	ThemeManager.dress(one, "P1")
	_check(_param(one, &"primary") == Color.RED, "kept after a respawn")
	ThemeManager.choose("P1", ThemeManager.ORIGINAL)
	_check(_param(one, &"recolor") == 0.0 and _param(one, &"rim_strength") == 0.0, "back to the original")
	ThemeManager.set_colors("P1", Color.GREEN, Color.WHITE)
	_check(_param(one, &"recolor") == 1.0 and _param(one, &"primary") == Color.GREEN, "own colours without a theme")
	one.queue_free()
	two.queue_free()
	await _frames(2)


func _bad_values() -> void:
	ThemeManager.choose("X", &"no_such_theme")
	_check(ThemeManager.choice("X").theme_id == ThemeManager.ORIGINAL, "unknown theme gives the original")
	ThemeManager.set_colors("X", Color(NAN, 0, 0), Color.WHITE)
	_check(not ThemeManager.choice("X").own_colors, "broken colour ignored")
	ThemeManager.set_colors("X", Color(-5, 9, 0.5), Color.WHITE)
	_check(ThemeManager.choice("X").primary == Color(0, 1, 0.5), "colours clamp")
	ThemeManager.set_rim("X", NAN)
	_check(ThemeManager.choice("X").rim < 0.0, "broken rim light ignored")
	ThemeManager.set_rim("X", -500.0)
	var low: float = ThemeManager.choice("X").rim
	ThemeManager.set_rim("X", 999999.0)
	_check(low == 0.0 and ThemeManager.choice("X").rim == ThemeManager.MAX_RIM, "rim light clamps")
	ThemeManager.dress(null, "X")
	ThemeManager.paint(null, null, "")
	var paint: ShaderMaterial = ShaderMaterial.new()
	paint.shader = ThemePicker.SHADER
	var broken: ThemeConfig = ThemeConfig.new()
	broken.roughness = NAN
	broken.recolor = true
	ThemeManager.paint(paint, broken, "res://missing.glb")
	_check(not broken.is_valid() and paint.get_shader_parameter(&"recolor") == 0.0, "null, broken theme and missing model are harmless")


func _saving() -> void:
	ThemeManager.clear()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	ThemeManager.restore(SAVE)
	ThemeManager.choose("P1", &"tweed")
	ThemeManager.set_rim("P1", 0.4)
	ThemeManager.choose("P2", &"satin")
	ThemeManager.set_colors("P2", Color(0.2, 0.4, 0.6), Color(0.8, 0.6, 0.4))
	ThemeManager.clear()
	_check(ThemeManager.choice("P1").theme_id == ThemeManager.ORIGINAL, "forgotten in memory")
	ThemeManager.restore(SAVE)
	_check(ThemeManager.choice("P1").theme_id == &"tweed" and is_equal_approx(ThemeManager.choice("P1").rim, 0.4), "theme and rim light come back")
	_check(ThemeManager.choice("P2").own_colors and ThemeManager.choice("P2").primary.is_equal_approx(Color(0.2, 0.4, 0.6)), "own colours come back")
	for text: String in ["not a config [[[", "[character_themes]\nP1=5\nP2={\"theme\": 7, \"primary\": \"x\", \"rim\": \"y\"}\n"]:
		var file: FileAccess = FileAccess.open(SAVE, FileAccess.WRITE)
		file.store_string(text)
		file.close()
		ThemeManager.clear()
		ThemeManager.restore(SAVE)
		_check(ThemeManager.choice("P1").theme_id == ThemeManager.ORIGINAL and ThemeManager.choice("P2").theme_id == ThemeManager.ORIGINAL
			and not ThemeManager.choice("P2").own_colors and ThemeManager.choice("P2").rim < 0.0, "damaged file falls back to the original")
	ThemeManager.clear()


func _panel() -> void:
	var picker: ThemePicker = PICKER.instantiate() as ThemePicker
	picker.owners = {"P1": "1", "Bot": "2"}
	picker.model_of = func(id: String) -> String: return PATH % (["plush_cow", "plush_cow"] if id == "P1" else ["tabby_cat", "tabby_cat"])
	add_child(picker)
	_check(not picker.visible, "panel starts closed")
	picker.open()
	await _frames(2)
	_check(picker.visible and picker._paints.size() == 1 and picker._stand.get_child_count() == 1, "opens with one preview model")
	picker._themes[&"leather"].pressed.emit()
	_check(ThemeManager.choice("P1").theme_id == &"leather" and picker._paints[0].get_shader_parameter(&"recolor") == 1.0, "a theme button dresses player and preview")
	var trunk: MeshInstance3D = picker._stand.find_child("Torso", true, false) as MeshInstance3D
	for side: String in ["L", "R"]:
		var hand: MeshInstance3D = picker._stand.find_child("LowerArm_" + side, true, false) as MeshInstance3D
		var at: Vector3 = trunk.transform.affine_inverse() * (hand.transform * hand.mesh.get_aabb().get_center())
		_check(absf(at.x) > 0.2 and (at.x < 0.0) == (side == "L"), "preview hand %s is outside the body (%.2f)" % [side, at.x])
	var before: Basis = picker._stand.basis
	await _frames(20)
	_check(picker._stand.basis == before, "the preview stands still by itself")
	var middle: Vector2 = (picker._view.get_parent() as Control).get_global_rect().get_center()
	_mouse(middle, true)
	await _frames(2)
	_drag(middle + Vector2(60, 0), Vector2(60, 0))
	await _frames(2)
	_mouse(middle + Vector2(60, 0), false)
	await _frames(2)
	_check(is_equal_approx(wrapf(picker._angle.x - ThemePicker.FRONT.x, -PI, PI), 60 * ThemePicker.DRAG_SPEED), "dragging turns it")
	var turned: Vector2 = picker._angle
	_drag(middle, Vector2(-60, 0), false)
	await _frames(2)
	_check(picker._angle == turned, "moving without pressing does not")
	picker._turn_to(Vector2(0.0, 99999.0))
	picker._turn_to(Vector2(NAN, 0.0))
	_check(is_equal_approx(picker._angle.y, ThemePicker.MAX_TILT) and picker._stand.basis.is_finite(), "tilt clamps, broken angles ignored")
	picker._turn_to(ThemePicker.FRONT)
	picker._on_dye(Color.RED, 0)
	var pair: Array[Color] = ThemeManager.colors("P1")
	_check(pair[0] == Color.RED and pair[1] == ThemeManager.theme(&"leather").secondary_color, "a dye changes only its own colour")
	picker._rim.value = 0.6
	_check(is_equal_approx(ThemeManager.choice("P1").rim, 0.6), "the slider sets the rim light")
	picker.show_owner("Bot")
	_check(picker._shown_model.contains("tabby_cat") and picker._themes[ThemeManager.ORIGINAL].button_pressed, "the bots have a look of their own")
	picker.show_owner("nobody")
	_check(picker.owner_id == "Bot", "unknown owner ignored")
	picker.show_owner("P1")
	picker._on_reset()
	_check(not ThemeManager.choice("P1").own_colors and ThemeManager.choice("P1").theme_id == &"leather" and ThemeManager.choice("P1").rim < 0.0, "theme defaults again")
	for i: int in 10:
		picker.open()
		picker.close()
	_check(not picker.visible and picker._owner_row.get_child_count() == 2, "ten times open and closed")
	picker.model_of = Callable()
	picker.open()
	_check(picker._paints.is_empty(), "no model, no preview")
	picker.queue_free()
	await _frames(2)


func _mouse(at: Vector2, pressed: bool) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = pressed
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.position = at
	event.global_position = at
	get_viewport().push_input(event, true)


func _drag(to: Vector2, by: Vector2, held: bool = true) -> void:
	var event: InputEventMouseMotion = InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	event.position = to
	event.global_position = to
	event.relative = by
	get_viewport().push_input(event, true)


func _cycles() -> void:
	await _frames(5)
	var orphans: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for i: int in 20:
		var actor: SpazBody = _spawn(CHARACTERS[i % CHARACTERS.size()], 0.0)
		await _frames(1)
		ThemeManager.dress(actor, "P1")
		for k: int in 10:
			ThemeManager.next("P1", 1 if k % 3 else -1)
		if i % 2 == 0:
			actor.queue_free()
			ThemeManager.next("P1")  # in the frame it goes away
		else:
			actor.free()
			ThemeManager.next("P1")
		await _frames(1)
	await _frames(5)
	_check(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)) <= orphans, "20 spawns with 10 quick swaps leave no orphans")
	ThemeManager.dress(null, "")
	var seen: Dictionary[StringName, bool] = {}
	ThemeManager.choose("P1", ThemeManager.ORIGINAL)
	for i: int in ThemeManager.themes().size():
		seen[ThemeManager.choice("P1").theme_id] = true
		ThemeManager.next("P1")
	_check(seen.size() == ThemeManager.themes().size() and ThemeManager.choice("P1").theme_id == ThemeManager.ORIGINAL, "next goes once through all themes")


func _spawn(character: String, x: float) -> SpazBody:
	var actor: SpazBody = BODY.instantiate() as SpazBody
	actor.model = load(PATH % [character, character]) as PackedScene
	actor.position = Vector3(x, 1.0, 0.0)
	add_child(actor)
	return actor


func _param(actor: SpazBody, id: StringName) -> Variant:
	return (actor.visual.material_override as ShaderMaterial).get_shader_parameter(id)


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().process_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("T-505 %s: %s" % ["PASS" if ok else "FAIL", label])
