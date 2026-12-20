extends "res://tests/parity/feel_lab.gd"
## Sliders for tests/play_models.tscn: the teddy bear's motion plus the feel lab's game values, changed
## while playing. Reuses the feel lab's value list and saving; only the screen and the live objects differ.
## T (or F4) shows or hides the panel, C (or F5) switches the close camera that follows player 1.
## Self-test: godot --headless --path . res://tests/play_models.tscn -- --bots=0 --tuner-selftest

const MOTION_FILE: String = "config/motion_teddy_bear.tres"
const MOTION_PREFIX: String = "teddy_bear."
const PANEL_WIDTH: float = 400.0
const MOTION: Array[Dictionary] = [
	{"id": "head_stiffness", "label": "頭部硬度（越小越晃）", "min": 0.0, "max": 100.0, "step": 1.0, "tab": 0},
	{"id": "arm_stiffness", "label": "手臂硬度（越小越甩）", "min": 0.0, "max": 100.0, "step": 1.0, "tab": 0},
	{"id": "body_stiffness", "label": "身體硬度（越小越搖）", "min": 0.0, "max": 100.0, "step": 1.0, "tab": 0},
	{"id": "bounce", "label": "回彈（越大晃越久）", "min": 0.0, "max": 100.0, "step": 1.0, "tab": 0},
	{"id": "droop", "label": "頭手下垂感", "min": 0.0, "max": 100.0, "step": 1.0, "tab": 0},
	{"id": "flinch_strength", "label": "被打時甩動", "min": 0.0, "max": 10.0, "step": 0.1, "tab": 0},
	{"id": "arm_hang", "label": "站立手臂貼近身體（度）", "min": 0.0, "max": 40.0, "step": 1.0, "tab": 0},
	{"id": "elbow_idle", "label": "站立手肘彎曲（度）", "min": 0.0, "max": 120.0, "step": 1.0, "tab": 0},
	{"id": "arm_swing", "label": "走跑擺臂幅度", "min": 0.0, "max": 3.0, "step": 0.05, "tab": 1},
	{"id": "elbow_run", "label": "跑步手肘彎曲（度）", "min": 0.0, "max": 120.0, "step": 1.0, "tab": 1},
	{"id": "body_sway", "label": "身體左右搖擺", "min": 0.0, "max": 3.0, "step": 0.05, "tab": 1},
	{"id": "body_bob", "label": "身體上下彈", "min": 0.0, "max": 3.0, "step": 0.05, "tab": 1},
	{"id": "run_lean", "label": "跑步前傾", "min": 0.0, "max": 3.0, "step": 0.05, "tab": 1},
	{"id": "leg_swing", "label": "腿擺動角度（度）", "min": 0.0, "max": 60.0, "step": 1.0, "tab": 1},
	{"id": "step_height", "label": "抬腳高度", "min": 0.0, "max": 3.0, "step": 0.05, "tab": 1},
	{"id": "step_time", "label": "每步時間（越小腳步越快）", "min": 0.5, "max": 2.0, "step": 0.05, "tab": 1},
	{"id": "punch_slowdown", "label": "出拳動作放慢", "min": 1.0, "max": 3.0, "step": 0.05, "tab": 1},
	{"id": "punch_size", "label": "出拳身體幅度", "min": 0.0, "max": 2.0, "step": 0.05, "tab": 1},
	{"id": "elbow_punch", "label": "出拳前手肘收多緊（度）", "min": 0.0, "max": 130.0, "step": 1.0, "tab": 1},
]
## Tab per feel lab station: run, jump, throw, blast, punch, ice.
const STATION_TAB: Array[int] = [2, 2, 3, 4, 3, 2]
const TABS: Array[String] = ["柔軟", "動作", "移動", "拳投", "爆炸"]

var _live_motion: ModelMotion
var _motion_default: ModelMotion = ModelMotion.new()
var _motion_saved: Dictionary = {}
## Untouched copies of the shared resources: linked values are scaled from these.
var _clean: Dictionary = {}
var _clean_blasts: Dictionary = {}
var _tabs: TabContainer
var _box: PanelContainer
var _note: Label
var _close: Camera3D
var _target: CharacterBody3D


func _ready() -> void:
	_live_motion = load("res://" + MOTION_FILE) as ModelMotion
	if _live_motion == null:
		push_warning("play_tuner: %s is missing, the motion sliders are not saved" % MOTION_FILE)
		_live_motion = ModelMotion.new()
	for param: Dictionary in MOTION:
		_motion_saved[param.id] = float(_live_motion.get(param.id))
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
	# The panel covers the right side, so the bear is kept left of the middle.
	var aim: Vector3 = _target.global_position + Vector3(0.75 if _box.visible else 0.0, 0.1, 0.0)
	var goal: Vector3 = aim + Vector3(0.0, 1.7, 4.2)
	var near: bool = _close.global_position.distance_to(goal) < 6.0
	_close.global_position = _close.global_position.lerp(goal, 1.0 - exp(-10.0 * clampf(delta, 0.0, 0.1))) if near else goal
	_close.global_rotation = Vector3(-atan2(1.7, 4.2), 0.0, 0.0)


func _find_player() -> CharacterBody3D:
	for node: Node in get_parent().find_children("*", "CharacterBody3D", true, false):
		var movement: MovementComponent = node.get_node_or_null("Movement") as MovementComponent
		if movement != null and movement.player_slot == 1 and not movement.control is ScriptedControlSource:
			return node as CharacterBody3D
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
	for param: Dictionary in MOTION:
		if param.id == id:
			_live_motion.set(id, clampf(value, float(param.min), float(param.max)))
	_message = ""
	_refresh_ui()


func _apply_set(_index: int) -> void:
	for param: Dictionary in PARAMS:
		_write(param, float(_sets[2][param.id]))
	_refresh_ui()


## Back to what the project has saved.
func _reset_po_set() -> void:
	for param: Dictionary in MOTION:
		_live_motion.set(param.id, _motion_saved[param.id])
	super()
	_say("已回到上次儲存的值")


## This tab back to the default motion, or to the original game's values.
func restore_station() -> void:
	for param: Dictionary in MOTION:
		if int(param.tab) == _tabs.current_tab:
			_live_motion.set(param.id, _motion_default.get(param.id))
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
	var game: String = "" if _message == "沒有變更" else _message.trim_prefix("已儲存並套用：")
	var texts: Dictionary = {}
	var record: Dictionary = _load_tuning()
	var tuned: Dictionary = record.get("tuned", {})
	var changes: PackedStringArray = []
	for param: Dictionary in MOTION:
		var value: float = float(_live_motion.get(param.id))
		var key: String = MOTION_PREFIX + String(param.id)
		if _same(value, _motion_saved[param.id]):
			continue
		if not _patch(texts, MOTION_FILE, param.id, value):
			_say("熊的動作儲存失敗：%s 缺少 %s" % [MOTION_FILE, param.id])
			return false
		changes.append("%s %s → %s" % [param.label, _short(_motion_saved[param.id]), _short(value)])
		if _same(value, float(_motion_default.get(param.id))):
			tuned.erase(key)
		else:
			tuned[key] = {"label": "毛絨熊：" + String(param.label), "file": MOTION_FILE, "key": param.id,
				"value": value, "original": float(_motion_default.get(param.id))}
	if changes.is_empty():
		_say("沒有變更" if game.is_empty() else "已儲存：" + game)
		return true
	record["tuned"] = tuned
	record["saved_at"] = Time.get_datetime_string_from_system(false, true)
	record["last_change"] = changes if game.is_empty() else PackedStringArray(Array(game.split("、")) + Array(changes))
	texts[TUNING_FILE] = JSON.stringify(record, "\t", false) + "\n"
	for path: String in texts:
		var file: FileAccess = FileAccess.open(_root.path_join(path), FileAccess.WRITE)
		if file == null or not file.store_string(texts[path]):
			_say("無法寫入 %s" % path)
			return false
		file.close()
	for param: Dictionary in MOTION:
		_motion_saved[param.id] = float(_live_motion.get(param.id))
	_say("已儲存 %d 項動作%s" % [changes.size(), "" if game.is_empty() else "，以及：" + game])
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
		about.text = "只改毛絨熊的外觀動作" if index < 2 else "影響全部角色的實際手感"
		about.modulate = Color(1.0, 0.85, 0.5)
		lists[index].add_child(about)
	for param: Dictionary in MOTION:
		_add_row(lists[int(param.tab)], param)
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
	for param: Dictionary in MOTION:
		unsaved += _show_value(param, float(_live_motion.get(param.id)), _motion_saved[param.id], float(_motion_default.get(param.id)), "預設")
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
	var bear: ModelAnimator = null
	_target = _find_player()
	_check(_target != null, "player 1 is found")
	if _target != null:
		bear = _target.get_node_or_null("Model/Animator") as ModelAnimator
	_check(bear != null and bear.motion == _live_motion, "the bear reads the slider values")
	for param: Dictionary in MOTION:
		for value: float in [float(param.min), float(param.max)]:
			set_param(param.id, value)
			_check(_same(float(_live_motion.get(param.id)), value) and _live_motion.is_valid(), "%s = %s" % [param.id, value])
			for _frame: int in 4:
				await get_tree().process_frame
			if bear != null:
				for bone: int in bear.skeleton.get_bone_count():
					if not bear.skeleton.get_bone_global_pose(bone).is_finite():
						_check(false, "%s = %s breaks bone %d" % [param.id, value, bone])
		_live_motion.set(param.id, _motion_saved[param.id])
	set_param("arm_hang", NAN)
	_check(_same(_live_motion.arm_hang, _motion_saved.arm_hang), "NaN is refused")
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
	files.append_array([TUNING_FILE, MOTION_FILE])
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
	set_param("bounce", 70.0)
	set_param("jump_height", 0.6)
	_check(save_all(), "saving works")
	var tuned: Dictionary = _load_tuning().get("tuned", {})
	_check(tuned.has(MOTION_PREFIX + "bounce") and tuned.has("jump_height"), "both kinds are recorded")
	for id: String in old:
		_check(tuned.has(id), "%s keeps its record" % id)
	var texts: Dictionary = {}
	for pair: Array in [[MOTION_FILE, "bounce", 70.0], [OWNER_FILES.feel, "jump_height", 0.6]]:
		var found: RegExMatch = _find_key(texts, pair[0], pair[1])
		_check(found != null and _same(found.get_string(2).to_float(), pair[2]), "%s is written" % pair[1])
	_check(save_all() and _message == "沒有變更", "saving twice changes nothing")
	for path: String in files:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(scratch.path_join(path)))
		_check(FileAccess.get_file_as_string("res://" + path) == before[path], "%s is untouched" % path)
	_root = "res://"
