class_name NetRoomService
extends RoomService
## RoomService that can also be in a room on the server (T-723). Until open_online() it is the plain one of this device.
## Online, the server keeps the room: send() asks for a change and shows it at once, the server's answer then settles
## it. One person per device; what is saved here (profiles) stays here, only the name and the character go out.

## In the room on the server.
signal entered
## Out of it without having asked: words for the player.
signal dropped(reason: String)
## Words from the server while in the room ("小明 離開了").
signal notice(text: String)
signal connecting
## The player here plays with another device now.
signal device_changed

const ADDRESS_KEY: String = "server_address"

var link: NetLink
var seat: int = 0
var _online: bool = false
var _hello: Dictionary = {}
var _device: StringName = &""
var _profile: String = GUEST
var _why: String = ""
## The server's machine, and whether it has sent us on to the room's own port already.
var _host: String = ""
var _moved: bool = false
## This try to get into a room, the same for the lobby and the room (NetReport).
var _request: String = ""


static func saved_address() -> String:
	return str(SaveManager.get_setting(ADDRESS_KEY, ""))


## "1.2.3.4" or "1.2.3.4:43310" -> [host, port]; [] when it cannot be one.
static func read_address(text: String) -> Array:
	var host: String = text.strip_edges()
	var port: int = NetProtocol.PORT
	if host.count(":") == 1:
		var number: String = host.get_slice(":", 1)
		host = host.get_slice(":", 0)
		if not number.is_valid_int() or number.to_int() < 1 or number.to_int() > 65535:
			return []
		port = number.to_int()
	if host.is_empty() or host.length() > 253 or not (host.is_valid_ip_address() or RegEx.create_from_string("^[A-Za-z0-9.-]+$").search(host) != null):
		return []
	return [host, port]


func is_online() -> bool:
	return _online


func is_host() -> bool:
	return not _online or (seat > 0 and room.host() == seat)


func why_not() -> String:
	if not _online:
		return super()
	var why: String = NetRules.why_not(room)
	return "host" if why.is_empty() and not is_host() else why


## A new room on the server, its maker in it: `entered` when it is there, join_failed when not.
func create_online(rules: Dictionary, device: StringName) -> void:
	_open({"want": "create", "rules": _to_send(rules)}, device)


## `text` is the code, or "CODE@address" as the room's invitation copies it.
func join_room(text: String, device: StringName = &"") -> void:
	var typed: String = text.get_slice("@", 0)
	if text.contains("@"):
		SaveManager.set_setting(ADDRESS_KEY, text.get_slice("@", 1).strip_edges())
	var code: String = PartyRoom.clean_code(typed)
	if code.is_empty():
		join_failed.emit("房間代碼是 %d 個英文字母或數字" % PartyRoom.CODE_LENGTH)
	else:
		_open({"want": "join", "code": code}, device)


func _open(wish: Dictionary, device: StringName) -> void:
	var to: Array = read_address(saved_address())
	if to.is_empty():
		join_failed.emit("先填伺服器位址，例如 34.80.1.2")
		return
	leave_all()
	_device = device if not device.is_empty() else JoinLobby.default_device()
	_profile = free_profile(GUEST, 1, 0)
	_hello = {"version": NetProtocol.VERSION, "name": _own_name(), "character": String(own_character(_profile, randi_range(1, PartyRoom.MAX_MEMBERS)))}
	_request = NetLog.uid()
	_hello["request"] = _request
	_hello.merge(wish)
	_online = true
	_moved = false
	_host = to[0]
	NetReport.phase("dial", _request)
	_dial(to[1])


func _dial(port: int) -> void:
	_why = "連不到伺服器，請確認位址與網路"
	link = NetLink.new()
	link.name = "Link"
	link.opened.connect(func() -> void:
		_why = "和伺服器的連線中斷"
		link.send(NetProtocol.pack_text(NetProtocol.Kind.HELLO, _hello), true))
	link.closed.connect(_on_closed)
	link.got.connect(_read)
	link.lost.connect(func() -> void:
		if room.phase == PartyRoom.Phase.LOBBY:   # a match says it itself, with the seconds left
			notice.emit("連線中斷，正在嘗試連回…")
		tell_phase("lost"))
	link.back.connect(func() -> void:
		notice.emit("已連回伺服器")
		tell_phase("back"))
	add_child(link)
	connecting.emit()
	if not link.start(_host, port):
		_on_closed()


func _own_name() -> String:
	return NetProtocol.clean_name(SaveManager.profile(_profile).get("name", ""))


func _on_closed() -> void:
	var inside: bool = seat > 0
	var why: String = _why
	var request: String = _request
	seat = 0
	leave_all()
	NetReport.phase("lost_for_good" if inside else "refused", request, NetReport.reason_of(why))
	NetReport.keep()
	if inside:
		dropped.emit(why)
	else:
		join_failed.emit(why)


func _read(data: PackedByteArray) -> void:
	if data.is_empty() or not [NetProtocol.Kind.WELCOME, NetProtocol.Kind.ROOM, NetProtocol.Kind.REFUSED, NetProtocol.Kind.NOTICE, NetProtocol.Kind.MOVED].has(data[0]):
		return
	var body: Variant = NetProtocol.unpack(data)
	if not body is Dictionary:
		return
	match data[0]:
		NetProtocol.Kind.WELCOME:
			seat = clampi(int(body.get("seat", 0)), 1, PartyRoom.MAX_MEMBERS)
			link.keep(str(body.get("key", "")))
			if not InputHub.assign(seat, _device):
				_device = JoinLobby.default_device()
				InputHub.assign(seat, _device)
			local[seat] = _device
			room.restore(body.get("room", {}))
			tell_phase("seated")
			NetReport.begin(link)
			entered.emit()
			changed.emit()
		NetProtocol.Kind.ROOM:
			if seat > 0:
				take_state(body)
		NetProtocol.Kind.REFUSED:
			_why = str(body.get("reason", ""))
		NetProtocol.Kind.MOVED:
			if seat == 0 and not _moved and int(body.get("port", 0)) in range(1, 65536):
				_moved = true
				tell_phase("moved")
				_hang_up()
				_dial(int(body["port"]))
		NetProtocol.Kind.NOTICE:
			notice.emit(str(body.get("text", "")))


func tell_phase(what: String) -> void:
	NetReport.phase(what, _request)


## Online the change is shown at once if the room's rules allow it; the server decides.
func send(command: Dictionary) -> bool:
	if not _online:
		return super(command)
	var what: String = str(command.get("do", ""))
	if seat == 0 or link == null or not NetRules.may(command, seat, room.host()):
		refused.emit(command)
		return false
	if what == "start" and not why_not().is_empty():
		refused.emit(command)
		return false
	var later: bool = ["next", "again", "back"].has(what)
	var guess: PartyRoom = PartyRoom.new()
	guess.restore(room.state())
	if not later and not guess.apply(command):
		refused.emit(command)
		return false
	var out: Dictionary = command.duplicate()
	if what == "rules":
		out["rules"] = _to_send(command.get("rules", {}))
	link.send(NetProtocol.pack_text(NetProtocol.Kind.COMMAND, out), true)
	if what != "start" and not later:
		take_state(guess.state())
	return true


## The games stay here: the server makes them from the ticks.
static func _to_send(rules: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: String in ["picks", "shuffle", "length"]:
		if rules.has(key):
			out[key] = rules[key]
	return out


## Online a device has one player, seated by the server: whatever they pick up, keyboard or pad, plays from then on.
func join(device: StringName) -> int:
	if not _online:
		return super(device)
	if seat == 0 or device.is_empty() or device == InputHub.TOUCH or InputHub.seat_of(device) > 0:
		return 0
	if not InputHub.assign(seat, device):
		return 0
	_device = device
	local[seat] = device
	device_changed.emit()
	changed.emit()
	return seat


func leave(which: int) -> void:
	if not _online:
		super(which)
	elif which == seat:
		leave_all()


func leave_all() -> void:
	if not _online:
		super()
		return
	if seat > 0:
		tell_phase("leave")
	NetReport.end()
	_online = false
	seat = 0
	_hang_up()
	for each: int in local.keys():
		InputHub.release(each)
	local.clear()
	room = PartyRoom.new()
	changed.emit()


func _hang_up() -> void:
	if link != null:
		link.queue_free()
		remove_child(link)
	link = null


func step_profile(which: int, step: int) -> void:
	if not _online:
		super(which, step)
		return
	_profile = free_profile(_profile, step, 0)
	send({"do": "character", "seat": which, "name": _own_name(), "character": String(own_character(_profile, which))})


func wear(which: int, character: StringName) -> void:
	super(which, character)
	if _online and _profile != GUEST and ContentCatalog.character(character) != null:
		SaveManager.set_character(_profile, character)
