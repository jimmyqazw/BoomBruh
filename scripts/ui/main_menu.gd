class_name MainMenu
extends Node
## The game's front door (T-703), and the project's main scene. Since T-710 a game is a room:
##   title → 創建房間 (RoomCreate: arenas left, modes right) or 加入房間 with a code (RoomEntry) → the room, where
##   everyone picks a team and the host starts (JoinLobby) → the game → back to the room
## A series that ends goes on into the next one with the same players; a co-op level is played again or followed by
## the next. Also the players' profiles (ProfileEditor), the settings (PauseSettings) and the controls read from
## config/input/. Screens are swapped, never stacked; one is shown at a time. The room itself is RoomService's.

const PROFILES: PackedScene = preload("res://scenes/ui/profile_editor.tscn")
## How much the arena behind is dimmed under a screen with much to read.
const DIM: Color = Color(0.12, 0.09, 0.07, 0.55)
const ACTION_NAMES: Dictionary[StringName, String] = {
	&"move_up": "上", &"move_down": "下", &"move_left": "左", &"move_right": "右", &"run": "跑",
	&"jump": "跳", &"punch": "出拳", &"grab": "抓／丟", &"bomb": "炸彈",
}

var session: GameSession
## The match of an online room (T-723).
var online_match: NetClient
var setup: GameSetup = GameSetup.new()
var service: NetRoomService
var _asks: ConfirmationDialog

var _layer: CanvasLayer
var _back: ArenaBackdrop
var _dim: ColorRect
var _screens: Dictionary[StringName, Control] = {}
var _current: StringName = &""
var _title_first: Button
var _lobby: JoinLobby
var _entry: RoomEntry
var _create: RoomCreate
var _last_device: StringName = &""
var _watch: NetReport.Watch


func _ready() -> void:
	GameSettings.apply_all()
	_watch = NetReport.Watch.new()
	add_child(_watch)
	_layer = CanvasLayer.new()
	_layer.layer = 20
	add_child(_layer)
	var root: Control = Control.new()
	root.theme = MenuStyle.theme()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(root)
	_back = ArenaBackdrop.new()
	_back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(_back)
	_dim = ColorRect.new()
	_dim.color = DIM
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_dim)
	_screens[&"title"] = _build_title()
	_screens[&"help"] = _build_help()
	service = NetRoomService.new()
	service.name = "Room"
	add_child(service)
	_entry = RoomEntry.create_for(service)
	_entry.create.connect(func() -> void:
		_create.open()
		show_screen(&"create"))
	_entry.join.connect(func(code: String) -> void: service.join_room(code, _last_device))
	_entry.back.connect(func() -> void:
		service.leave_all()                                  # it may still be connecting
		show_screen(&"title"))
	_screens[&"entry"] = _entry
	_create = RoomCreate.new()
	_create.confirmed.connect(open_room)
	_create.back.connect(func() -> void:
		if not _create.editing:
			service.leave_all()
		show_screen(&"lobby" if _create.editing else &"entry"))
	service.connecting.connect(func() -> void: _create.say("正在連線…"))
	service.join_failed.connect(func(reason: String) -> void: _create.say(reason))
	service.entered.connect(show_screen.bind(&"lobby"))
	service.entered.connect(_ask_to_share)
	service.dropped.connect(_on_dropped)
	_screens[&"create"] = _create
	_lobby = JoinLobby.create(service)
	_lobby.back.connect(_leave_room)
	_lobby.choose_games.connect(func() -> void:
		_create.open(service.room.rules, service.is_online())
		show_screen(&"create"))
	_screens[&"lobby"] = _lobby
	service.phase_changed.connect(_on_phase)
	for key: StringName in _screens:
		_screens[key].hide()
		root.add_child(_screens[key])
	_back.show_arena()
	show_screen(&"title")


func current() -> StringName:
	return _current


func show_screen(key: StringName) -> void:
	if not _screens.has(key):
		return
	for each: StringName in _screens:
		_screens[each].visible = each == key
	_current = key
	_dim.visible = key != &"title"
	match key:
		&"title":
			_title_first.grab_focus.call_deferred()
		&"entry":
			_entry.focus_first.call_deferred()
		&"create":
			_create.focus_first.call_deferred()


func open_profiles() -> void:
	var editor: ProfileEditor = PROFILES.instantiate() as ProfileEditor
	_screens[&"title"].hide()
	_dim.show()
	_layer.get_child(0).add_child(editor)
	editor.done.connect(func() -> void:
		editor.queue_free()
		show_screen(&"title"))


func open_settings() -> void:
	var panel: PauseSettings = (load("res://scenes/ui/pause_settings.tscn") as PackedScene).instantiate() as PauseSettings
	panel.in_game = false
	_screens[&"title"].hide()
	_dim.show()
	_layer.get_child(0).add_child(panel)
	panel.closed.connect(func() -> void:
		panel.queue_free()
		show_screen(&"title"))


## Starts what `setup` holds; the menus hide until it is over.
func play(what: GameSetup) -> bool:
	if not what.is_valid() or is_instance_valid(session):
		return false
	setup = what
	session = GameSession.create(what)
	session.finished.connect(_on_session_finished, CONNECT_DEFERRED)
	_layer.hide()
	_back.clear()                                            # the game brings its own arena
	add_child(session)
	return true


## A room with these rules, its maker already in it; or the open one with other games.
func open_room(rules: Dictionary) -> void:
	if _create.editing:
		service.send({"do": "rules", "rules": rules})
	elif _create.online():
		service.create_online(rules, _last_device)            # `entered` shows the room
		return
	else:
		service.create_room(rules)
		if service.join(_last_device if not _last_device.is_empty() else JoinLobby.default_device()) == 0:
			service.join(JoinLobby.default_device())
	show_screen(&"lobby")


## Remembers whose keys or pad work the menu, so that player is in the room they open.
func _input(event: InputEvent) -> void:
	if not is_instance_valid(session) and not is_instance_valid(online_match) and event.is_pressed() and _current != &"lobby":
		var device: StringName = InputHub.device_of_event(event)
		if not device.is_empty():
			_last_device = device


## Out of the room: its places are free again, and the window it was made in shows.
func _leave_room() -> void:
	if service.is_online():
		_end_online()
		service.leave_all()
		show_screen(&"entry")
		return
	service.leave_all()
	_create.open()
	show_screen(&"create")


func _on_phase(phase: PartyRoom.Phase) -> void:
	if service.is_online():
		if phase == PartyRoom.Phase.PLAY:
			_play_online()
		else:
			_end_online()
			show_screen(&"lobby")
	elif phase == PartyRoom.Phase.PLAY:
		_play_room()


## Once, in the first online room: whether this machine may tell how matches go on it (T-743). Closing it is a no.
func _ask_to_share() -> void:
	if GameSettings.was_asked_to_share() or is_instance_valid(_asks):
		return
	_asks = ConfirmationDialog.new()
	_asks.title = "幫忙改善連線"
	_asks.dialog_text = "這台伺服器會錄下比賽過程（按鍵與角色動作，不含名字），用來改善遊戲。\n\n要另外分享這台裝置的遊玩數據嗎？\n%s\n\n之後可以在「設定」隨時更改。" % GameSettings.SHARE_WORDS
	_asks.dialog_autowrap = true
	_asks.ok_button_text = "分享"
	_asks.cancel_button_text = "不要"
	_asks.confirmed.connect(func() -> void: GameSettings.set_share_data(true))
	_asks.canceled.connect(func() -> void: GameSettings.set_share_data(false))
	_asks.visibility_changed.connect(func() -> void:
		if not _asks.visible:
			_asks.queue_free())
	_layer.add_child(_asks)
	_asks.get_label().custom_minimum_size.x = 620.0   # so it knows how high the text will be
	_asks.popup_centered(Vector2i(640, 0))
	_asks.get_cancel_button().grab_focus()   # a key pressed too early is not a yes


func _play_online() -> void:
	if is_instance_valid(online_match) or not service.is_online():
		return
	if is_instance_valid(_asks):   # the host has begun: asked again next time
		_asks.queue_free()
	online_match = NetClient.create(service)
	online_match.left.connect(_leave_room, CONNECT_DEFERRED)
	_layer.hide()
	_back.clear()
	add_child(online_match)
	_watch.mark("match")


func _end_online() -> void:
	if not is_instance_valid(online_match):
		return
	remove_child(online_match)
	online_match.queue_free()
	online_match = null
	_watch.mark("menu")
	_layer.show()
	_back.show_arena()


## The server or the way to it is gone.
func _on_dropped(reason: String) -> void:
	_end_online()
	show_screen(&"entry")
	_entry.say.call_deferred(reason)                         # after focus_first, which clears it


func _play_room() -> void:
	if not play(GameSetup.from_room(service.room)):
		_leave_room()


## An empty result or "leave": back to the room, still joined. Otherwise on with the same players: the next series, the same level again
## or the one after it.
func _on_session_finished(result: Dictionary) -> void:
	if is_instance_valid(session):
		remove_child(session)
		session.queue_free()
	session = null
	Engine.time_scale = 1.0
	_layer.show()
	var next: String = str(result.get("next", "leave"))
	service.send({"do": "finished", "again": next != "leave", "next": next == "next"})
	if service.room.phase == PartyRoom.Phase.PLAY:
		_play_room()
	else:
		_back.show_arena()
		show_screen(&"lobby")


## As the original's: the name large on top, an arena behind (no characters: PO 2026-12-23), and one row of buttons along the bottom,
## the big one to play in the centre.
func _build_title() -> Control:
	var page: Control = Control.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rows: VBoxContainer = MenuStyle.page(page, 34)
	var name_label: Label = MenuStyle.title(str(ProjectSettings.get_setting("application/config/name", "")), 64)
	name_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rows.add_child(name_label)
	rows.add_child(MenuStyle.space())
	var line: HBoxContainer = HBoxContainer.new()
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_theme_constant_override(&"separation", 16)
	rows.add_child(line)
	_small(line, "操作說明", show_screen.bind(&"help"))
	_square(line, "玩家", open_profiles)
	_title_first = MenuStyle.button("開始遊戲", show_screen.bind(&"entry"))
	_title_first.custom_minimum_size = Vector2(290, 104)
	_title_first.add_theme_font_size_override(&"font_size", 42)
	line.add_child(_title_first)
	_square(line, "設定", open_settings)
	_small(line, "離開遊戲", func() -> void: get_tree().quit())
	return page


func _square(parent: Control, text: String, action: Callable) -> void:
	var button: Button = MenuStyle.button(text, action)
	button.custom_minimum_size = Vector2(104, 104)
	parent.add_child(button)


func _small(parent: Control, text: String, action: Callable) -> void:
	var button: Button = MenuStyle.button(text, action)
	button.custom_minimum_size = Vector2(140, 0)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override(&"font_size", 17)
	parent.add_child(button)


## One line per keyboard area for the join screen, from the layout files.
static func controls_guide() -> String:
	var lines: PackedStringArray = []
	for layout: InputLayout in InputHub.layouts():
		if layout.kind != InputLayout.Kind.KEYBOARD:
			continue
		var parts: PackedStringArray = []
		for action: StringName in InputLayout.ACTIONS:
			var events: Array = layout.bindings.get(action, [])
			if not events.is_empty():
				parts.append("%s %s" % [ACTION_NAMES.get(action, String(action)), _event_name(events[0])])
		lines.append("%s：%s" % [layout.display_name, "　".join(parts)])
	return "\n".join(lines)


## The keys of every input layout, as the layout files say.
func _build_help() -> Control:
	var page: VBoxContainer = VBoxContainer.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.alignment = BoxContainer.ALIGNMENT_CENTER
	page.add_theme_constant_override(&"separation", 16)
	var head: Label = MenuStyle.title("操作說明", 34)
	head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	page.add_child(head)
	var columns: HBoxContainer = HBoxContainer.new()
	columns.alignment = BoxContainer.ALIGNMENT_CENTER
	columns.add_theme_constant_override(&"separation", 16)
	page.add_child(columns)
	for layout: InputLayout in InputHub.layouts():
		if layout.kind == InputLayout.Kind.TOUCH:
			continue
		var panel: PanelContainer = PanelContainer.new()
		columns.add_child(panel)
		var text: Label = Label.new()
		var lines: PackedStringArray = [layout.display_name]
		for action: StringName in InputLayout.ACTIONS:
			var keys: PackedStringArray = []
			for event: InputEvent in layout.bindings.get(action, []):
				keys.append(_event_name(event))
			lines.append("%s：%s" % [ACTION_NAMES.get(action, String(action)), "／".join(keys)])
		text.text = "\n".join(lines)
		text.add_theme_font_size_override(&"font_size", 17)
		panel.add_child(text)
	var back: Button = _menu_button(page, "返回", show_screen.bind(&"title"))
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	page.visibility_changed.connect(func() -> void:
		if page.visible:
			back.grab_focus.call_deferred())
	return page


static func _event_name(event: InputEvent) -> String:
	if event is InputEventKey:
		var key: InputEventKey = event
		var code: Key = key.physical_keycode if key.physical_keycode != KEY_NONE else key.keycode
		return OS.get_keycode_string(code)
	if event is InputEventJoypadButton:
		var names: Dictionary[int, String] = {0: "A", 1: "B", 2: "X", 3: "Y", 9: "LB", 10: "RB", 11: "十字上", 12: "十字下", 13: "十字左", 14: "十字右"}
		return names.get((event as InputEventJoypadButton).button_index, "按鈕 %d" % (event as InputEventJoypadButton).button_index)
	if event is InputEventJoypadMotion:
		var motion: InputEventJoypadMotion = event
		if motion.axis == JOY_AXIS_TRIGGER_LEFT or motion.axis == JOY_AXIS_TRIGGER_RIGHT:
			return "LT" if motion.axis == JOY_AXIS_TRIGGER_LEFT else "RT"
		return "左搖桿"
	return event.as_text()


func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(session) or is_instance_valid(online_match) or not event.is_action_pressed(&"ui_cancel"):
		return
	if _current == &"help":
		get_viewport().set_input_as_handled()
		show_screen(&"title")


func _menu_button(parent: Control, text: String, action: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(300, 0)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	button.focus_mode = Control.FOCUS_ALL
	button.pressed.connect(action)
	parent.add_child(button)
	return button
