class_name NetTrace
extends RefCounted
## What this player's machine saw of one game, picture by picture (T-743): every picture's length and where the own
## character was drawn, when every state came, every press and how it was answered, every correction, and once a second
## how the machine did. Only while the player shares (NetReport.is_on). NetMeter sums a game up; this is the whole of it.
## It goes to the room's server in small packed pieces beside the game's own messages, and into that game's NetTape.

## Entries as in NetTape. All numbers are 32-bit fractions unless told otherwise.
enum Kind {
	DEVICE = 1,  ## JSON: screen, renderer, settings, and what is played with.
	PICTURE,     ## PICTURE_WORDS, packed by picture().
	STATE,       ## Its step (32), bytes (16).
	PRESS,       ## Button (8), this machine's step (32), whether it was shown at once (8), the last known delay in ms (16).
	EVENT,       ## Kind (8), its step (32), how late it came against the picture in ms (signed 16).
	ERROR,       ## How far the own character was off, in mm (16).
	HEALTH,      ## HEALTH_WORDS, once a second.
	LINE,        ## 0 lost, 1 back (8).
}

const PICTURE_WORDS: Array[String] = ["pictures", "length_ms", "longest_ms", "view_tick", "x", "y", "z", "nearest_m", "nearest_member", "flags"]
const HEALTH_WORDS: Array[String] = ["fps", "process_ms", "physics_ms", "render_cpu_ms", "render_gpu_ms", "draw_calls", "primitives", "objects", "video_mb", "memory_mb", "nodes", "audio_delay_ms",
	"window_w", "window_h", "focused", "rtt_ms", "rtt_var_ms", "enet_loss", "felt_ms", "behind_ms", "uneven_ms", "loss_up", "loss_down", "corrected_m", "server_ahead_s"]
const ALIVE: int = 1
const LEADS: int = 2
const BUSY: int = 4
const HOLDS: int = 8
## Pictures quicker than this (s) share an entry.
const FINEST: float = 0.0065
const PIECE_BYTES: int = 1500
const PIECE_MSEC: int = 1000
const HEALTH_SECONDS: float = 1.0
## Pieces that wait while the line is gone, and how many go out at once afterwards, with the time between.
const MOST_WAITING: int = 400
const GAP_MSEC: int = 150

var _on: bool = false
var _link: NetLink
var _began: int = 0
var _data: PackedByteArray = []
var _cut_at: int = 0
var _pieces: Array[PackedByteArray] = []
var _number: int = 0
var _next: int = 0
var _summed: float = 0.0
var _count: int = 0
var _longest: float = 0.0
var _health_left: float = 0.0
var _errors_read: int = 0
var _viewport: RID


func is_on() -> bool:
	return _on


func start(link: NetLink, viewport: Viewport, errors_so_far: int) -> void:
	_on = NetReport.is_on() and link != null
	if not _on:
		return
	_link = link
	_began = Time.get_ticks_usec()
	_cut_at = Time.get_ticks_msec()
	_errors_read = errors_so_far
	_viewport = viewport.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(_viewport, true)
	var size: Vector2i = DisplayServer.window_get_size()
	var screen: Vector2i = DisplayServer.screen_get_size()
	_words(Kind.DEVICE, {"build": NetLog.build_id(), "os": OS.get_name(), "os_version": OS.get_version(), "cpu": OS.get_processor_name(), "cores": OS.get_processor_count(),
		"gpu": RenderingServer.get_video_adapter_name(), "renderer": RenderingServer.get_current_rendering_method(), "driver": RenderingServer.get_current_rendering_driver_name(),
		"screen": [screen.x, screen.y], "window": [size.x, size.y], "refresh": DisplayServer.screen_get_refresh_rate(), "vsync": DisplayServer.window_get_vsync_mode(), "max_fps": Engine.max_fps,
		"quality": GameSettings.QUALITY_NAMES[clampi(ModelQuality.level, 0, GameSettings.QUALITY_NAMES.size() - 1)], "physics_hz": Engine.physics_ticks_per_second,
		"touch": DisplayServer.is_touchscreen_available(), "pads": Input.get_connected_joypads().size(), "wall_utc": Time.get_datetime_string_from_system(true) + "Z"})


func stop() -> void:
	if not _on:
		return
	_on = false
	RenderingServer.viewport_set_measure_render_time(_viewport, false)
	_cut()
	while not _pieces.is_empty() and _may_send():
		_send_one()


func _add(kind: Kind, content: PackedByteArray) -> void:
	if _on:
		_data.append_array(NetTape.entry(kind, content, 0, (Time.get_ticks_usec() - _began) / 10))


func _words(kind: Kind, what: Dictionary) -> void:
	_add(kind, JSON.stringify(what).to_utf8_buffer())


## After every picture. `view` is the server's step that is shown, `now` what NetClient._how_late says.
func picture(delta: float, view: float, own: NetPuppet, puppets: Array, flags: int, now: Callable) -> void:
	if not _on:
		return
	_summed += delta
	_count += 1
	_longest = maxf(_longest, delta)
	if _summed >= FINEST:
		var out: PackedByteArray = []
		out.resize(21)
		out[0] = mini(_count, 255)
		out.encode_u16(1, clampi(roundi(_summed * 100000.0), 0, 65535))
		out.encode_u16(3, clampi(roundi(_longest * 100000.0), 0, 65535))
		out.encode_float(5, view)
		var alive: bool = is_instance_valid(own) and not own.dead
		var near: float = 65.5
		var who: int = 0
		if alive:
			var at: Vector3 = own.torso().global_position
			for other: NetPuppet in puppets:
				if is_instance_valid(other) and other != own and not other.dead and not other.is_queued_for_deletion() and other.torso().global_position.distance_to(at) < near:
					near = other.torso().global_position.distance_to(at)
					who = int(other.get_meta(&"member", 0))
			for axis: int in 3:
				out.encode_s16(9 + 2 * axis, clampi(roundi(at[axis] * 200.0), -32768, 32767) if at.is_finite() else 0)
		out.encode_u16(15, roundi(near * 1000.0))
		out.encode_u16(17, who)
		out[19] = flags | (ALIVE if alive else 0)
		_add(Kind.PICTURE, out)
		_summed = 0.0
		_count = 0
		_longest = 0.0
	_health_left -= delta
	if _health_left <= 0.0:
		_health_left = HEALTH_SECONDS
		_health(now.call())
	if _data.size() >= PIECE_BYTES or (Time.get_ticks_msec() - _cut_at >= PIECE_MSEC and not _data.is_empty()):
		_cut()
	if not _pieces.is_empty() and Time.get_ticks_msec() >= _next and _may_send():
		_next = Time.get_ticks_msec() + GAP_MSEC
		_send_one()


func _health(now: Dictionary) -> void:
	var errors: PackedFloat32Array = now["errors"]
	for i: int in range(_errors_read, errors.size()):
		var off: PackedByteArray = []
		off.resize(2)
		off.encode_u16(0, clampi(roundi(errors[i] * 1000.0), 0, 65535))
		_add(Kind.ERROR, off)
	_errors_read = errors.size()
	var size: Vector2i = DisplayServer.window_get_size()
	var line: Vector2 = _link.line_numbers()
	var values: PackedFloat32Array = [Performance.get_monitor(Performance.TIME_FPS), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		RenderingServer.viewport_get_measured_render_time_cpu(_viewport) + RenderingServer.get_frame_setup_time_cpu(), RenderingServer.viewport_get_measured_render_time_gpu(_viewport),
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.AUDIO_OUTPUT_LATENCY) * 1000.0, size.x, size.y, float(DisplayServer.window_is_focused()),
		float(now["trip"]) * 1000.0, line.x, line.y, float(now["felt"]) * 1000.0, float(now["behind"]) * 1000.0, float(now["uneven"]) * 1000.0, now["up"], now["down"], now["pulled"], now["ahead"]]
	_add(Kind.HEALTH, values.to_byte_array())


func state(tick: int, bytes: int) -> void:
	if not _on:
		return
	var out: PackedByteArray = []
	out.resize(6)
	out.encode_u32(0, tick)
	out.encode_u16(4, mini(bytes, 65535))
	_add(Kind.STATE, out)


func press(button: int, step: int, shown: bool, delay: float) -> void:
	if not _on:
		return
	var out: PackedByteArray = []
	out.resize(8)
	out[0] = button
	out.encode_u32(1, step)
	out[5] = int(shown)
	out.encode_u16(6, clampi(roundi(delay * 1000.0), 0, 65535))
	_add(Kind.PRESS, out)


func event(kind: int, tick: int, late: float) -> void:
	if not _on:
		return
	var out: PackedByteArray = []
	out.resize(7)
	out[0] = kind
	out.encode_u32(1, tick)
	out.encode_s16(5, clampi(roundi(late * 1000.0), -32768, 32767))
	_add(Kind.EVENT, out)


func line(is_back: bool) -> void:
	_add(Kind.LINE, PackedByteArray([int(is_back)]))


func _cut() -> void:
	_cut_at = Time.get_ticks_msec()
	if _data.is_empty():
		return
	var out: PackedByteArray = []
	out.resize(5)
	out[0] = NetProtocol.Kind.TRACE
	out.encode_u16(1, _number & 0xffff)
	out.encode_u16(3, mini(_data.size(), 65535))
	out.append_array(_data.compress(FileAccess.COMPRESSION_DEFLATE))
	_number += 1
	_data = []
	if out.size() <= NetProtocol.TRACE_BYTES and _pieces.size() < MOST_WAITING:
		_pieces.append(out)


func _may_send() -> bool:
	return is_instance_valid(_link) and _link.is_open() and not _link.is_lost()


func _send_one() -> void:
	_link.send_beside(_pieces.pop_front())


## The entries in a piece as it lies on a tape: [kind, 0, seconds, content].
static func read(piece: PackedByteArray) -> Array[Array]:
	if piece.size() < 6 or piece[0] != NetProtocol.Kind.TRACE:
		return []
	return NetTape.split(piece.slice(5).decompress(piece.decode_u16(3), FileAccess.COMPRESSION_DEFLATE))


static func read_picture(content: PackedByteArray) -> Array:
	if content.size() != 21:
		return []
	return [content[0], content.decode_u16(1) / 100.0, content.decode_u16(3) / 100.0, content.decode_float(5), content.decode_s16(9) / 200.0, content.decode_s16(11) / 200.0, content.decode_s16(13) / 200.0,
		content.decode_u16(15) / 1000.0, content.decode_u16(17), content[19]]
