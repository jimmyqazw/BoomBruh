class_name RoomCreate
extends Control
## The window that opens a room (T-710): arenas to tick on the left, modes on the right, under them the lengths,
## computer players, order and slow motion. Nobody chooses between free-for-all and teams (T-712): one person plays the
## first, several the second, decided by PartyRoom when it starts. So both lengths are set here.
## Every ticked mode is played on every ticked arena that has it; a card that finds no partner on the other side is
## faded. Everything listed comes from GameSetup.all_modes(), so new arenas and modes appear by themselves.
## The last ticks are kept.

## The room's rules, as PartyRoom takes them.
signal confirmed(rules: Dictionary)
signal back

const TICK: String = "✔ "
const ARENA_CARD: Vector2 = Vector2(122, 116)
const MODE_CARD: Vector2 = Vector2(164, 56)
## The original's: best of 7 games, 24 points to win.
const LENGTHS: Dictionary[StringName, int] = {GameSetup.TEAMS: 7, GameSetup.FFA: 24}
const LONGEST: Dictionary[StringName, int] = {GameSetup.TEAMS: 99, GameSetup.FFA: 100}

## What is kept between visits: {modes: [titles], arenas: [ids]}.
const PICKS_KEY: String = "room_ticks"
const ONLINE_PICKS_KEY: String = "room_ticks_online"
const ONLINE_KEY: String = "room_online"

## Changing a room that is open already (T-713): computer players are the room's own then.
var editing: bool = false

var _arena_grid: GridContainer
var _mode_grid: GridContainer
var _info: Label
var _shuffle: CheckButton
var _epic: CheckButton
## 線上房間 (T-723): on the server, with what can be played there.
var _online: CheckButton
var _length_row: HBoxContainer
var _length_label: Label
var _go: Button
var _title: Label
var _modes: Array[Dictionary] = []
var _arenas: Array[StringName] = []
var _ticked_modes: Array[String] = []
var _ticked_arenas: Array[StringName] = []
## What the ticks make now, from GameSetup.from_picks().
var _made: Dictionary = {}
var _lengths: Dictionary[StringName, int] = {}


func _ready() -> void:
	theme = MenuStyle.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var page: MarginContainer = MarginContainer.new()
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		page.add_theme_constant_override("margin_" + side, 10)
	add_child(page)
	var window: PanelContainer = PanelContainer.new()
	page.add_child(window)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 5)
	window.add_child(rows)
	_title = MenuStyle.back_bar(rows, "創建房間", func() -> void: back.emit())
	var sides: HBoxContainer = HBoxContainer.new()
	sides.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sides.add_theme_constant_override(&"separation", 22)
	rows.add_child(sides)
	_arena_grid = _side(sides, "場景", 4, tick_all_arenas)
	_mode_grid = _side(sides, "模式", 3, tick_all_modes)
	_info = MenuStyle.hint()
	_info.size_flags_horizontal = Control.SIZE_FILL
	_info.custom_minimum_size = Vector2(0, 50)
	_info.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rows.add_child(_info)
	var numbers: HBoxContainer = HBoxContainer.new()
	numbers.alignment = BoxContainer.ALIGNMENT_CENTER
	numbers.add_theme_constant_override(&"separation", 40)
	rows.add_child(numbers)
	_length_row = HBoxContainer.new()
	numbers.add_child(_length_row)
	_length_label = _stepper(_length_row, func(step: int) -> void: change_length(GameSetup.TEAMS, step))
	var bottom: HBoxContainer = HBoxContainer.new()
	bottom.add_theme_constant_override(&"separation", 14)
	rows.add_child(bottom)
	_online = _switch(bottom, "線上房間", bool(SaveManager.get_setting(ONLINE_KEY, false)))
	_online.toggled.connect(func(on: bool) -> void:
		if not editing:
			SaveManager.set_setting(ONLINE_KEY, on)
		load_picks())
	_shuffle = _switch(bottom, "隨機順序", true)
	_epic = _switch(bottom, "史詩慢動作", false)
	var gap: Control = Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(gap)
	_go = MenuStyle.button("創建房間", confirm)
	_go.custom_minimum_size = Vector2(190, 0)
	bottom.add_child(_go)
	_load_lengths()
	load_picks()


func _load_lengths() -> void:
	for each: StringName in LENGTHS:
		_lengths[each] = clampi(int(SaveManager.get_setting("series_" + String(each), LENGTHS[each])), 1, LONGEST[each])
		change_length(each, 0)


## For a new room, or with an open room's rules to change them.
func open(rules_now: Dictionary = {}, on_server: bool = false) -> void:
	editing = not rules_now.is_empty()
	_online.set_pressed_no_signal(on_server if editing else bool(SaveManager.get_setting(ONLINE_KEY, false)))
	_online.visible = not editing
	_title.text = "更換地圖與模式" if editing else "創建房間"
	_go.text = "確定" if editing else "創建房間"
	_load_lengths()
	if editing:
		_shuffle.button_pressed = bool(rules_now.get("shuffle", true))
		_epic.button_pressed = bool(rules_now.get("epic", false))
	load_picks()


func focus_first() -> void:
	if _arena_grid.get_child_count() > 0:
		(_arena_grid.get_child(0) as Control).grab_focus()


## The ticks from last time; at first everything people play against each other.
func load_picks() -> void:
	_modes = NetRules.modes() if online() else GameSetup.all_modes()
	_epic.visible = not online()
	_arenas = GameSetup.arenas_for(_modes)
	_ticked_modes.assign(_modes.filter(func(m: Dictionary) -> bool: return str(m["games"][0]["kind"]) != String(GameSetup.COOP)).map(func(m: Dictionary) -> String: return str(m["title"])))
	_ticked_arenas = _arenas.duplicate()
	var before: Variant = SaveManager.get_setting(_picks_key(), {})
	if not GameSetup.from_picks(before, _modes).is_empty():
		_ticked_modes.assign(mode_titles().filter(func(t: String) -> bool: return (before["modes"] as Array).has(t)))
		_ticked_arenas.assign(_arenas.filter(func(a: StringName) -> bool: return (before["arenas"] as Array).has(String(a))))
	_fill()


## What the ticks make for one person, or for several: coop, teams, ffa or mixed; "" when they make no game.
func kind(solo: bool) -> String:
	return PartyRoom.kind_in(PartyRoom.versions(games(), solo), "")


func mode_titles() -> Array[String]:
	var out: Array[String] = []
	for mode: Dictionary in _modes:
		out.append(str(mode["title"]))
	return out


func arena_ids() -> Array[StringName]:
	return _arenas.duplicate()


func ticked_modes() -> Array[String]:
	return _ticked_modes.duplicate()


func ticked_arenas() -> Array[StringName]:
	return _ticked_arenas.duplicate()


func set_mode(title: String, on: bool) -> void:
	_ticked_modes.assign(mode_titles().filter(func(t: String) -> bool: return on if t == title else _ticked_modes.has(t)))
	_sync()


func set_arena(id: StringName, on: bool) -> void:
	_ticked_arenas.assign(_arenas.filter(func(a: StringName) -> bool: return on if a == id else _ticked_arenas.has(a)))
	_sync()


## Everything on that side, or nothing when all of it was ticked.
func tick_all_modes() -> void:
	var all: Array[String] = mode_titles()
	_ticked_modes.assign([] if _ticked_modes.size() == all.size() else all)
	_sync()


func tick_all_arenas() -> void:
	_ticked_arenas.assign([] if _ticked_arenas.size() == _arenas.size() else _arenas)
	_sync()


func online() -> bool:
	return _online.button_pressed


func _picks_key() -> String:
	return ONLINE_PICKS_KEY if online() else PICKS_KEY


## Words under the cards: how the connection goes.
func say(text: String) -> void:
	_info.text = text


func picks() -> Dictionary:
	return {"modes": ticked_modes(), "arenas": _ticked_arenas.map(func(a: StringName) -> String: return String(a))}


## Every game the ticks make.
func games() -> Array:
	return _made.get("games", [])


func rules() -> Dictionary:
	var out: Dictionary = {"title": _made.get("title", ""), "games": games(), "picks": picks(), "shuffle": _shuffle.button_pressed, "epic": _epic.button_pressed and not online(),
		"length": _lengths[GameSetup.TEAMS], "points": _lengths[GameSetup.FFA]}
	if not editing:
		out["bots"] = 0  # Added per team in the room.
	return out


func confirm() -> void:
	if games().is_empty():
		return
	SaveManager.set_setting(_picks_key(), picks())
	for each: StringName in _lengths:
		SaveManager.set_setting("series_" + String(each), _lengths[each])
	confirmed.emit(rules())


## Teams: odd numbers of games, so there is always a winner. Free-for-all: points to win.
func change_length(which: StringName, step: int) -> void:
	var length: int = clampi(_lengths[which] + step * (2 if which == GameSetup.TEAMS else 1), 1, LONGEST[which])
	_lengths[which] = length
	if which == GameSetup.TEAMS:
		_length_label.text = series_text(length)


static func series_text(length: int) -> String:
	return "%d 戰 %d 勝" % [length, AwardCalc.team_series_target(length)]


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		back.emit()


func _fill() -> void:
	for grid: GridContainer in [_arena_grid, _mode_grid]:
		for old: Node in grid.get_children():
			grid.remove_child(old)
			old.queue_free()
	for id: StringName in _arenas:
		var entry: ArenaEntry = ContentCatalog.arena(id)
		var card: Button = MenuStyle.picture_button(entry.title(), entry.preview, ARENA_CARD, 17)
		card.pressed.connect(func() -> void: set_arena(id, not _ticked_arenas.has(id)))
		card.set_meta(&"plain", entry.title())
		_arena_grid.add_child(card)
	for mode: Dictionary in _modes:
		var title: String = str(mode["title"])
		var words: String = title
		var first: Dictionary = (mode["games"] as Array)[0]
		if str(first["kind"]) == String(GameSetup.COOP):
			words += " " + "★".repeat(PlaylistManager.best_stars(str(first.get("mode", ""))))
			words = words.strip_edges()
		var card: Button = MenuStyle.picture_button(words, null, MODE_CARD, 18)
		card.pressed.connect(func() -> void: set_mode(title, not _ticked_modes.has(title)))
		card.set_meta(&"plain", words)
		var goal: String = "%s：%s" % [title, mode["goal"]]
		card.focus_entered.connect(_describe.bind(goal))
		card.mouse_entered.connect(_describe.bind(goal))
		_mode_grid.add_child(card)
	_sync()


func _describe(goal: String) -> void:
	_info.text = goal


## Ticks, fading and the number of games.
func _sync() -> void:
	_made = GameSetup.from_picks(picks(), _modes)
	var played: Array = games()
	_length_row.visible = kind(false) == String(GameSetup.TEAMS)
	for i: int in _arenas.size():
		var used: bool = played.any(func(g: Dictionary) -> bool: return str(g.get("arena", "")) == String(_arenas[i]))
		_show_tick(_arena_grid.get_child(i) as Button, _ticked_arenas.has(_arenas[i]), used)
	for i: int in _modes.size():
		var places: Array = (_modes[i]["games"] as Array).map(func(g: Dictionary) -> StringName: return StringName(str(g.get("arena", ""))))
		var used: bool = places.any(func(a: StringName) -> bool: return _ticked_arenas.has(a))
		_show_tick(_mode_grid.get_child(i) as Button, _ticked_modes.has(str(_modes[i]["title"])), used)
	_shuffle.disabled = played.size() < 2 or kind(false) == String(GameSetup.COOP)
	_go.disabled = played.is_empty()
	if played.is_empty():
		_info.text = "左邊至少勾一個場景，右邊至少勾一個模式" if _ticked_modes.is_empty() or _ticked_arenas.is_empty() \
			else "勾選的場景裡沒有這些模式，換一個試試"
	else:
		_info.text = "共 %d 種玩法輪流" % played.size() if played.size() > 1 else "只玩這一種"
		if kind(false) == "mixed":
			_info.text += "，每場各自分勝負"
		if played.any(func(g: Dictionary) -> bool: return str(g["kind"]) == String(GameSetup.COOP)):
			_info.text += "（有合作模式，最多 %d 人）" % PartyRoom.MAX_COOP


func _show_tick(card: Button, on: bool, used: bool) -> void:
	card.toggle_mode = true
	card.set_pressed_no_signal(on)
	MenuStyle.words(card).text = (TICK if on else "") + str(card.get_meta(&"plain"))
	card.modulate = Color.WHITE if on and used else Color(1, 1, 1, 0.55)


## One side: its name, 全選, and the cards.
func _side(parent: Control, text: String, columns: int, all: Callable) -> GridContainer:
	var rows: VBoxContainer = VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(rows)
	var head: HBoxContainer = HBoxContainer.new()
	rows.add_child(head)
	var label: Label = Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.add_theme_font_size_override(&"font_size", 26)
	head.add_child(label)
	var every: Button = MenuStyle.button("全選／全不選", all)
	every.add_theme_font_size_override(&"font_size", 16)
	head.add_child(every)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	rows.add_child(scroll)
	var grid: GridContainer = GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override(&"h_separation", 8)
	grid.add_theme_constant_override(&"v_separation", 8)
	scroll.add_child(grid)
	return grid


func _switch(parent: Control, text: String, on: bool) -> CheckButton:
	var made: CheckButton = CheckButton.new()
	made.text = text
	made.button_pressed = on
	made.add_theme_font_size_override(&"font_size", 17)
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		made.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	parent.add_child(made)
	return made


func _stepper(line: HBoxContainer, change: Callable) -> Label:
	line.add_child(MenuStyle.button("－", change.bind(-1)))
	var label: Label = Label.new()
	label.custom_minimum_size = Vector2(134, 0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override(&"font_size", 18)
	line.add_child(label)
	line.add_child(MenuStyle.button("＋", change.bind(1)))
	return label
