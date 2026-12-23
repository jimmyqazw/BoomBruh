class_name RoomEntry
extends Control
## 開始遊戲 on the title leads here (T-710): open a room, or go into someone's with its code. The code is checked by
## the server at the address under it (T-723), which is kept for next time.

signal create
## 加入房間 with a code.
signal join(code: String)
signal back

const CARD: Vector2 = Vector2(340, 130)

var service: RoomService

var _create: Button
var _join: Button
var _code: LineEdit
var _address: LineEdit
var _note: Label


static func create_for(what: RoomService) -> RoomEntry:
	var screen: RoomEntry = RoomEntry.new()
	screen.service = what
	return screen


func _ready() -> void:
	theme = MenuStyle.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var rows: VBoxContainer = MenuStyle.page(self)
	MenuStyle.back_bar(rows, "開始遊戲", func() -> void: back.emit())
	rows.add_child(MenuStyle.space())
	var line: HBoxContainer = HBoxContainer.new()
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_theme_constant_override(&"separation", 50)
	rows.add_child(line)
	var left: VBoxContainer = VBoxContainer.new()
	line.add_child(left)
	_create = _big("創建房間", func() -> void: create.emit())
	left.add_child(_create)
	var right: VBoxContainer = VBoxContainer.new()
	right.add_theme_constant_override(&"separation", 12)
	line.add_child(right)
	_join = _big("加入房間", submit)
	right.add_child(_join)
	_code = LineEdit.new()
	_code.placeholder_text = "輸入房間代碼"
	_code.max_length = 80                                        # an invitation, "CODE@address", fits too
	_code.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_code.custom_minimum_size = Vector2(CARD.x, 58)
	_code.add_theme_font_size_override(&"font_size", 26)
	_code.text_changed.connect(_on_typed)
	_code.text_submitted.connect(func(_text: String) -> void: submit())
	right.add_child(_code)
	_address = LineEdit.new()
	_address.placeholder_text = "伺服器位址，例如 34.80.1.2"
	_address.max_length = 80
	_address.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_address.custom_minimum_size = Vector2(CARD.x, 44)
	_address.add_theme_font_size_override(&"font_size", 18)
	_address.text = NetRoomService.saved_address()
	_address.text_changed.connect(func(text: String) -> void:
		_note.text = ""
		SaveManager.set_setting(NetRoomService.ADDRESS_KEY, text.strip_edges()))
	_address.text_submitted.connect(func(_text: String) -> void: submit())
	right.add_child(_address)
	_note = Label.new()
	_note.custom_minimum_size = Vector2(CARD.x, 60)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note.add_theme_font_size_override(&"font_size", 18)
	right.add_child(_note)
	rows.add_child(MenuStyle.space())
	service.join_failed.connect(say)
	if service is NetRoomService:
		(service as NetRoomService).connecting.connect(say.bind("正在連線…"))


func say(text: String) -> void:
	_note.text = text
	_address.text = NetRoomService.saved_address()


func focus_first() -> void:
	_note.text = ""
	_create.grab_focus()


## 加入房間: with nothing typed yet it goes to the field, otherwise it tries the code.
func submit() -> void:
	if _code.text.strip_edges().is_empty():
		_code.grab_focus()
		_code.edit()
		_note.text = "先輸入朋友給你的房間代碼"
	else:
		join.emit(_code.text)


func _on_typed(text: String) -> void:
	_note.text = ""
	var at: int = _code.caret_column
	_code.text = text.get_slice("@", 0).to_upper() + text.substr(text.get_slice("@", 0).length())
	_code.caret_column = at


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		back.emit()


func _big(text: String, action: Callable) -> Button:
	var button: Button = MenuStyle.button(text, action)
	button.custom_minimum_size = CARD
	button.add_theme_font_size_override(&"font_size", 36)
	return button
