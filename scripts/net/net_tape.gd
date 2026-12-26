class_name NetTape
extends RefCounted
## One whole game as the server saw it (T-743), to be looked at or played again later (tests/net_replay.gd): every
## packet with buttons, every state, every happening, how the lines and the machine did, and what the players' machines
## measured. No names, room codes or addresses. Written in packed blocks, each on another thread, so a program that is
## killed loses the last seconds only and no step waits for the disk.
## A file: MAGIC, then blocks of [packed bytes, bytes, zlib data]. The data is entries: kind (8 bits), seat (8), length
## (16), time since the beginning in hundredths of a millisecond (32), and the content.

const MAGIC: String = "BGT1"
const ENDING: String = ".bgt"
const HEAD: int = 8
const FLUSH_BYTES: int = 60000
const FLUSH_MSEC: int = 2000
## Nothing is ever deleted: with less room than this on the disk nothing more is written.
const KEEP_FREE: int = 3 << 30
const LONGEST_ENTRY: int = 65535
const LARGEST_BLOCK: int = 1 << 24

enum Kind {
	SETUP = 1,   ## JSON: the game, who plays, the version, the first step and the seed.
	INPUT,       ## Step (32), the packet as it came.
	STATE,       ## NetProtocol.pack_state with everybody in it.
	EVENT,       ## NetProtocol.pack of an EVENT.
	LINE,        ## LINE_WORDS, ten times a second for each player.
	STEPS,       ## The first step (32), then what each took, in hundredths of a millisecond (16).
	CLIENT,      ## A packed block of NetTrace, as the player's machine sent it.
	NOTE,        ## JSON: someone left, came back or had loaded; what a punch or grab met.
	END,         ## JSON: the result.
}

const LINE_WORDS: Array[String] = ["tick", "cursor", "offset", "buffer_steps", "sees_back_steps", "quiet_steps", "rtt_ms", "rtt_var_ms", "enet_loss", "loss_up"]

var _path: String = ""
var _buffer: PackedByteArray = []
var _began: int = 0
var _flushed: int = 0
var _task: int = -1
var _keep_free: int = KEEP_FREE


func is_on() -> bool:
	return not _path.is_empty()


static func room_left(folder: String) -> int:
	var dir: DirAccess = DirAccess.open(folder)
	return dir.get_space_left() if dir != null else 0


func open(folder: String, name: String, keep_free: int = KEEP_FREE) -> bool:
	_keep_free = keep_free
	if folder.is_empty() or room_left(folder) < keep_free:
		return false
	var path: String = folder.path_join("tape_%s_%s%s" % [Time.get_datetime_string_from_system(true).replace(":", ""), name, ENDING])
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(MAGIC.to_ascii_buffer())
	_path = path
	_began = Time.get_ticks_usec()
	_flushed = Time.get_ticks_msec()
	return true


func put(kind: Kind, content: PackedByteArray, seat: int = 0) -> void:
	if _path.is_empty() or content.size() > LONGEST_ENTRY:
		return
	_buffer.append_array(entry(kind, content, seat, (Time.get_ticks_usec() - _began) / 10))
	if _buffer.size() >= FLUSH_BYTES or Time.get_ticks_msec() - _flushed >= FLUSH_MSEC:
		_flush()


static func entry(kind: int, content: PackedByteArray, seat: int, time: int) -> PackedByteArray:
	var out: PackedByteArray = []
	out.resize(HEAD)
	out[0] = kind
	out[1] = seat
	out.encode_u16(2, content.size())
	out.encode_u32(4, time & 0xffffffff)
	out.append_array(content)
	return out


func put_words(kind: Kind, what: Dictionary, seat: int = 0) -> void:
	if not _path.is_empty():
		put(kind, JSON.stringify(what).to_utf8_buffer(), seat)


func put_packet(tick: int, packet: PackedByteArray, seat: int) -> void:
	var out: PackedByteArray = []
	out.resize(4)
	out.encode_u32(0, tick)
	out.append_array(packet)
	put(Kind.INPUT, out, seat)


func close() -> void:
	if _path.is_empty():
		return
	_flush()
	_wait()
	_path = ""


func _wait() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1


func _flush() -> void:
	_flushed = Time.get_ticks_msec()
	if _buffer.is_empty():
		return
	_wait()   # done long ago, unless the disk is stuck
	var data: PackedByteArray = _buffer
	_buffer = []
	if room_left(_path.get_base_dir()) < _keep_free:
		printerr("比賽錄製：磁碟空間不足，停止錄製")
		_path = ""
		return
	_task = WorkerThreadPool.add_task(_write.bind(_path, data))


static func _write(path: String, data: PackedByteArray) -> void:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ_WRITE)
	if file == null:
		return
	file.seek_end()
	var packed: PackedByteArray = data.compress(FileAccess.COMPRESSION_DEFLATE)
	file.store_32(packed.size())
	file.store_32(data.size())
	file.store_buffer(packed)


## Every entry of a file: [kind, seat, time in seconds, content]. One that was cut off gives what is whole.
static func read(path: String) -> Array[Array]:
	var out: Array[Array] = []
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_buffer(4) != MAGIC.to_ascii_buffer():
		return out
	while file.get_position() + 8 <= file.get_length():
		var packed: int = file.get_32()
		var size: int = file.get_32()
		if packed <= 0 or size <= 0 or size > LARGEST_BLOCK or file.get_position() + packed > file.get_length():
			break
		out.append_array(split(file.get_buffer(packed).decompress(size, FileAccess.COMPRESSION_DEFLATE)))
	return out


static func split(data: PackedByteArray) -> Array[Array]:
	var out: Array[Array] = []
	var at: int = 0
	while at + HEAD <= data.size():
		var length: int = data.decode_u16(at + 2)
		if at + HEAD + length > data.size():
			break
		out.append([data[at], data[at + 1], data.decode_u32(at + 4) / 100000.0, data.slice(at + HEAD, at + HEAD + length)])
		at += HEAD + length
	return out


static func words(content: PackedByteArray) -> Dictionary:
	var said: Variant = JSON.parse_string(content.get_string_from_utf8())
	return said if said is Dictionary else {}
