extends "res://tests/parity/feel_lab.gd"
## Sliders for tests/play_models.tscn: the feel lab's game values, changed while playing. Reuses the
## feel lab's value list and saving; only the screen and the live objects differ.
## T (or F4) shows or hides the panel, C (or F5) switches the close camera that follows player 1.
## Self-test: godot --headless --path . res://tests/play_models.tscn -- --bots=0 --tuner-selftest

const PANEL_WIDTH: float = 400.0
## Tab per feel lab station: run, jump, throw, blast, punch, ice.
const STATION_TAB: Array[int] = [0, 0, 1, 2, 1, 0]
const TABS: Array[String] = ["移動", "拳投", "爆炸"]

## Untouched copies of the shared resources: linked values are scaled from these.
var _clean: Dictionary = {}
var _clean_blasts: Dictionary = {}
var _tabs: TabContainer
var _box: PanelContainer
var _note: Label
var _close: Camera3D
var _target: SpazBody


func _ready() -> void:
	_sets[1] = _values_from_config()
	_sets[0] = _sets[1].duplicate()
	_sets[0].merge(_load_presets().get("original", {}), true)
	# feel_presets.json does not list every slider; the saved record knows the original of those.
	var tuned: Dictionary = _load_tuning().get("tuned", {})
	for id: String in tuned:
		if _sets[0].has(id):
			_sets[0][id] = float(tuned[id].get("original", _sets[0][id]))
	_sets[2] = _sets[1].duplicate()
	_remember_clean()
	_build_ui()
	_close = Camera3D.new()
	_close.fov = 40.0
	add_child(_close)
	_refresh_ui()
	if OS.get_cmdline_user_args().has("--tuner-selftest"):
		_selftest.call_deferred()


func _process(delta: float) -> void:
	if not _close.current:
		return
	if not is_instance_valid(_target) or not _target.is_inside_tree() or _target.is_queued_for_deletion():
		_target = _find_player()
		if _target == null:
			return
	if not _target.global_position.is_finite():
		return
	# The panel covers the right side, so the player is kept left of the middle.
	var aim: Vector3 = _target.global_position + Vector3(0.75 if _box.visible else 0.0, 0.1, 0.0)
	var goal: Vector3 = aim + Vector3(0.0, 1.7, 4.2)
	var near: bool = _close.global_position.distance_to(goal) < 6.0
	_close.global_position = _close.global_position.lerp(goal, 1.0 - exp(-10.0 * clampf(delta, 0.0, 0.1))) if near else goal
	_close.global_rotation = Vector3(-atan2(1.7, 4.2), 0.0, 0.0)


func _find_player() -> SpazBody:
	for node: Node in get_tree().get_nodes_in_group(&"play_models_body"):
		var movement: MovementComponent = node.get_node_or_null(^"Movement") as MovementComponent
		if movement != null and movement.player_slot == 1 and not movement.control is ScriptedControlSource:
			return node as SpazBody
	return null


# ------------------------------------------------------------------- values
func _remember_clean() -> void:
	_clean = {"feel": BASE_FEEL.duplicate(), "weapon": BASE_WEAPON.duplicate(), "character": BASE_CHARACTER.duplicate()}
	for path: String in OTHER_BLASTS:
		_clean_blasts[path] = (load("res://" + path) as Resource).duplicate()


## Writes into the resources the running game shares, so every character feels it at once.
func _write(param: Dictionary, value: float) -> void:
	if not is_finite(value):
		return
	match String(param.owner):
		"feel":
			BASE_FEEL.set(param.id, value)
			_write_linked(param, value, BASE_FEEL, _clean.feel)
		"character":
			BASE_CHARACTER.set(param.id, value)
			_write_linked(param, value, BASE_CHARACTER, _clean.character)
		"weapon":
			BASE_WEAPON.set(param.id, value)
			var before: float = float(_clean.weapon.get(param.id))
			if before > 0.0:
				for path: String in OTHER_BLASTS:
					(load("res://" + path) as Resource).set(param.id, float(_clean_blasts[path].get(param.id)) * value / before)
		"world":
			super(param, value)


func set_param(id: String, value: float) -> void:
	if not is_finite(value):
		return
	for param: Dictionary in PARAMS:
		if param.id == id:
			_sets[2][id] = clampf(value, float(param.min), float(param.max))
			_write(param, _sets[2][id])
	_message = ""
	_refresh_ui()


func _apply_set(_index: int) -> void:
	for param: Dictionary in PARAMS:
		_write(param, float(_sets[2][param.id]))
	_refresh_ui()


## Back to what the project has saved.
func _reset_po_set() -> void:
	super()
	_say("已回到上次儲存的值")


## This tab back to the original game's values.
func restore_station() -> void:
	for param: Dictionary in PARAMS:
		if _tab_of(param) == _tabs.current_tab:
			_sets[2][param.id] = _sets[0][param.id]
	_apply_set(2)
	_say("本頁已換回預設值，按「儲存」才會寫進專案")


func _tab_of(param: Dictionary) -> int:
	return STATION_TAB[int((param.st as Array)[0])]


# ------------------------------------------------------------------- saving
func save_all() -> bool:
	if not save_tuning():
		return false
	if _root == "res://":
		_remember_clean()
	_refresh_ui()
	return true


# ------------------------------------------------------------------- screen
func _build_ui() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 11
	add_child(layer)
	_box = PanelContainer.new()
	_box.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_box.offset_left = -PANEL_WIDTH - 8.0
	_box.offset_right = -8.0
	_box.offset_top = 8.0
	_box.offset_bottom = -8.0
	var back: StyleBoxFlat = StyleBoxFlat.new()
	back.bg_color = Color(0.1, 0.11, 0.14, 0.86)
	back.set_corner_radius_all(8)
	back.set_content_margin_all(10.0)
	_box.add_theme_stylebox_override(&"panel", back)
	layer.add_child(_box)
	var column: VBoxContainer = VBoxContainer.new()
	_box.add_child(column)
	_status = Label.new()
	_status.text = "T 收起面板　C 近／遠鏡頭"
	column.add_child(_status)
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tabs.tab_focus_mode = Control.FOCUS_NONE
	column.add_child(_tabs)
	var lists: Array[VBoxContainer] = []
	for title: String in TABS:
		var scroll: ScrollContainer = ScrollContainer.new()
		scroll.name = title
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.focus_mode = Control.FOCUS_NONE
		_tabs.add_child(scroll)
		var list: VBoxContainer = VBoxContainer.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(list)
		lists.append(list)
	for index: int in lists.size():
		var about: Label = Label.new()
		about.text = "影響全部角色的實際手感"
		about.modulate = Color(1.0, 0.85, 0.5)
		lists[index].add_child(about)
	for param: Dictionary in PARAMS:
		_add_row(lists[_tab_of(param)], param)
	_note = Label.new()
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.custom_minimum_size = Vector2(PANEL_WIDTH - 30.0, 0.0)
	column.add_child(_note)
	var buttons: HBoxContainer = HBoxContainer.new()
	for spec: Array in [["儲存", save_all], ["放棄未儲存", _reset_po_set], ["本頁恢復預設", restore_station]]:
		var button: Button = Button.new()
		button.text = spec[0]
		button.focus_mode = Control.FOCUS_NONE
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(spec[1])
		buttons.add_child(button)
	column.add_child(buttons)


func _add_row(list: VBoxContainer, param: Dictionary) -> void:
	var label: Label = Label.new()
	var slider: HSlider = HSlider.new()
	slider.min_value = float(param.min)
	slider.max_value = float(param.max)
	slider.step = float(param.step)
	slider.custom_minimum_size = Vector2(0.0, 20.0)
	slider.focus_mode = Control.FOCUS_NONE
	slider.scrollable = false
	slider.value_changed.connect(func(v: float) -> void: set_param(String(param.id), v))
	list.add_child(label)
	list.add_child(slider)
	_ui_rows[param.id] = [null, label, slider]


func _refresh_ui() -> void:
	if _tabs == null:
		return
	var unsaved: int = 0
	for param: Dictionary in PARAMS:
		unsaved += _show_value(param, float(_sets[2][param.id]), float(_sets[1][param.id]), float(_sets[0][param.id]), "原版")
	_note.text = _message if not _message.is_empty() else ("有 %d 項還沒儲存" % unsaved if unsaved > 0 else "全部已儲存")


func _show_value(param: Dictionary, value: float, saved: float, base: float, base_name: String) -> int:
	var changed: bool = not _same(value, saved)
	var label: Label = _ui_rows[param.id][1]
	label.text = "%s%s：%s（%s %s）" % ["● " if changed else "", param.label, _short(value), base_name, _short(base)]
	(_ui_rows[param.id][2] as HSlider).set_value_no_signal(value)
	return 1 if changed else 0


func _unhandled_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_F4 or key.keycode == KEY_T:  # macOS keeps F4 and F5 for itself unless fn is held
		_box.visible = not _box.visible
	elif key.keycode == KEY_F5 or key.keycode == KEY_C:
		toggle_camera()
	else:
		return
	get_viewport().set_input_as_handled()


func toggle_camera() -> void:
	if _close.current:
		_close.clear_current(true)
	else:
		_close.make_current()


# ---------------------------------------------------------------- self-test
func _selftest() -> void:
	for _frame: int in 60:
		await get_tree().physics_frame
	_target = _find_player()
	_check(_target != null, "player 1 is found")
	if _target == null:
		get_tree().quit(1)
		return
	_check(_target.model != null, "player 1 wears a model")
	var feel: FeelConfig = BASE_FEEL  # `BASE_FEEL.x` would be fixed at compile time
	var movement: MovementComponent = _target.get_node("Movement") as MovementComponent
	set_param("run_speed", 9.0)
	set_param("throw_speed", float(_sets[1].throw_speed) * 1.5)
	_check(_same(movement.feel_config.run_speed, 9.0), "run speed reaches the running game")
	_check(absf(feel.idle_throw_speed - float(_clean.feel.idle_throw_speed) * 1.5) < 0.01, "linked values keep their ratio")
	set_param("explosion_impulse", float(_sets[1].explosion_impulse) * 1.5)
	_check(absf(float(load("res://" + OTHER_BLASTS[0]).explosion_impulse) - float(_clean_blasts[OTHER_BLASTS[0]].explosion_impulse) * 1.5) < 0.01, "other bombs follow")
	_reset_po_set()
	_check(_same(movement.feel_config.run_speed, _sets[1].run_speed) and _same(feel.idle_throw_speed, _clean.feel.idle_throw_speed), "discard restores the saved values")
	_save_test()
	print("PLAY_TUNER self-test: %s" % ("PASS" if _selftest_failures == 0 else "%d FAILED" % _selftest_failures))
	get_tree().quit(mini(_selftest_failures, 1))


## Saves into a scratch copy; the project's own files stay untouched.
func _save_test() -> void:
	var files: Array[String] = OTHER_BLASTS.duplicate()
	files.append_array(OWNER_FILES.values())
	files.append(TUNING_FILE)
	var before: Dictionary = {}
	var scratch: String = "user://tuner_selftest"
	for path: String in files:
		before[path] = FileAccess.get_file_as_string("res://" + path)
		DirAccess.make_dir_recursive_absolute(scratch.path_join(path).get_base_dir())
		var copy: FileAccess = FileAccess.open(scratch.path_join(path), FileAccess.WRITE)
		copy.store_string(before[path])
		copy.close()
	_root = scratch
	var old: Dictionary = _load_tuning().get("tuned", {})
	set_param("jump_height", 0.6)
	_check(save_all(), "saving works")
	var tuned: Dictionary = _load_tuning().get("tuned", {})
	_check(tuned.has("jump_height"), "the change is recorded")
	for id: String in old:
		_check(tuned.has(id), "%s keeps its record" % id)
	var texts: Dictionary = {}
	var found: RegExMatch = _find_key(texts, OWNER_FILES.feel, "jump_height")
	_check(found != null and _same(found.get_string(2).to_float(), 0.6), "jump_height is written")
	_check(save_all() and _message == "沒有變更", "saving twice changes nothing")
	for path: String in files:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(scratch.path_join(path)))
		_check(FileAccess.get_file_as_string("res://" + path) == before[path], "%s is untouched" % path)
	_root = "res://"
