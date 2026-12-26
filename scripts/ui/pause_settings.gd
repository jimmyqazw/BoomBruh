class_name PauseSettings
extends Control
## The pause menu and the settings (T-705). In a game: resume, settings, leave. Settings: the volumes, the models'
## quality, full screen, the delay shown in online matches, and the keys of each input layout (press "改鍵" then the new key or pad button; the action
## that had it takes the old one). Everything is applied and saved at once (GameSettings). It keeps running while
## the game is paused. Esc / B goes back a page, and from the first page closes.

signal resumed
signal leave_requested
signal closed

var in_game: bool = true

var _pages: Dictionary[StringName, Control] = {}
var _page: StringName = &""
var _sliders: Dictionary[StringName, HSlider] = {}
var _quality: OptionButton
var _fullscreen: CheckButton
var _latency: CheckButton
var _loss: CheckButton
var _share: CheckButton
var _key_list: VBoxContainer
var _layout_tabs: HBoxContainer
var _layout_id: StringName = &"keyboard_main"
## The action waiting for its new key, or &"".
var _waiting: StringName = &""
var _waiting_button: Button
var _first: Dictionary[StringName, Control] = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = MenuStyle.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade: ColorRect = ColorRect.new()
	shade.color = Color(0.08, 0.06, 0.05, 0.72)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	_pages[&"pause"] = _build_pause()
	_pages[&"settings"] = _build_settings()
	_pages[&"keys"] = _build_keys()
	for key: StringName in _pages:
		var centre: CenterContainer = CenterContainer.new()
		centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		centre.add_child(_pages[key])
		add_child(centre)
	show_page(&"pause" if in_game else &"settings")


func page() -> StringName:
	return _page


func show_page(key: StringName) -> void:
	if not _pages.has(key):
		return
	_cancel_wait()
	_page = key
	for each: StringName in _pages:
		_pages[each].get_parent().visible = each == key
	if key == &"settings":
		_sync_settings()
	elif key == &"keys":
		_fill_keys()
	if _first.has(key) and is_inside_tree():
		_first[key].grab_focus.call_deferred()


func back() -> void:
	if not _waiting.is_empty():
		_cancel_wait()
	elif _page == &"keys":
		show_page(&"settings")
	elif _page == &"settings" and in_game:
		show_page(&"pause")
	elif in_game:
		resumed.emit()
	else:
		closed.emit()


## Waits for the next key (keyboard layouts) or pad input (the gamepad layout) for `action`.
func wait_for_key(action: StringName) -> void:
	_cancel_wait()
	_waiting = action
	for row: Node in _key_list.get_children():
		if row.get_meta(&"action", &"") == action:
			_waiting_button = row.get_child(1) as Button
			_waiting_button.text = "請按新的按鍵…"


## A key or pad input while waiting becomes the action's new binding.
func take_key(event: InputEvent) -> bool:
	if _waiting.is_empty():
		return false
	var action: StringName = _waiting
	var ok: bool = GameSettings.rebind(_layout_id, action, event)
	_waiting = &""
	_fill_keys()
	return ok


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _waiting.is_empty() or not event.is_pressed() or event.is_echo():
		return
	if event is InputEventKey and (event as InputEventKey).physical_keycode == KEY_ESCAPE:
		return
	if event is InputEventJoypadMotion and absf((event as InputEventJoypadMotion).axis_value) < 0.6:
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		take_key(event)
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed(&"ui_cancel") or (in_game and event.is_action_pressed(&"ui_pause")):
		get_viewport().set_input_as_handled()
		back()


func _build_pause() -> Control:
	var page_box: VBoxContainer = _page_box("暫停")
	_first[&"pause"] = _button(page_box, "繼續", func() -> void: resumed.emit())
	_button(page_box, "設定", show_page.bind(&"settings"))
	_button(page_box, "離開比賽", func() -> void: leave_requested.emit())
	return page_box


func _build_settings() -> Control:
	var page_box: VBoxContainer = _page_box("設定")
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override(&"h_separation", 18)
	grid.add_theme_constant_override(&"v_separation", 7)
	page_box.add_child(grid)
	for key: StringName in GameSettings.VOLUME_BUSES:
		grid.add_child(_label(GameSettings.VOLUME_NAMES[key]))
		var slider: HSlider = HSlider.new()
		slider.max_value = 1.0
		slider.step = 0.05
		slider.custom_minimum_size = Vector2(280, 32)
		slider.focus_mode = Control.FOCUS_ALL
		slider.value_changed.connect(func(value: float) -> void: GameSettings.set_volume(key, value))
		_sliders[key] = slider
		grid.add_child(slider)
	grid.add_child(_label("模型畫質"))
	_quality = OptionButton.new()
	for name: String in GameSettings.QUALITY_NAMES:
		_quality.add_item(name)
	_quality.item_selected.connect(func(index: int) -> void: GameSettings.set_quality(index))
	grid.add_child(_quality)
	grid.add_child(_label("全螢幕"))
	_fullscreen = CheckButton.new()
	_fullscreen.toggled.connect(func(on: bool) -> void: GameSettings.set_fullscreen(on))
	grid.add_child(_fullscreen)
	grid.add_child(_label("顯示延遲（連線）"))
	_latency = CheckButton.new()
	_latency.toggled.connect(func(on: bool) -> void: GameSettings.set_show_latency(on))
	grid.add_child(_latency)
	grid.add_child(_label("顯示丟包率（連線）"))
	_loss = CheckButton.new()
	_loss.toggled.connect(func(on: bool) -> void: GameSettings.set_show_loss(on))
	grid.add_child(_loss)
	grid.add_child(_label("分享匿名遊玩數據"))
	_share = CheckButton.new()
	_share.toggled.connect(func(on: bool) -> void: GameSettings.set_share_data(on))
	grid.add_child(_share)
	# In plain sight: neither a phone nor a gamepad shows tooltips.
	var what: Label = _label(GameSettings.SHARE_WORDS)
	what.add_theme_font_size_override(&"font_size", 15)
	what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	what.custom_minimum_size = Vector2(460, 0)
	page_box.add_child(what)
	_button(page_box, "按鍵設定", show_page.bind(&"keys"))
	_button(page_box, "返回", back)
	_first[&"settings"] = _sliders[&"master"]
	return page_box


func _build_keys() -> Control:
	var page_box: VBoxContainer = _page_box("按鍵設定")
	_layout_tabs = HBoxContainer.new()
	_layout_tabs.alignment = BoxContainer.ALIGNMENT_CENTER
	_layout_tabs.add_theme_constant_override(&"separation", 10)
	page_box.add_child(_layout_tabs)
	var tab_group: ButtonGroup = ButtonGroup.new()
	for layout: InputLayout in InputHub.layouts():
		if layout.kind == InputLayout.Kind.TOUCH:
			continue
		var tab: Button = _button(_layout_tabs, layout.display_name, _pick_layout.bind(layout.layout_id))
		tab.custom_minimum_size = Vector2(0, 0)
		tab.toggle_mode = true
		tab.button_group = tab_group
		tab.set_meta(&"layout", layout.layout_id)
	_key_list = VBoxContainer.new()
	_key_list.add_theme_constant_override(&"separation", 4)
	page_box.add_child(_key_list)
	var bottom: HBoxContainer = HBoxContainer.new()
	bottom.alignment = BoxContainer.ALIGNMENT_CENTER
	bottom.add_theme_constant_override(&"separation", 14)
	page_box.add_child(bottom)
	_button(bottom, "恢復預設", func() -> void:
		GameSettings.reset_keys()
		_fill_keys())
	_button(bottom, "返回", back)
	_first[&"keys"] = _layout_tabs.get_child(0) as Control
	return page_box


func _pick_layout(id: StringName) -> void:
	_layout_id = id
	_fill_keys()


func _fill_keys() -> void:
	_cancel_wait()
	for tab: Node in _layout_tabs.get_children():
		(tab as Button).set_pressed_no_signal(tab.get_meta(&"layout") == _layout_id)
	for old: Node in _key_list.get_children():
		_key_list.remove_child(old)
		old.queue_free()
	var layout: InputLayout = InputHub.layout(_layout_id)
	if layout == null:
		return
	for action: StringName in InputLayout.ACTIONS:
		var row: HBoxContainer = HBoxContainer.new()
		row.set_meta(&"action", action)
		row.add_theme_constant_override(&"separation", 12)
		var name_label: Label = _label(MainMenu.ACTION_NAMES.get(action, String(action)))
		name_label.custom_minimum_size = Vector2(90, 0)
		row.add_child(name_label)
		var keys: PackedStringArray = []
		for event: InputEvent in layout.bindings.get(action, []):
			keys.append(MainMenu._event_name(event))
		var change: Button = _button(row, "／".join(keys), wait_for_key.bind(action))
		change.custom_minimum_size = Vector2(300, 0)
		change.add_theme_font_size_override(&"font_size", 18)
		_key_list.add_child(row)


func _sync_settings() -> void:
	for key: StringName in _sliders:
		_sliders[key].set_value_no_signal(GameSettings.volume(key))
	_quality.select(int(GameSettings.quality()))
	_fullscreen.set_pressed_no_signal(GameSettings.fullscreen())
	_latency.set_pressed_no_signal(GameSettings.show_latency())
	_loss.set_pressed_no_signal(GameSettings.show_loss())
	_share.set_pressed_no_signal(GameSettings.share_data())


func _cancel_wait() -> void:
	_waiting = &""
	_waiting_button = null


func _page_box(title_text: String) -> VBoxContainer:
	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 12)
	box.custom_minimum_size = Vector2(460, 0)
	var head: Label = MenuStyle.title(title_text, 32)
	head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(head)
	return box


func _label(text: String) -> Label:
	var label: Label = Label.new()
	label.text = text
	return label


func _button(parent: Control, text: String, action: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(300, 0)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(action)
	parent.add_child(button)
	return button
