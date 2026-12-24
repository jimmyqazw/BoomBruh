class_name NetLink
extends Node
## A player's line to the server (T-723): connects, sends and hands over what arrives, in order. NetRoomService and
## NetClient share one. --lag (milliseconds there and back), --jitter and --loss (percent) on the command line imitate
## a worse connection than the real one.

signal opened
## The line is gone, or never came about.
signal closed
signal got(data: PackedByteArray)

const OPEN_SECONDS: float = 8.0

var _peer: ENetMultiplayerPeer = ENetMultiplayerPeer.new()
var _open: bool = false
var _over: bool = false
var _waited: float = 0.0
var _lag: float = 0.0
var _jitter: float = 0.0
var _loss: float = 0.0
## Waiting their imitated time: [when, data, reliable].
var _out: Array[Array] = []
var _in: Array[Array] = []
## Hung up by the other side while imitated messages are still on their way: those come first, as on a real line.
var _hung_up: bool = false
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = -60
	process_priority = -60
	_lag = clampf(NetProtocol.argument("lag", "0").to_float(), 0.0, 2000.0) / 2000.0
	_jitter = clampf(NetProtocol.argument("jitter", "0").to_float(), 0.0, 500.0) / 1000.0
	_loss = clampf(NetProtocol.argument("loss", "0").to_float(), 0.0, 90.0) / 100.0


func _exit_tree() -> void:
	_over = true
	_peer.close()


## `near`: to a program on the same machine.
func start(host: String, port: int, near: bool = false) -> bool:
	_peer.peer_connected.connect(func(_id: int) -> void:
		_open = true
		_peer.get_peer(MultiplayerPeer.TARGET_PEER_SERVER).set_timeout(32,
			NetProtocol.NEAR_GONE_FROM if near else NetProtocol.GONE_FROM, NetProtocol.NEAR_GONE_AT_LAST if near else NetProtocol.GONE_AT_LAST)
		opened.emit())
	_peer.peer_disconnected.connect(func(_id: int) -> void:
		_hung_up = true
		if _in.is_empty():
			_end())
	return _peer.create_client(host, port) == OK


func is_open() -> bool:
	return _open


func send(data: PackedByteArray, reliable: bool) -> void:
	if not _imitates():
		_put(data, reliable)
	elif reliable or _rng.randf() >= _loss:
		_out.append([NetClient.now() + _lag + (0.0 if reliable else _rng.randf() * _jitter), data, reliable])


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
	if not _hung_up:
		_peer.poll()
	while not _over and not _hung_up and _peer.get_available_packet_count() > 0:
		var reliable: bool = _peer.get_packet_mode() == MultiplayerPeer.TRANSFER_MODE_RELIABLE
		var data: PackedByteArray = _peer.get_packet()
		if not _imitates():
			got.emit(data)
		elif reliable or _rng.randf() >= _loss:
			# Reliable messages keep their order, so they all wait the same.
			_in.append([NetClient.now() + _lag + (0.0 if reliable else _rng.randf() * _jitter), data])
	for waiting: Array in _in.duplicate():
		if float(waiting[0]) <= NetClient.now():
			_in.erase(waiting)
			got.emit(waiting[1])
	if _hung_up:
		if _in.is_empty() and not _over:
			_end()
		return
	for waiting: Array in _out.duplicate():
		if float(waiting[0]) <= NetClient.now():
			_out.erase(waiting)
			_put(waiting[1], waiting[2])


func _imitates() -> bool:
	return _lag > 0.0 or _jitter > 0.0 or _loss > 0.0


func _put(data: PackedByteArray, reliable: bool) -> void:
	if not _open:
		return
	_peer.set_target_peer(MultiplayerPeer.TARGET_PEER_SERVER)
	_peer.transfer_mode = MultiplayerPeer.TRANSFER_MODE_RELIABLE if reliable else MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
	_peer.transfer_channel = 0 if reliable else 1
	_peer.put_packet(data)


func _end() -> void:
	if not _over:
		_over = true
		_open = false
		closed.emit()
