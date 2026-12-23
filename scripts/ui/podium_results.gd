class_name PodiumResults
extends Control
## The end of a game, series or level (T-705; a plain list since T-717, PO 2026-12-23): every character's place from first to
## last, sewn like the room (RoomStyle), over the dimmed arena, and the ways on under it. Order, names and points come
## from the caller.
##   podium.show_results(title, [{name, model, person, place, line, team}], "評價：★★☆")

signal continued
## One of the buttons added with offer().
signal chose(id: StringName)

const MEDALS: Array[Color] = [Color(0.86, 0.64, 0.24), Color(0.66, 0.65, 0.63), Color(0.70, 0.42, 0.26)]
const WIDTH: float = 620.0
## Up to this many rows are tall; more are drawn lower so that eight fit.
const ROOMY: int = 5
const FOCUS_SECONDS: float = 0.7

var _title: Label
var _note: Label
var _rows: VBoxContainer
var _continue: Button
var _buttons: HBoxContainer
var _offers: Array[StringName] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = MenuStyle.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim: ColorRect = ColorRect.new()
	dim.color = Color(0.10, 0.07, 0.05, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var middle: CenterContainer = CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(middle)
	var board: PanelContainer = RoomStyle.panel(RoomStyle.BOARD, 28.0, Vector2(24, 20), {"weave_size": 360.0, "weave_depth": 0.42,
		"puff": 12.0, "thread": RoomStyle.THREAD, "seam": 8.0})
	board.custom_minimum_size = Vector2(WIDTH, 0)
	middle.add_child(board)
	var lines: VBoxContainer = VBoxContainer.new()
	lines.add_theme_constant_override(&"separation", 12)
	board.add_child(lines)
	var band: PanelContainer = RoomStyle.panel(RoomStyle.BAND, 18.0, Vector2(20, 8), {"weave": RoomStyle.CORDUROY, "weave_size": 74.0,
		"weave_depth": 0.42, "thread": RoomStyle.THREAD, "seam": 5.0})
	lines.add_child(band)
	_title = RoomStyle.label("", 34, RoomStyle.CREAM)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	band.add_child(_title)
	_note = RoomStyle.label("", 22, RoomStyle.CREAM)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lines.add_child(_note)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override(&"separation", 6)
	lines.add_child(_rows)
	_buttons = HBoxContainer.new()
	_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_buttons.add_theme_constant_override(&"separation", 14)
	lines.add_child(_buttons)
	_continue = RoomStyle.button(&"", "繼續", func() -> void: continued.emit(), RoomStyle.GO, 22)
	_continue.custom_minimum_size = Vector2(200, 48)
	_buttons.add_child(_continue)


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	# B was the bomb a moment ago: on a pad the buttons are walked to and pressed with A, Start goes to them.
	if event is InputEventJoypadButton:
		if event.is_action_pressed(&"ui_pause") and get_viewport().gui_get_focus_owner() == null:
			get_viewport().set_input_as_handled()
			for button: Node in _buttons.get_children():
				if (button as Button).visible:
					(button as Button).grab_focus()
					break
	elif event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if _offers.has(&"leave"):
			chose.emit(&"leave")
		else:
			continued.emit()


## Another button beside "continue": the way out on its left, the rest on its right.
func offer(id: StringName, text: String) -> void:
	var button: Button = RoomStyle.button(&"", text, func() -> void: chose.emit(id), RoomStyle.CARD, 20)
	button.custom_minimum_size = Vector2(150, 48)
	_buttons.add_child(button)
	if id == &"leave":
		_buttons.move_child(button, 0)
	_offers.append(id)


func name_continue(text: String) -> void:
	RoomStyle.words(_continue).text = text


## Only the host goes on (online rooms).
func hide_continue() -> void:
	_continue.hide()


## `places`, best first: {name, model (file), person (not a bot), place (from 1), line (points), team (its look from 1,
## 0 without teams)}. `note` stands under the title, hidden when empty.
func show_results(title: String, places: Array[Dictionary], note: String = "") -> void:
	_title.text = title
	_note.text = note
	_note.visible = not note.is_empty()
	for old: Node in _rows.get_children():
		_rows.remove_child(old)
		old.queue_free()
	for entry: Dictionary in places:
		_rows.add_child(_row(entry, 58.0 if places.size() <= ROOMY else 44.0))
	# A little later, so that a jump still being pressed when the game ended does not press it.
	get_tree().create_timer(FOCUS_SECONDS, true, false, true).timeout.connect(func() -> void:
		if is_instance_valid(_continue) and _continue.is_visible_in_tree():
			_continue.grab_focus())


## How many characters are listed (tests).
func listed() -> int:
	return _rows.get_child_count()


func _row(entry: Dictionary, height: float) -> Control:
	var place: int = maxi(int(entry.get("place", 1)), 1)
	var row: PanelContainer = RoomStyle.panel(RoomStyle.CARD if entry.get("person", false) else RoomStyle.EMPTY, 14.0, Vector2(14, 4),
		{"thread": Color(0.60, 0.40, 0.25, 0.6), "seam": 4.0, "puff": 6.0, "shadow": 0.35})
	row.custom_minimum_size = Vector2(0, height)
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 14)
	row.add_child(line)
	var medal: PanelContainer = _tag(str(place), MEDALS[place - 1] if place <= MEDALS.size() else RoomStyle.SAND, 20)
	medal.name = "Place"
	medal.custom_minimum_size = Vector2(38, 32)
	line.add_child(medal)
	line.add_child(_face(str(entry.get("model", "")), height - 12.0))
	var said: Label = RoomStyle.label(str(entry.get("name", "")), 22)
	said.name = "Name"
	said.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	said.clip_text = true
	said.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(said)
	var team: int = int(entry.get("team", 0))
	if team >= 1 and team <= RoomStyle.TEAMS.size():
		line.add_child(_tag(HudInGame.TEAM_WORDS[team - 1], RoomStyle.TEAMS[team - 1], 16))
	var points: Label = RoomStyle.label(str(entry.get("line", "")), 22)
	points.name = "Points"
	points.custom_minimum_size = Vector2(150, 0)
	points.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line.add_child(points)
	return row


func _tag(text: String, color: Color, size_of_letters: int) -> PanelContainer:
	var tag: PanelContainer = RoomStyle.panel(color, 9.0, Vector2(9, 2), {"puff": 4.0, "shadow": 0.3})
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var said: Label = RoomStyle.label(text, size_of_letters, RoomStyle.CREAM)
	said.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.add_child(said)
	return tag


## The character's portrait, cut round as in the room.
func _face(model: String, across: float) -> Control:
	var round_cut: Panel = Panel.new()
	round_cut.custom_minimum_size = Vector2(across, across)
	round_cut.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	round_cut.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	var disc: StyleBoxFlat = StyleBoxFlat.new()
	disc.bg_color = RoomStyle.SAND
	disc.set_corner_radius_all(int(across * 0.5))
	round_cut.add_theme_stylebox_override(&"panel", disc)
	for entry: CharacterEntry in ContentCatalog.characters(true):
		if entry.model_path == model:
			var image: TextureRect = MenuStyle.picture(entry.portrait)
			image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			round_cut.add_child(image)
			break
	return round_cut
