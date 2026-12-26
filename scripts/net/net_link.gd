class_name NetLink
extends Node
## A player's line to the server (T-723): connects, sends and hands over what arrives, in order. NetRoomService and
## NetClient share one. --lag (milliseconds there and back), --jitter and --loss (percent) on the command line imitate
## a worse connection than the real one, --hole=8:6 one that is gone for 6 seconds, 8 seconds after entering the room,
## --spike=100:2 one that holds everything back for 100 ms every 2 seconds, as a busy Wi-Fi does. --line=<json> is a real
## player's line, as tests/net_replay.gd takes it from a tape (T-743).

signal opened
## The line is gone, or never came about.
signal closed
signal got(data: PackedByteArray)
## Nothing is heard from the server: it dials anew (T-733). And: the server is heard again.
signal lost
signal back

const OPEN_SECONDS: float = 15.0
## Silence after which it dials anew beside the old line, and how long each try gets. ENet alone waits twice as long
## before each new try, so after a long hole it comes back far too late.
const QUIET_SECONDS: float = 3.0
const DIAL_SECONDS: float = 3.0

var _peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
var _open: bool = false
var _over: bool = false
var _waited: float = 0.0
var _lag: float = 0.0
var _jitter: float = 0.0
var _loss: float = 0.0
var _spike: Vector2 = Vector2.ZERO
## Waiting their imitated time: [when, data, reliable].
var _out: Array[Array] = []
var _in: Array[Array] = []
## Hung up by the other side while imitated messages are still on their way: those come first, as on a real line.
var _hung_up: bool = false
var _host: String = ""
var _port: int = 0
## From WELCOME: gives the place in the room back on another line. Empty: this line is not dialled anew.
var _key: String = ""
## Reliable messages that have arrived.
var _count: int = 0
var _heard: float = 0.0
var _lost: bool = false
## A new line being tried, and the old one until the server has answered on the new.
var _dial: ENetMultiplayerPeer
var _before: ENetMultiplayerPeer
var _next_dial: float = 0.0
var _next_alive: float = 0.0
## The imitated hole, from and until.
var _hole: Vector2 = Vector2.ZERO
## A recorded line: {"every": seconds, "down" and "up": [[least ms, most ms, share lost], ...]}, over and over.
var _real: Dictionary = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _last_reliable: Dictionary[String, float] = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -60
	process_priority = -60
	_lag = clampf(NetProtocol.argument("lag", "0").to_float(), 0.0, 2000.0) / 2000.0
	_jitter = clampf(NetProtocol.argument("jitter", "0").to_float(), 0.0, 500.0) / 1000.0
	var spike: PackedFloat64Array = NetProtocol.argument("spike").split_floats(":")
	if spike.size() == 2 and spike[1] > 0.0:
		_spike = Vector2(clampf(spike[0] / 1000.0, 0.0, spike[1]), spike[1])
	_loss = clampf(NetProtocol.argument("loss", "0").to_float(), 0.0, 90.0) / 100.0
	if not NetProtocol.argument("line").is_empty():
		var said: Variant = JSON.parse_string(FileAccess.get_file_as_string(NetProtocol.argument("line")))
		if said is Dictionary and float(said.get("every", 0.0)) > 0.0 and not (said.get("up", []) as Array).is_empty() and not (said.get("down", []) as Array).is_empty():
			_real = said
		else:
			printerr("連線：讀不到線路檔 ", NetProtocol.argument("line"))


func _exit_tree() -> void:
	_over = true
	for line: ENetMultiplayerPeer in [_peer, _dial, _before]:
		if line != null:
			line.close()


## `near`: to a program on the same machine.
func start(host: String, port: int, near: bool = false) -> bool:
	_host = host
	_port = port
	_peer.peer_connected.connect(func(_id: int) -> void:
		_open = true
		_peer.get_peer(MultiplayerPeer.TARGET_PEER_SERVER).set_timeout(32,
			NetProtocol.NEAR_GONE_FROM if near else NetProtocol.GONE_LINE, NetProtocol.NEAR_GONE_AT_LAST if near else NetProtocol.GONE_LINE)
		opened.emit())
	_peer.peer_disconnected.connect(_on_hung_up.bind(_peer).unbind(1))
	return _peer.create_client(host, port) == OK


func _on_hung_up(line: ENetMultiplayerPeer) -> void:
	if line != _peer:
		return
	_hung_up = true
	if _in.is_empty():
		_end()


## The player has a place in the room now, which `key` gives back.
func keep(key: String) -> void:
	_key = key
	var hole: PackedFloat64Array = NetProtocol.argument("hole").split_floats(":")
	if hole.size() == 2:
		_hole = Vector2(hole[0], hole[0] + hole[1]) + Vector2.ONE * NetClient.now()
	_heard = NetClient.now()


# ---- a hole in the line ------------------------------------------------------------------------------------

func _mind_silence() -> void:
	if _key.is_empty() or _over or _hung_up:
		return
	var time: float = NetClient.now()
	if time >= _next_alive:
		_next_alive = time + NetProtocol.ALIVE_SECONDS
		send(PackedByteArray([NetProtocol.Kind.ALIVE]), false)
	if _dial != null and not _in_hole():
		_dial.poll()
	if time - _heard > NetProtocol.GONE_AT_LAST / 1000.0:
		_end()
	elif (_lost or time - _heard > QUIET_SECONDS) and time >= _next_dial:
		_next_dial = time + DIAL_SECONDS
		_forget(_dial)
		_dial = ENetMultiplayerPeer.new()
		_dial.peer_connected.connect(_on_dialled.bind(_dial).unbind(1))
		if _dial.create_client(_host, _port) != OK:   # no network at all just now
			_dial = null
		if not _lost:
			_lost = true
			lost.emit()


## The new line stands. The old one is let go only when the server has answered, which has then moved the player over.
func _on_dialled(line: ENetMultiplayerPeer) -> void:
	if line != _dial:
		return
	_dial = null
	_forget(_before)
	_before = _peer
	_peer = line
	_next_dial = NetClient.now() + DIAL_SECONDS
	_peer.get_peer(MultiplayerPeer.TARGET_PEER_SERVER).set_timeout(32, NetProtocol.GONE_LINE, NetProtocol.GONE_LINE)
	_peer.peer_disconnected.connect(_on_hung_up.bind(_peer).unbind(1))
	_put(NetProtocol.pack_text(NetProtocol.Kind.HELLO, {"version": NetProtocol.VERSION, "want": "resume", "key": _key, "got": _count}), true)


func _on_heard() -> void:
	_heard = NetClient.now()
	# The old line speaking again is not enough: what must arrive waits there for ENet's next try.
	if _before != null:
		_forget(_before)
		_before = null
		_lost = false
		back.emit()


## Without a word to the server, which would take a goodbye for the player's.
func _forget(line: ENetMultiplayerPeer) -> void:
	if line == null:
		return
	var server: ENetPacketPeer = line.get_peer(MultiplayerPeer.TARGET_PEER_SERVER)
	if server != null and server.is_active():
		server.reset()
	line.close()


func is_open() -> bool:
	return _open


## Nothing comes just now: what is sent goes down with the old line once a new one stands.
func is_lost() -> bool:
	return _lost


## Seconds a packet takes there and back on the line itself, without anything kept back on either side; 0 when unknown.
func round_trip() -> float:
	var server: ENetPacketPeer = _peer.get_peer(MultiplayerPeer.TARGET_PEER_SERVER) if _open and not _over and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED else null
	return server.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) / 1000.0 + 2.0 * _lag if server != null else 0.0


func send(data: PackedByteArray, reliable: bool) -> void:
	if not _imitates():
		_put(data, reliable)
	elif reliable or _rng.randf() >= _lost_share("up"):
		_out.append([_arrives(reliable, "up"), data, reliable])


## Reliable, but in a queue of its own: when a piece is lost, the game's messages do not wait for it (T-743).
func send_beside(data: PackedByteArray) -> void:
	if _imitates():
		_out.append([_arrives(true), data, true, 2])
	else:
		_put(data, true, 2)


## How much the round trip varies (ms) and the share of packets ENet itself saw lost.
func line_numbers() -> Vector2:
	var server: ENetPacketPeer = _peer.get_peer(MultiplayerPeer.TARGET_PEER_SERVER) if _open and not _over and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED else null
	return Vector2(server.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME_VARIANCE), server.get_statistic(ENetPacketPeer.PEER_PACKET_LOSS) / 65536.0) if server != null else Vector2.ZERO


func _physics_process(delta: float) -> void:
	_take_in()
	if not _open and not _over:
		_waited += delta
		if _waited > OPEN_SECONDS:
			_end()


## Also before every picture, so what has just arrived is already in it.
func _process(_delta: float) -> void:
	_take_in()


func _take_in() -> void:
	if _over:
		return
	if not _hung_up and not _in_hole():
		_peer.poll()
	while not _in_hole() and not _over and not _hung_up and _peer.get_available_packet_count() > 0:
		var reliable: bool = _peer.get_packet_mode() == MultiplayerPeer.TRANSFER_MODE_RELIABLE
		var data: PackedByteArray = _peer.get_packet()
		_count += int(reliable)
		_on_heard()
		if not _imitates():
			got.emit(data)
		elif reliable or _rng.randf() >= _lost_share("down"):
			# Reliable messages keep their order, so they all wait the same.
			_in.append([_arrives(reliable, "down"), data])
	for waiting: Array in _in.duplicate():
		if float(waiting[0]) <= NetClient.now():
			_in.erase(waiting)
			got.emit(waiting[1])
	_mind_silence()
	if _hung_up:
		if _in.is_empty() and not _over:
			_end()
		return
	for waiting: Array in _out.duplicate():
		if float(waiting[0]) <= NetClient.now():
			_out.erase(waiting)
			_put(waiting[1], waiting[2], int(waiting[3]) if waiting.size() > 3 else -1)


func _imitates() -> bool:
	return _lag > 0.0 or _jitter > 0.0 or _loss > 0.0 or _spike.x > 0.0 or not _real.is_empty()


## [least ms, most ms, share lost] of the recorded line just now.
func _real_now(way: String) -> Array:
	var all: Array = _real[way]
	return all[int(NetClient.now() / float(_real["every"])) % all.size()]


func _lost_share(way: String) -> float:
	return _loss if _real.is_empty() else float(_real_now(way)[2])


func _arrives(reliable: bool, way: String = "up") -> float:
	var time: float = NetClient.now() + _lag + (0.0 if reliable else _rng.randf() * _jitter)
	if not _real.is_empty():
		var now: Array = _real_now(way)
		# Reliable messages keep their order: the slowest of the moment, never before the last one.
		time += (float(now[1]) if reliable else lerpf(float(now[0]), float(now[1]), _rng.randf())) / 1000.0
		if reliable:
			time = maxf(time, _last_reliable.get(way, 0.0))
			_last_reliable[way] = time
	var into: float = fmod(time, _spike.y) if _spike.x > 0.0 else 0.0
	return time + _spike.x - into if into < _spike.x else time


func _in_hole() -> bool:
	return _hole != Vector2.ZERO and NetClient.now() >= _hole.x and NetClient.now() < _hole.y


func _put(data: PackedByteArray, reliable: bool, channel: int = -1) -> void:
	if not _open or _in_hole() or _peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	_peer.set_target_peer(MultiplayerPeer.TARGET_PEER_SERVER)
	_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	_peer.transfer_channel = channel if channel >= 0 else (0 if reliable else 1)
	_peer.put_packet(data)


func _end() -> void:
	if not _over:
		_over = true
		_open = false
		closed.emit()
