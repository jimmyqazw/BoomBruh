class_name JoinLobby
extends Control
## Joining a game (T-703; as the original's join screen since T-709). Any key of a keyboard area or any pad button
## takes a place; everyone's name and face stand in a list, in team games one list under each team's name:
##   left / right  team      up / down  profile      bomb  character      punch, jump or grab  ready
## Once ready, any of these buttons takes it back. When everyone here is ready the game starts. The tip on top
## changes every few seconds. Mouse and touch: a tap on a name is its ready button.
## Reads the room, sends requests (RoomService); keeps nothing of its own.

signal back

const TIP_SECONDS: float = 4.0
const FACE: float = 46.0

var service: RoomService

var _title: Label
var _tip: Label
var _next: Label
var _columns: HBoxContainer
var _bots: Label
var _touch_join: Button
var _input_reader: SeatInput = SeatInput.new()
var _time: float = 0.0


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
	var rows: VBoxContainer = MenuStyle.page(self)
	_title = MenuStyle.back_bar(rows, "", func() -> void: back.emit())
	_tip = MenuStyle.hint()
	_tip.add_theme_font_size_override(&"font_size", 24)
	rows.add_child(_tip)
	_next = MenuStyle.hint()
	_next.modulate = Color(1, 1, 1, 0.75)
	rows.add_child(_next)
	rows.add_child(MenuStyle.space())
	_columns = HBoxContainer.new()
	_columns.alignment = BoxContainer.ALIGNMENT_CENTER
	_columns.add_theme_constant_override(&"separation", 60)
	rows.add_child(_columns)
	_bots = MenuStyle.hint()
	rows.add_child(_bots)
	rows.add_child(MenuStyle.space())
	_touch_join = MenuStyle.button("觸控加入", func() -> void: service.join(InputHub.TOUCH))
	_touch_join.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_touch_join.visible = touch_join_allowed()
	rows.add_child(_touch_join)
	var keys: Label = MenuStyle.hint()
	keys.add_theme_font_size_override(&"font_size", 16)
	keys.text = MainMenu.controls_guide()
	rows.add_child(keys)
	service.changed.connect(_refresh)
	visibility_changed.connect(_refresh)
	_refresh()


func _process(delta: float) -> void:
	if is_visible_in_tree():
		_time += delta
		_tip.text = tips()[int(_time / TIP_SECONDS) % tips().size()]


func tips() -> PackedStringArray:
	if service.room.members.is_empty():
		return ["按任意按鈕加入……"]
	var out: PackedStringArray = ["按出拳鍵準備好，全員準備好就開始"]
	if _teams():
		out.append("按左右更換隊伍")
	out.append("按上下更換玩家設定檔")
	out.append("按炸彈鍵更換角色")
	if service.room.members.size() < service.room.limit():
		out.append("按任意按鈕加入……")
	return out


## For mouse and touch: ready, or not any more.
func toggle_ready(seat: int) -> void:
	if service.room.members.has(seat) and service.local.has(seat):
		service.send({"do": "ready", "seat": seat, "on": not bool(service.room.members[seat]["ready"])})


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or service.room.phase != PartyRoom.Phase.LOBBY:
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
	if did["button"] != &"" and (did["button"] != &"bomb" or bool(service.room.members[seat]["ready"])):
		toggle_ready(seat)
	elif did["button"] == &"bomb":
		service.step_character(seat, 1)
	elif move.y != 0:
		service.step_profile(seat, move.y)
	elif move.x != 0 and _teams():
		service.send({"do": "team", "seat": seat, "team": 1 if move.x < 0 else 2})


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		back.emit()


## The colour of a person's name: their team's, or their seat's.
static func seat_color(person: Dictionary, teams: bool) -> Color:
	if teams:
		return TeamManager.TEAM_COLORS[clampi(int(person.get("team", 1)), 1, 2) - 1]
	return TeamManager.TEAM_COLORS[posmod(int(person.get("seat", 1)) - 1, TeamManager.TEAM_COLORS.size())]


func _teams() -> bool:
	return not service.room.alone() and service.room.has_kind(String(GameSetup.TEAMS))


func _refresh() -> void:
	if not is_visible_in_tree():
		return
	var room: PartyRoom = service.room
	_title.text = "房間 %s" % room.code
	_next.text = str(room.rules["title"])
	if room.games().size() == 1:
		var game: Dictionary = room.games()[0]
		var arena: ArenaEntry = ContentCatalog.arena(StringName(str(game.get("arena", ""))))
		_next.text += "・%s" % (arena.title() if arena != null else "")
	if room.games().any(func(g: Dictionary) -> bool: return g.has("solo")):
		_next.text += "・個人賽（有第二位玩家加入就改為團隊賽）" if room.alone() else "・團隊賽"
	if service.room.limit() < PartyRoom.MAX_MEMBERS:
		_next.text += "・最多 %d 人" % service.room.limit()
	if not service.is_online():
		_next.text += "\n連線功能還沒開放，代碼暫時不能給別台電腦使用"
	for old: Node in _columns.get_children():
		_columns.remove_child(old)
		old.queue_free()
	for side: int in ([1, 2] if _teams() else [0]):
		var column: VBoxContainer = VBoxContainer.new()
		column.custom_minimum_size = Vector2(330, 0)
		column.add_theme_constant_override(&"separation", 6)
		_columns.add_child(column)
		if side > 0:
			var word: Label = Label.new()
			word.text = HudInGame.TEAM_WORDS[side - 1]
			word.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			word.add_theme_font_size_override(&"font_size", 34)
			word.add_theme_color_override(&"font_color", TeamManager.TEAM_COLORS[side - 1].lightened(0.3))
			column.add_child(word)
		for seat: int in service.seats():
			if side == 0 or int(room.members[seat]["team"]) == side:
				column.add_child(_row(seat))
	var bots: int = service.bot_count()
	_bots.text = "＋ %d 位電腦玩家" % bots if bots > 0 else ""
	_touch_join.disabled = room.members.size() >= room.limit()


func _row(seat: int) -> Button:
	var member: Dictionary = service.room.members[seat]
	var row: Button = MenuStyle.button("", toggle_ready.bind(seat), false)
	row.custom_minimum_size = Vector2(0, FACE + 14.0)
	row.tooltip_text = InputHub.device_name(service.local.get(seat, &""))
	var line: HBoxContainer = HBoxContainer.new()
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 7)
	line.offset_left = 18.0
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_theme_constant_override(&"separation", 12)
	row.add_child(line)
	var entry: CharacterEntry = ContentCatalog.character(StringName(str(member["character"])))
	var face: TextureRect = MenuStyle.picture(entry.portrait if entry != null else null)
	face.custom_minimum_size = Vector2(FACE, FACE)
	line.add_child(face)
	var label: Label = Label.new()
	label.name = "Words"
	label.text = "%dP %s%s" % [seat, service.name_of(seat), "（準備好了）" if bool(member["ready"]) else ""]
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	label.add_theme_color_override(&"font_color", seat_color(member, _teams()).lightened(0.35))
	line.add_child(label)
	return row
