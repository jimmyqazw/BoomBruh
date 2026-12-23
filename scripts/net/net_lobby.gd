class_name NetLobby
extends Node
## Several rooms on one server (T-724). Players come here first; each room is a NetServer in a program of its own, at a
## port of its own, so rooms cannot disturb or slow each other and one that breaks takes nobody else with it. The lobby
## plays nothing: it sends whoever opens a room to a waiting NetServer and whoever has a code to the room with it
## (Kind.MOVED). One empty room is always kept ready, so nobody waits for a program to start.
##   godot --headless --path . res://scenes/net/net_lobby.tscn -- [--port=43310] [--rooms=4] [--pack=/path/server.pck] [--time-limit=<s>]
## The rooms take the ports after its own: with 4 rooms 43311 to 43314.

const MOST_ROOMS: int = 32
const MAX_GUESTS: int = 256
const MAX_MESSAGES: int = 30
const HELLO_SECONDS: float = 5.0
## Longest wait for a room that is still starting.
const PATIENCE: float = 20.0
## A room handed out to someone who never came is free again after this.
const HELD_SECONDS: float = 30.0
## After a room's program failed to start.
const RETRY_SECONDS: float = 5.0


class Room extends RefCounted:
	var port: int = 0
	var code: String = ""
	## Only the program started for this room knows it.
	var key: String = ""
	var process: int = 0
	## Its line to the lobby, 0 while it is starting.
	var peer: int = 0
	var people: int = 0
	## Someone was in: it ends when they have left and is never handed out again.
	var used: bool = false
	## When it was handed out; below 0 while it waits.
	var given: float = -1.0

	func free_to_give() -> bool:
		return peer != 0 and not used and given < 0.0


class Guest extends RefCounted:
	var peer: int = 0
	var joined: float = 0.0
	var messages: int = 0
	var answered: bool = false
	## Wants a new room and waits for one to be ready.
	var waits: bool = false


var _peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
var _rooms: Array[Room] = []
var _guests: Dictionary[int, Guest] = {}
var _port: int = 0
var _most: int = 4
var _clock: float = 0.0
var _second: float = 0.0
var _retry_at: float = 0.0
var _next: int = 0


func _ready() -> void:
	Engine.physics_ticks_per_second = 30
	Engine.max_fps = 30
	_port = NetProtocol.argument("port", str(NetProtocol.PORT)).to_int()
	_most = clampi(NetProtocol.argument("rooms", "4").to_int(), 1, MOST_ROOMS)
	var failed: Error = _peer.create_server(_port, MAX_GUESTS)
	if failed != OK:
		printerr("連線伺服器：無法使用連接埠 %d（%s）" % [_port, error_string(failed)])
		get_tree().quit(1)
		return
	_peer.peer_connected.connect(_on_connected)
	_peer.peer_disconnected.connect(_on_left)
	print("連線伺服器已啟動：連接埠 %d，最多同時 %d 個房間（連接埠 %d～%d）" % [_port, _most, _port + 1, _port + _most])
	_keep_ready()


## Only the programs started here.
func _exit_tree() -> void:
	for room: Room in _rooms:
		if OS.is_process_running(room.process):
			OS.kill(room.process)
	_peer.close()


func _physics_process(delta: float) -> void:
	_clock += delta
	_peer.poll()
	while _peer.get_available_packet_count() > 0:
		var from: int = _peer.get_packet_peer()
		_read(from, _peer.get_packet())
	_second += delta
	if _second < 1.0:
		return
	_second = 0.0
	for guest: Guest in _guests.values():
		guest.messages = 0
		if not guest.answered and _clock - guest.joined > (PATIENCE if guest.waits else HELLO_SECONDS):
			_refuse(guest, "伺服器忙碌中，請再試一次" if guest.waits else "沒有收到加入要求")
	for room: Room in _rooms.duplicate():
		if not OS.is_process_running(room.process):
			_rooms.erase(room)
			if room.used:
				print("[%s] 房間結束，目前 %d 個房間" % [room.code, busy()])
			elif room.peer == 0:
				_retry_at = _clock + RETRY_SECONDS
				printerr("房間程式沒有啟動（連接埠 %d）" % room.port)
		elif not room.used and room.given >= 0.0 and _clock - room.given > HELD_SECONDS:
			room.given = -1.0
	_keep_ready()


## Rooms with people in them, or someone on the way.
func busy() -> int:
	return _rooms.filter(func(room: Room) -> bool: return room.used or room.given >= 0.0).size()


func _keep_ready() -> void:
	if _clock < _retry_at or _rooms.size() >= _most or _rooms.any(func(room: Room) -> bool: return not room.used and room.given < 0.0):
		return
	var room: Room = Room.new()
	for step: int in _most:
		var port: int = _port + 1 + (_next + step) % _most
		if not _rooms.any(func(other: Room) -> bool: return other.port == port):
			room.port = port
			_next = port - _port
			break
	while room.code.is_empty() or _rooms.any(func(other: Room) -> bool: return other.code == room.code):
		room.code = PartyRoom.new_code()
	room.key = Crypto.new().generate_random_bytes(16).hex_encode()
	var pack: String = NetProtocol.argument("pack")
	var args: PackedStringArray = ["--headless"]
	args.append_array(["--path", ProjectSettings.globalize_path("res://")] if pack.is_empty() else ["--main-pack", pack])
	args.append_array(["res://scenes/net/net_server.tscn", "--", "--port=%d" % room.port, "--lobby=%d" % _port, "--key=" + room.key, "--code=" + room.code])
	if not NetProtocol.argument("time-limit").is_empty():
		args.append("--time-limit=" + NetProtocol.argument("time-limit"))
	room.process = OS.create_process(OS.get_executable_path(), args)
	if room.process > 0:
		_rooms.append(room)
	else:
		_retry_at = _clock + RETRY_SECONDS


func _on_connected(peer: int) -> void:
	var guest: Guest = Guest.new()
	guest.peer = peer
	guest.joined = _clock
	var line: ENetPacketPeer = _peer.get_peer(peer)
	if line != null:
		line.set_timeout(32, NetProtocol.GONE_FROM, NetProtocol.GONE_AT_LAST)
	_guests[peer] = guest


func _on_left(peer: int) -> void:
	_guests.erase(peer)
	for room: Room in _rooms:
		if room.peer == peer:
			room.peer = 0
			room.people = 0
			room.used = true   # it ends by itself


func _read(from: int, data: PackedByteArray) -> void:
	if data.is_empty() or data[0] != NetProtocol.Kind.HELLO:
		return
	for room: Room in _rooms:
		if room.peer == from:
			_hear(room, NetProtocol.read_text(data))
			return
	var guest: Guest = _guests.get(from)
	if guest == null or guest.answered or guest.waits:
		return
	guest.messages += 1
	if guest.messages > MAX_MESSAGES:
		_refuse(guest, "送出的資料太多")
		return
	var hello: Dictionary = NetProtocol.read_text(data)
	if hello.get("key") is String:
		for room: Room in _rooms:
			if room.peer == 0 and not room.used and room.key == hello["key"]:
				room.peer = from
				_guests.erase(from)
				_hear(room, hello)
				_serve_waiting()
				return
	if str(hello.get("version")).to_float() != NetProtocol.VERSION:
		_refuse(guest, "遊戲版本不同，請更新後再加入")
	elif str(hello.get("want", "")) == "create":
		if busy() >= _most:
			_refuse(guest, "伺服器的 %d 個房間都有人了，請稍後再開" % _most)
			return
		guest.waits = true
		_serve_waiting()
	else:
		var code: String = PartyRoom.clean_code(str(hello.get("code", "")))
		for room: Room in _rooms:
			if room.code == code and room.peer != 0 and (room.people > 0 or room.given >= 0.0):   # the room itself knows best
				_send_on(guest, room)
				return
		_refuse(guest, "找不到這個房間，請確認代碼")


## A room says how many are in it.
func _hear(room: Room, said: Dictionary) -> void:
	room.people = clampi(int(said["people"]), 0, PartyRoom.MAX_MEMBERS) if said.get("people") is float else 0
	if room.people > 0 and not room.used:
		room.used = true
		print("[%s] 房間開始，目前 %d 個房間" % [room.code, busy()])
		_keep_ready()


## First come, first served.
func _serve_waiting() -> void:
	for guest: Guest in _guests.values():
		if not guest.waits or guest.answered:
			continue
		var ready: Array[Room] = _rooms.filter(func(room: Room) -> bool: return room.free_to_give())
		if ready.is_empty():
			return
		ready[0].given = _clock
		_send_on(guest, ready[0])
		_keep_ready()


func _send_on(guest: Guest, room: Room) -> void:
	_answer(guest, NetProtocol.pack(NetProtocol.Kind.MOVED, {"port": room.port}))


func _refuse(guest: Guest, reason: String) -> void:
	_answer(guest, NetProtocol.pack(NetProtocol.Kind.REFUSED, {"reason": reason}))


## Says it and ends the connection once that has arrived.
func _answer(guest: Guest, data: PackedByteArray) -> void:
	guest.answered = true
	_peer.set_target_peer(guest.peer)
	_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE
	_peer.put_packet(data)
	var line: ENetPacketPeer = _peer.get_peer(guest.peer)
	if line != null:
		line.peer_disconnect_later()
