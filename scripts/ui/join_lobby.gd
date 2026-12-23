class_name JoinLobby
extends Control
## The room (T-703; four teams of two and a bench for those who watch since T-713, after the PO's picture). Any key of
## a keyboard area or any pad button takes a place. Then, each with their own keys:
##   left / right / up / down  team (right of the teams: watch)      bomb  character      grab  profile
##   punch or jump, the host (the house on their picture)  start
## Mouse and touch: a person's row picks them, an empty place moves the picked one there, a face changes the
## character, the robot in a team's header adds a computer player and its row takes it away again.
## Reads the room, sends requests (RoomService); keeps nothing of its own but who is picked.

signal back
## 地圖: other arenas and modes for this room.
signal choose_games

## Where the teams stand on the board: red and blue above yellow and green.
const PLACES: Dictionary[int, Vector2i] = {2: Vector2i(0, 0), 1: Vector2i(1, 0), 4: Vector2i(0, 1), 3: Vector2i(1, 1)}
const SLOT: float = 48.0
const FACE: float = 38.0
const WHY: Dictionary[String, String] = {"games": "還沒選模式，按「地圖」挑選", "players": "至少要有一位玩家上場",
	"sides": "這個模式要兩隊對打，請分成兩隊或加入電腦", "people": "線上房間要至少兩位玩家上場，按「邀請」把代碼給朋友",
	"host": "等房主開始遊戲"}

var service: RoomService

var _title: Label
var _edit: LineEdit
var _kind: Label
var _picture: TextureRect
var _note: Label
var _start: Button
var _lock: Button
var _knob: PanelContainer
var _touch_join: Button
var _popup: Control
## Only the host may use these.
var _host_buttons: Array[Button] = []
var _said: String = ""
## Team (WATCH for the bench) -> what holds its places; team -> its header and robot button.
var _lists: Dictionary[int, VBoxContainer] = {}
var _heads: Dictionary[int, PanelContainer] = {}
var _robots: Dictionary[int, Button] = {}
var _input_reader: SeatInput = SeatInput.new()
var _picked: int = 0


static func create(what: RoomService) -> JoinLobby:
	var screen: JoinLobby = JoinLobby.new()
	screen.service = what
	return screen


## The touch button joins a touch player, so it is only offered where there is a touch screen.
static func touch_join_allowed() -> bool:
	return DisplayServer.is_touchscreen_available()


func _ready() -> void:
	theme = MenuStyle.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right"]:
		frame.add_theme_constant_override("margin_" + side, 56)
	for side: String in ["top", "bottom"]:
		frame.add_theme_constant_override("margin_" + side, 16)
	add_child(frame)
	var board: PanelContainer = RoomStyle.panel(RoomStyle.BOARD, 30.0, Vector2.ZERO, {"weave_size": 360.0, "weave_depth": 0.42, "puff": 12.0,
		"thread": Color(RoomStyle.THREAD, 0.85), "seam": 9.0, "shadow": 0.7})
	frame.add_child(board)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 10)
	board.add_child(rows)
	_build_band(rows)
	var inner: MarginContainer = MarginContainer.new()
	inner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side: String in ["left", "right", "bottom"]:
		inner.add_theme_constant_override("margin_" + side, 22 if side != "bottom" else 10)
	rows.add_child(inner)
	var body: VBoxContainer = VBoxContainer.new()
	body.add_theme_constant_override(&"separation", 10)
	inner.add_child(body)
	_build_card(body)
	_build_teams(body)
	_build_foot(body)
	service.changed.connect(_refresh)
	if service is NetRoomService:
		(service as NetRoomService).notice.connect(func(text: String) -> void:
			_said = text
			_refresh()
			get_tree().create_timer(6.0).timeout.connect(func() -> void:
				if _said == text:
					_said = ""
					_refresh()))
	visibility_changed.connect(_refresh)
	_refresh()


func _build_band(rows: VBoxContainer) -> void:
	var band: PanelContainer = RoomStyle.panel(RoomStyle.BAND, 22.0, Vector2(20, 10), {"weave": RoomStyle.CORDUROY, "weave_size": 74.0,
		"weave_depth": 0.42, "thread": RoomStyle.THREAD, "seam": 5.0})
	rows.add_child(band)
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 16)
	band.add_child(line)
	var away: Button = RoomStyle.button(&"back", "", func() -> void: back.emit(), RoomStyle.CARD, 21, RoomStyle.INK)
	away.tooltip_text = "離開房間"
	away.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(away)
	var head: Label = RoomStyle.label("自訂房間", 36, RoomStyle.CREAM)
	head.add_theme_color_override(&"font_shadow_color", Color(0.2, 0.08, 0.04, 0.75))
	head.add_theme_constant_override(&"shadow_offset_y", 3)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(head)
	_lock = Button.new()
	_lock.custom_minimum_size = Vector2(112, 46)
	_lock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_lock.pressed.connect(func() -> void: service.send({"do": "lock", "on": not service.room.locked}))
	RoomStyle.paint(_lock, RoomStyle.WELL, 20, false)
	_knob = RoomStyle.panel(RoomStyle.CARD, 20.0, Vector2(14, 6), {"weave_depth": 0.26})
	_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_knob.size = Vector2(62, 46)
	_knob.add_child(RoomIcon.create(&"open", 28.0, RoomStyle.FAINT))
	_lock.add_child(_knob)
	line.add_child(_lock)
	_start = RoomStyle.button(&"play", "開始遊戲", start, RoomStyle.GO, 24, Color(0.16, 0.17, 0.06))
	RoomStyle.words(_start).add_theme_color_override(&"font_color", Color(0.16, 0.17, 0.06))
	line.add_child(_start)


func _build_card(body: VBoxContainer) -> void:
	var card: PanelContainer = RoomStyle.panel(RoomStyle.CARD, 20.0, Vector2(14, 9), {"weave": RoomStyle.TWEED, "weave_size": 96.0, "weave_depth": 0.08,
		"thread": Color(RoomStyle.ORANGE, 0.8), "seam": 5.0})
	body.add_child(card)
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 14)
	card.add_child(line)
	_picture = MenuStyle.picture(null)
	_picture.custom_minimum_size = Vector2(98, 54)
	var frame: PanelContainer = RoomStyle.panel(RoomStyle.WELL, 10.0, Vector2(5, 5), {"shadow": 0.3})
	frame.add_child(_picture)
	line.add_child(frame)
	var words: VBoxContainer = VBoxContainer.new()
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override(&"separation", 0)
	line.add_child(words)
	var top: HBoxContainer = HBoxContainer.new()
	top.add_theme_constant_override(&"separation", 8)
	words.add_child(top)
	_title = RoomStyle.label("", 23)
	top.add_child(_title)
	_edit = LineEdit.new()
	_edit.max_length = PartyRoom.NAME_LENGTH
	_edit.custom_minimum_size = Vector2(250, 0)
	_edit.add_theme_font_size_override(&"font_size", 18)
	_edit.text_submitted.connect(func(_text: String) -> void: _rename())
	_edit.focus_exited.connect(_rename)
	_edit.hide()
	top.add_child(_edit)
	var pen: Button = RoomStyle.button(&"pencil", "", _open_rename, RoomStyle.CARD, 12, RoomStyle.FAINT)
	pen.custom_minimum_size = Vector2(32, 32)
	pen.tooltip_text = "改房間名稱"
	top.add_child(pen)
	_host_buttons.append(pen)
	_kind = RoomStyle.label("", 16, RoomStyle.ORANGE.darkened(0.15))
	_kind.clip_text = true
	_kind.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	words.add_child(_kind)
	for made: Button in [RoomStyle.button(&"gear", "房間設定", open_settings), RoomStyle.button(&"map", "地圖", func() -> void: choose_games.emit()),
			RoomStyle.button(&"invite", "邀請", open_invite)]:
		made.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(made)
		_host_buttons.append(made)
	_host_buttons.pop_back()                                 # anyone may invite


func _build_teams(body: VBoxContainer) -> void:
	var sides: HBoxContainer = HBoxContainer.new()
	sides.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sides.add_theme_constant_override(&"separation", 14)
	body.add_child(sides)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_stretch_ratio = 3.4
	grid.add_theme_constant_override(&"h_separation", 14)
	grid.add_theme_constant_override(&"v_separation", 10)
	sides.add_child(grid)
	for team: int in PLACES:
		_well(grid, team, HudInGame.TEAM_WORDS[team - 1])
	_well(sides, PartyRoom.WATCH, "觀戰者")


## One team's box: its coloured header with the robot, and its places.
func _well(parent: Control, team: int, text: String) -> void:
	var well: PanelContainer = RoomStyle.panel(RoomStyle.WELL, 18.0, Vector2(9, 9), {"weave_depth": 0.3, "shadow": 0.35})
	well.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	well.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(well)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 7)
	well.add_child(rows)
	var head: PanelContainer = RoomStyle.panel(RoomStyle.SAND, 11.0, Vector2.ZERO, {"weave_depth": 0.26, "thread": Color(RoomStyle.THREAD, 0.7), "seam": 3.5,
		"puff": 6.0, "shadow": 0.4})
	head.custom_minimum_size = Vector2(0, 34)
	rows.add_child(head)
	_heads[team] = head
	var words: Label = RoomStyle.label(text, 20, RoomStyle.CREAM)
	words.add_theme_color_override(&"font_shadow_color", Color(0.12, 0.06, 0.03, 0.7))
	words.add_theme_constant_override(&"shadow_offset_y", 2)
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_child(words)
	if team != PartyRoom.WATCH:
		var robot: Button = RoomStyle.button(&"bot", "＋", func() -> void: service.send({"do": "bot", "team": team, "step": 1}), RoomStyle.CARD, 16, RoomStyle.INK)
		robot.custom_minimum_size = Vector2(66, 32)
		robot.size_flags_horizontal = Control.SIZE_SHRINK_END
		robot.tooltip_text = "加入電腦玩家"
		head.add_child(robot)
		_robots[team] = robot
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override(&"separation", 7)
	rows.add_child(list)
	_lists[team] = list


func _build_foot(body: VBoxContainer) -> void:
	_note = RoomStyle.label("", 16, RoomStyle.CREAM)
	_note.add_theme_color_override(&"font_outline_color", Color(0.2, 0.11, 0.06))
	_note.add_theme_constant_override(&"outline_size", 6)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_note.custom_minimum_size = Vector2(0, 42)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(_note)
	_touch_join = RoomStyle.button(&"plus", "觸控加入", func() -> void: service.join(InputHub.TOUCH))
	_touch_join.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_touch_join.visible = touch_join_allowed()
	body.add_child(_touch_join)


# ---- what people do ---------------------------------------------------------------------------------------

func start() -> void:
	service.send({"do": "start", "seat": service.room.host()})


## The person the mouse moves: the one last clicked, else the first of this device.
func picked() -> int:
	if service.local.has(_picked) and service.room.members.has(_picked):
		return _picked
	for seat: int in service.seats():
		if service.local.has(seat):
			return seat
	return 0


## An empty place was clicked. With nobody here yet, the first keyboard (or the touch screen) comes in.
func take_place(team: int) -> void:
	var seat: int = picked()
	if seat == 0:
		seat = service.join(default_device())
	if seat > 0:
		service.send({"do": "team", "seat": seat, "team": team})


static func default_device() -> StringName:
	if touch_join_allowed():
		return InputHub.TOUCH
	var all: Array[StringName] = InputHub.devices()
	return all[0] if not all.is_empty() else &""


## One step on the board, over full teams; right of the teams is the bench.
func step_team(seat: int, move: Vector2i) -> bool:
	var here: int = int(service.room.members[seat]["team"])
	var at: Vector2i = PLACES.get(here, Vector2i(2, 0))
	for i: int in 2:
		at += move
		var to: int = PartyRoom.WATCH if at.x == 2 else int(PLACES.find_key(at)) if PLACES.values().has(at) else -1
		if to < 0:
			return false
		if service.send({"do": "team", "seat": seat, "team": to}):
			return true
		if to == PartyRoom.WATCH:
			return false
	return false


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or service.room.phase != PartyRoom.Phase.LOBBY or is_instance_valid(_popup) or _edit.visible:
		return
	var did: Dictionary = _input_reader.read(event)
	if did.is_empty():
		return
	var seat: int = did["seat"]
	if not service.room.members.has(seat):
		if service.join(did["device"]) > 0:
			get_viewport().set_input_as_handled()
		return
	get_viewport().set_input_as_handled()
	var move: Vector2i = did["move"]
	if move != Vector2i.ZERO:
		step_team(seat, move)
	elif did["button"] == &"bomb":
		service.step_character(seat, 1)
	elif did["button"] == &"grab":
		service.step_profile(seat, 1)
	elif did["button"] != &"" and seat == service.room.host():
		start()


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.is_action_pressed(&"ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if is_instance_valid(_popup):
		close_popup()
	elif _edit.visible:
		_edit.hide()
		_refresh()
	else:
		back.emit()


# ---- the windows over it ----------------------------------------------------------------------------------

func _open_rename() -> void:
	_edit.text = service.title()
	_title.hide()
	_edit.show()
	_edit.grab_focus()
	_edit.edit()
	_edit.select_all()


func _rename() -> void:
	if not _edit.visible:
		return
	_edit.hide()
	if _edit.text != service.title():
		service.send({"do": "title", "title": _edit.text})
	_refresh()


## 房間設定: how long, in what order, how fast. Changes count at once.
func open_settings() -> void:
	var rows: VBoxContainer = _open_popup("房間設定")
	_popup.set_meta(&"host", true)
	_number(rows, "打幾場", "length", GameSetup.TEAMS, 2)
	_toggle(rows, "隨機順序", "shuffle")
	if not service.is_online():
		_toggle(rows, "史詩慢動作", "epic")


## 邀請: the code for others to type.
func open_invite() -> void:
	var rows: VBoxContainer = _open_popup("邀請朋友")
	var code: Label = RoomStyle.label(service.room.code, 54, RoomStyle.BLUE)
	code.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(code)
	var copy: Button = RoomStyle.button(&"", "複製房間代碼", Callable(), RoomStyle.GO)
	copy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(service.room.code + ("@" + NetRoomService.saved_address() if service.is_online() else ""))
		RoomStyle.words(copy).text = "已複製")
	rows.add_child(copy)
	var words: String = "朋友在「加入房間」貼上複製的內容就能進來，\n或輸入代碼和伺服器位址 %s" % NetRoomService.saved_address()
	if not service.is_online():
		words = "這是本機房間，別台電腦不能加入；要連線請在創建時打開「線上房間」。\n同一台電腦的朋友按自己的按鍵或手把就能加入。"
	var said: Label = RoomStyle.label(words, 17)
	said.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(said)


func close_popup() -> void:
	if is_instance_valid(_popup):
		remove_child(_popup)
		_popup.queue_free()
	_popup = null


func _open_popup(text: String) -> VBoxContainer:
	close_popup()
	var shade: ColorRect = ColorRect.new()
	shade.color = Color(0.2, 0.12, 0.04, 0.5)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.is_pressed():
			close_popup())
	add_child(shade)
	_popup = shade
	var middle: CenterContainer = CenterContainer.new()
	middle.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	middle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.add_child(middle)
	var card: PanelContainer = RoomStyle.panel(RoomStyle.CARD, 26.0, Vector2(36, 28), {"weave": RoomStyle.TWEED, "weave_size": 110.0, "weave_depth": 0.07,
		"thread": Color(RoomStyle.ORANGE, 0.85), "seam": 9.0, "puff": 12.0, "shadow": 0.7})
	card.custom_minimum_size = Vector2(480, 0)
	middle.add_child(card)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 16)
	card.add_child(rows)
	var top: HBoxContainer = HBoxContainer.new()
	rows.add_child(top)
	var head: Label = RoomStyle.label(text, 28)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(head)
	var shut: Button = RoomStyle.button(&"cross", "", close_popup, RoomStyle.CARD, 16, RoomStyle.INK)
	top.add_child(shut)
	shut.grab_focus()
	return rows


func _row_in(rows: VBoxContainer, text: String) -> HBoxContainer:
	var line: HBoxContainer = HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 10)
	rows.add_child(line)
	var said: Label = RoomStyle.label(text, 20)
	said.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(said)
	return line


func _number(rows: VBoxContainer, text: String, rule: String, which: StringName, by: int) -> void:
	var line: HBoxContainer = _row_in(rows, text)
	var value: Label = RoomStyle.label("", 20)
	value.custom_minimum_size = Vector2(118, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var change: Callable = func(step: int) -> void:
		var now: int = int(service.room.rules[rule])
		var next: int = clampi((now if now > 0 else RoomCreate.LENGTHS[which]) + step, 1, RoomCreate.LONGEST[which])
		if step != 0:
			service.send({"do": "rules", "rules": {rule: next}})
			SaveManager.set_setting("series_" + String(which), next)
		value.text = RoomCreate.series_text(next)
	line.add_child(RoomStyle.button(&"", "－", change.bind(-by)))
	line.add_child(value)
	line.add_child(RoomStyle.button(&"", "＋", change.bind(by)))
	change.call(0)


func _toggle(rows: VBoxContainer, text: String, rule: String) -> void:
	var line: HBoxContainer = _row_in(rows, text)
	var button: Button = RoomStyle.button(&"", "關閉", Callable())
	button.custom_minimum_size.x = 96
	var show_it: Callable = func() -> void:
		var on: bool = bool(service.room.rules[rule])
		RoomStyle.words(button).text = "開啟" if on else "關閉"
		RoomStyle.paint(button, RoomStyle.GO if on else RoomStyle.CARD, 16)
	button.pressed.connect(func() -> void:
		service.send({"do": "rules", "rules": {rule: not bool(service.room.rules[rule])}})
		show_it.call())
	line.add_child(button)
	show_it.call()


# ---- showing it -------------------------------------------------------------------------------------------

func _refresh() -> void:
	if not is_visible_in_tree():
		close_popup()
		_edit.hide()
		return
	var room: PartyRoom = service.room
	_title.text = service.title()
	_title.visible = not _edit.visible
	_kind.text = kind_text()
	var first: Dictionary = room.games()[0] if not room.games().is_empty() else {}
	var arena: ArenaEntry = ContentCatalog.arena(StringName(str(first.get("arena", ""))))
	_picture.texture = arena.preview if arena != null else null
	(_knob.get_child(0) as RoomIcon).kind = &"locked" if room.locked else &"open"
	(_knob.get_child(0) as RoomIcon).color = RoomStyle.ORANGE if room.locked else RoomStyle.FAINT
	_knob.position.x = _lock.custom_minimum_size.x - _knob.size.x if room.locked else 0.0
	_lock.tooltip_text = "房間已上鎖，新玩家不能加入" if room.locked else "房間開放中，按一下上鎖"
	_start.disabled = not service.why_not().is_empty()
	var mine: bool = service.is_host()
	_lock.disabled = not mine
	for each: Button in _host_buttons:
		each.disabled = not mine
		each.modulate.a = 1.0 if mine else 0.55
	if not mine and is_instance_valid(_popup) and _popup.has_meta(&"host"):
		close_popup()
	_start.modulate.a = 0.6 if _start.disabled else 1.0
	_note.text = note_text()
	for team: int in _lists:
		_fill(team)
	_touch_join.visible = touch_join_allowed() and not service.is_online()
	_touch_join.disabled = room.locked or not service.local.find_key(InputHub.TOUCH) == null


## "7 戰 4 勝・36 種玩法輪流", or with one game "7 戰 4 勝・死鬥 - 圓盤". Co-op, alone or beside other games, has no series.
func kind_text() -> String:
	var room: PartyRoom = service.room
	if room.games().is_empty():
		return ""
	var what: String = str(room.rules["title"])
	if room.games().size() == 1:
		var arena: ArenaEntry = ContentCatalog.arena(StringName(str(room.games()[0].get("arena", ""))))
		what += " - %s" % (arena.title() if arena != null else "")
	else:
		what = "%d 種玩法輪流" % room.games().size()
	if room.coop_only():
		return what + "・合作，不分隊"
	if PartyRoom.kind_in(PartyRoom.versions(room.games(), false), str(room.rules["kind"])) == "mixed":
		return "每場各自結算・" + what
	var length: int = int(room.rules["length"])
	return RoomCreate.series_text(length if length > 0 else RoomCreate.LENGTHS[GameSetup.TEAMS]) + "・" + what


## What keeps it from starting, what is left out, and the keys.
func note_text() -> String:
	var room: PartyRoom = service.room
	if room.members.is_empty():
		return "按任意按鍵加入房間"
	var said: PackedStringArray = []
	if not _said.is_empty():
		said.append(_said)
	var why: String = service.why_not()
	if why.is_empty() and room.players() == 1 and room.bot_total() == 0 and room.kind() != String(GameSetup.COOP):
		said.append("還沒有對手，按隊伍旁的機器人＋加入電腦")
	if not why.is_empty():
		said.append("兩隊以上時不能只玩兩隊對打的模式，請減為兩隊" if why == "sides" and room.sides().size() > 2 else WHY[why])
	elif room.played().size() < room.games().size():
		said.append("目前的分隊可玩 %d 種，另外 %d 種要剛好兩隊才會出現" % [room.played().size(), room.games().size() - room.played().size()])
	elif room.limit() < PartyRoom.MAX_MEMBERS:
		said.append("含合作模式，最多 %d 人上場" % room.limit())
	if room.locked and _said.is_empty():
		said.append("房間已上鎖，新玩家不能加入")
	said.append("上下左右換隊　炸彈鍵換角色　抓取鍵換設定檔　房主按出拳鍵開始")
	return "\n".join([said[0], "　".join(said.slice(1))]) if said.size() > 1 else said[0]


func _fill(team: int) -> void:
	var room: PartyRoom = service.room
	var list: VBoxContainer = _lists[team]
	for old: Node in list.get_children():
		list.remove_child(old)
		old.queue_free()
	var closed: bool = team > room.team_limit()
	if team != PartyRoom.WATCH:
		RoomStyle.recolor(_heads[team], RoomStyle.TEAMS[team - 1].lerp(RoomStyle.SAND, 0.75 if closed else 0.0))
		_robots[team].visible = not closed and not room.coop_only()
		_robots[team].disabled = room.room_on(team) <= 0 or not service.is_host()
		_robots[team].modulate.a = 0.55 if _robots[team].disabled else 1.0
	for seat: int in room.people_on(team):
		list.add_child(_person(seat))
	for i: int in room.bots_on(team):
		list.add_child(_robot(team))
	while list.get_child_count() < (PartyRoom.WATCHERS if team == PartyRoom.WATCH else PartyRoom.TEAM_SIZE):
		list.add_child(_empty(team, closed))


func _place(color: Color, action: Callable) -> Button:
	var place: Button = Button.new()
	place.custom_minimum_size = Vector2(0, SLOT)
	place.size_flags_vertical = Control.SIZE_EXPAND_FILL
	place.focus_mode = Control.FOCUS_NONE
	place.pressed.connect(action)
	RoomStyle.paint(place, color, 16)
	return place


func _line_in(place: Button) -> HBoxContainer:
	var line: HBoxContainer = HBoxContainer.new()
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 8.0
	line.offset_right = -12.0
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override(&"separation", 10)
	place.add_child(line)
	return line


func _empty(team: int, closed: bool) -> Button:
	var place: Button = _place(RoomStyle.EMPTY, take_place.bind(team))
	place.disabled = closed
	var words: Label = RoomStyle.label("兩隊模式未開放" if closed else "空位", 18, RoomStyle.FAINT)
	words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	place.add_child(words)
	return place


func _robot(team: int) -> Button:
	var place: Button = _place(RoomStyle.CARD, func() -> void: service.send({"do": "bot", "team": team, "step": -1}))
	place.tooltip_text = "移除電腦玩家"
	place.disabled = not service.is_host()
	var line: HBoxContainer = _line_in(place)
	line.add_child(RoomIcon.create(&"bot", FACE - 8.0, RoomStyle.SAND))
	var words: Label = RoomStyle.label("電腦玩家", 18)
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(words)
	line.add_child(RoomIcon.create(&"cross", 16.0, RoomStyle.FAINT))
	return place


## A small patch with a word on it.
func _word(text: String, color: Color) -> PanelContainer:
	var tag: PanelContainer = RoomStyle.panel(color, 8.0, Vector2(9, 2), {"puff": 4.0, "shadow": 0.3})
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_child(RoomStyle.label(text, 15, RoomStyle.CREAM))
	return tag


func _person(seat: int) -> Button:
	var member: Dictionary = service.room.members[seat]
	var mine: bool = service.local.has(seat)
	var place: Button = _place(RoomStyle.CARD, func() -> void:
		_picked = seat if mine else _picked
		_refresh())
	place.tooltip_text = InputHub.device_name(service.local.get(seat, &""))
	if seat == picked() and service.local.size() > 1:
		RoomStyle.cord(place, true)
	var line: HBoxContainer = _line_in(place)
	var entry: CharacterEntry = ContentCatalog.character(StringName(str(member["character"])))
	var face: Button = Button.new()
	face.custom_minimum_size = Vector2(FACE, FACE)
	face.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	face.focus_mode = Control.FOCUS_NONE
	face.disabled = not mine
	face.tooltip_text = "換角色"
	face.pressed.connect(func() -> void: service.step_character(seat, 1))
	RoomStyle.plain(face, RoomStyle.SAND, int(FACE * 0.5))
	var image: TextureRect = MenuStyle.picture(entry.portrait if entry != null else null)
	image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	face.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	face.add_child(image)
	line.add_child(face)
	if seat == service.room.host():
		var crown: PanelContainer = _word("房主", RoomStyle.BLUE)
		crown.name = "Host"
		line.add_child(crown)
	var words: Label = RoomStyle.label(service.name_of(seat), 20)
	words.name = "Words"
	words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	words.clip_text = true
	words.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	line.add_child(words)
	if mine:
		line.add_child(_word("%dP" % seat, RoomStyle.ORANGE))
		if service.local.size() > 1:
			var out: Button = RoomStyle.button(&"cross", "", func() -> void: service.leave(seat), Color.TRANSPARENT, 11, RoomStyle.FAINT)
			RoomStyle.paint(out, Color(RoomStyle.CARD, 0.0), 10, false)
			out.focus_mode = Control.FOCUS_NONE
			out.custom_minimum_size = Vector2(24, 24)
			out.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			out.tooltip_text = "退出房間"
			line.add_child(out)
	return place
