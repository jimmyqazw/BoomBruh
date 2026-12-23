class_name ProfileEditor
extends Control
## Players' profiles (T-702): add, rename, pick a character from the catalog, dress it (ThemePicker), delete.
## Keyboard, pads, mouse and touch all work: arrows / stick walk the buttons, Enter / A presses, Esc / B is done.
## Everything is written by SaveManager (names, characters) and ThemeManager (looks) the moment it changes.

signal done

var _list: VBoxContainer
var _add: Button
var _name: LineEdit
var _character: Label
var _picker: ThemePicker
var _delete: Button
var _group: ButtonGroup = ButtonGroup.new()
var _selected: String = ""
var _confirm_delete: bool = false
var _right: Control


func _ready() -> void:
	theme = MenuStyle.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	SaveManager.restore_looks()
	var shade: ColorRect = ColorRect.new()
	shade.color = Color(0.08, 0.06, 0.05, 0.82)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		frame.add_theme_constant_override("margin_" + side, 28)
	add_child(frame)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 14)
	frame.add_child(rows)
	var head: Label = MenuStyle.title("玩家設定檔", 34)
	head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rows.add_child(head)
	var columns: HBoxContainer = HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 18)
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(columns)
	var left: PanelContainer = PanelContainer.new()
	left.custom_minimum_size = Vector2(260, 0)
	columns.add_child(left)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 8)
	scroll.add_child(_list)
	_right = VBoxContainer.new()
	_right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_right.add_theme_constant_override(&"separation", 10)
	columns.add_child(_right)
	var name_row: HBoxContainer = HBoxContainer.new()
	_right.add_child(name_row)
	var name_label: Label = Label.new()
	name_label.text = "名字"
	name_row.add_child(name_label)
	_name = LineEdit.new()
	_name.max_length = SaveManager.MAX_NAME
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.text_submitted.connect(_on_name)
	_name.focus_exited.connect(func() -> void: _on_name(_name.text))
	name_row.add_child(_name)
	var character_row: HBoxContainer = HBoxContainer.new()
	character_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_right.add_child(character_row)
	var character_label: Label = Label.new()
	character_label.text = "角色"
	character_row.add_child(character_label)
	character_row.add_child(_button("◀", step_character.bind(-1)))
	_character = Label.new()
	_character.custom_minimum_size = Vector2(200, 0)
	_character.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	character_row.add_child(_character)
	character_row.add_child(_button("▶", step_character.bind(1)))
	_picker = load("res://scenes/ui/theme_picker.tscn").instantiate() as ThemePicker
	_picker.focusable = true
	_picker.closable = false
	_picker.model_of = _model_of
	var dress: ScrollContainer = ScrollContainer.new()                 # the look panel is tall: it scrolls, the buttons stay
	dress.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dress.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dress.follow_focus = true
	_right.add_child(dress)
	_picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dress.add_child(_picker)
	var bottom: HBoxContainer = HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_END
	bottom.add_theme_constant_override(&"separation", 12)
	rows.add_child(bottom)
	_delete = _button("刪除這位玩家", _on_delete)
	bottom.add_child(_delete)
	bottom.add_child(_button("完成", finish))
	_add = _button("＋ 新增玩家", add_profile)
	SaveManager.profiles_changed.connect(_rebuild_list)
	_rebuild_list()
	var all: Array[Dictionary] = SaveManager.profiles()
	select(all[0]["id"] if not all.is_empty() else "")
	(_list.get_child(0) as Control).grab_focus.call_deferred()


func _exit_tree() -> void:
	if SaveManager.profiles_changed.is_connected(_rebuild_list):
		SaveManager.profiles_changed.disconnect(_rebuild_list)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and not _name.has_focus():
		finish()
		get_viewport().set_input_as_handled()


func selected() -> String:
	return _selected


func select(id: String) -> void:
	_selected = id
	_confirm_delete = false
	_delete.text = "刪除這位玩家"
	var item: Dictionary = SaveManager.profile(id)
	_right.visible = not item.is_empty()
	_delete.disabled = item.is_empty()
	for button: Node in _list.get_children():
		if button is Button and button.has_meta(&"profile"):
			(button as Button).set_pressed_no_signal(button.get_meta(&"profile") == id)
	if item.is_empty():
		return
	_name.text = item["name"]
	_show_character(StringName(item["character"]))
	var owner: String = SaveManager.owner_of(id)
	_picker.owners = {owner: item["name"]}
	_picker.owner_id = owner
	_picker.open()
	_picker.show_owner(owner)


func add_profile() -> String:
	var id: String = SaveManager.create_profile()
	if not id.is_empty():
		select(id)
		_name.grab_focus.call_deferred()
		_name.select_all.call_deferred()
	return id


## The next (+1) or previous (-1) selectable character for the profile shown.
func step_character(step: int) -> void:
	var all: Array[CharacterEntry] = ContentCatalog.characters()
	if all.is_empty() or _selected.is_empty():
		return
	var now: StringName = StringName(SaveManager.profile(_selected).get("character", ""))
	var at: int = 0
	for i: int in all.size():
		if all[i].character_id == now:
			at = i
	var next: StringName = all[posmod(at + step, all.size())].character_id
	SaveManager.set_character(_selected, next)
	_show_character(next)
	_picker.refresh()


func finish() -> void:
	_on_name(_name.text)
	done.emit()


func _show_character(id: StringName) -> void:
	var entry: CharacterEntry = ContentCatalog.character(id)
	_character.text = entry.title() if entry != null else String(id)


func _model_of(_owner: String) -> String:
	var entry: CharacterEntry = ContentCatalog.character(StringName(SaveManager.profile(_selected).get("character", "")))
	return ModelQuality.path(entry.model_path) if entry != null else ""


func _on_name(text: String) -> void:
	if _selected.is_empty() or SaveManager.profile(_selected).get("name", "") == text:
		return
	SaveManager.rename_profile(_selected, text)
	_name.text = SaveManager.profile(_selected).get("name", text)


## The first press asks, the second deletes.
func _on_delete() -> void:
	if _selected.is_empty():
		return
	if not _confirm_delete:
		_confirm_delete = true
		_delete.text = "再按一次確認刪除"
		return
	var gone: String = _selected
	SaveManager.delete_profile(gone)
	var all: Array[Dictionary] = SaveManager.profiles()
	select(all[0]["id"] if not all.is_empty() else "")
	(_list.get_child(0) as Control).grab_focus.call_deferred()


func _rebuild_list() -> void:
	if _add.get_parent() == _list:
		_list.remove_child(_add)
	for old: Node in _list.get_children():
		_list.remove_child(old)
		old.queue_free()
	for item: Dictionary in SaveManager.profiles():
		var button: Button = _button(item["name"], select.bind(item["id"]))
		button.toggle_mode = true
		button.button_group = _group
		button.set_meta(&"profile", item["id"])
		button.set_pressed_no_signal(item["id"] == _selected)
		_list.add_child(button)
	_add.disabled = SaveManager.profiles().size() >= SaveManager.MAX_PROFILES
	_list.add_child(_add)


func _button(text: String, action: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(action)
	return button
