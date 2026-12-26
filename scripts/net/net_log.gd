class_name NetLog
extends RefCounted
## Measurements of real matches (T-741, docs/net_metrics/): one JSON object a line, one file for each program. Off until
## open() is given a folder, and then every row() is let go at once. No names, addresses or room codes go in here.

const SCHEMA: String = "2"
const ENDING: String = ".jsonl"
## Nothing is ever deleted (PO 2026-12-26): with less room than this on the disk, no new file is begun.
const KEEP_FREE: int = 1 << 30

## What every row says besides its own: run_id, room_uid, round_uid.
var context: Dictionary = {}
var process_uid: String = uid()
## Rows that could not be written since this was last read.
var dropped: int = 0
var _file: FileAccess
var _number: int = 0


static func uid() -> String:
	return Crypto.new().generate_random_bytes(8).hex_encode()


func is_on() -> bool:
	return _file != null


func open(folder: String, role: String) -> bool:
	if folder.is_empty():
		return false
	DirAccess.make_dir_recursive_absolute(folder)
	if NetTape.room_left(folder) < KEEP_FREE:
		printerr("量測：磁碟空間不足，不再記錄")
		return false
	var path: String = folder.path_join("%s_%s_%s%s" % [role, Time.get_datetime_string_from_system(true).replace(":", ""), process_uid, ENDING])
	_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		printerr("量測：無法寫入 %s（%s）" % [path, error_string(FileAccess.get_open_error())])
	return _file != null


func row(table: String, values: Dictionary, seat: int = 0, epoch: int = 0) -> void:
	if _file == null:
		return
	_number += 1
	var out: Dictionary = {"table": table, "process_uid": process_uid, "row_seq": _number, "mono_us": Time.get_ticks_usec()}
	_write(out, values, seat, epoch)


## A row a player's machine made (NetReport.clean has been over it): it keeps its own program, number and clock.
func pass_on(table: String, origin: Dictionary, values: Dictionary, seat: int, epoch: int) -> void:
	if _file == null:
		return
	var out: Dictionary = {"table": table, "process_uid": origin["process_uid"], "row_seq": origin["row_seq"], "mono_us": origin["mono_us"], "player_uid": origin["player_uid"]}
	_write(out, values, seat, epoch)


func _write(out: Dictionary, values: Dictionary, seat: int, epoch: int) -> void:
	out["schema_version"] = SCHEMA
	out.merge(context)
	if seat > 0:
		out["seat_id"] = seat
		out["conn_epoch"] = epoch
	out.merge(values, true)
	if not _file.store_line(JSON.stringify(out)):
		dropped += 1
	_file.flush()


## What this program runs with, for run_config.
static func about(role: String) -> Dictionary:
	var memory: int = int(OS.get_memory_info().get("physical", 0))
	return {"role": role, "build_id": build_id(), "config_id": config_id(), "protocol_version": NetProtocol.VERSION,
		"wall_utc": Time.get_datetime_string_from_system(true) + "Z",
		"device_class": "%s / %s / %s / %d GB / Godot %s" % [OS.get_name(), OS.get_processor_name(), RenderingServer.get_video_adapter_name(), roundi(memory / 1073741824.0), Engine.get_version_info()["string"]]}


## The packing scripts leave build_info.json; "dev" when run from the project.
static func build_id() -> String:
	var info: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://build_info.json")) if FileAccess.file_exists("res://build_info.json") else null
	return str((info as Dictionary).get("build", "dev")).left(40) if info is Dictionary else "dev"


## Stands for every value of the feel settings and of the net code.
static func config_id() -> String:
	var said: PackedStringArray = []
	var feel: Resource = load("res://config/feel_config.tres")
	for property: Dictionary in feel.get_property_list():
		if int(property["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE != 0:
			said.append("%s=%s" % [property["name"], var_to_str(feel.get(property["name"]))])
	for script: GDScript in [NetProtocol, NetServer, NetControlSource]:
		var constants: Dictionary = script.get_script_constant_map()
		for name: String in constants:
			if constants[name] is int or constants[name] is float:
				said.append("%s=%s" % [name, constants[name]])
	said.sort()
	return "\n".join(said).md5_text().left(12)


## The middle, or another share, of some numbers; null when there are none.
static func share_of(values: PackedFloat32Array, share: float, step: float = 0.1) -> Variant:
	if values.is_empty():
		return null
	var sorted: PackedFloat32Array = values.duplicate()
	sorted.sort()
	return snappedf(sorted[int((sorted.size() - 1) * share)], step)


# ---- the machine (Linux only: elsewhere the values stay away) -----------------------------------------------

static func _proc(path: String) -> PackedStringArray:
	if OS.get_name() != "Linux":
		return []
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	return file.get_line().replace("  ", " ").split(" ", false) if file != null else PackedStringArray()


## Seconds of processor time this program has used; -1 when unknown.
static func work_seconds() -> float:
	var said: PackedStringArray = _proc("/proc/self/stat")
	# The name is in brackets and could hold spaces: counted from the closing one.
	for i: int in said.size():
		if said[i].ends_with(")"):
			return (said[i + 12].to_float() + said[i + 13].to_float()) / 100.0 if said.size() > i + 13 else -1.0
	return -1.0


static func memory_bytes() -> int:
	var said: PackedStringArray = _proc("/proc/self/statm")
	return said[1].to_int() * 4096 if said.size() > 1 else -1


## [stolen, all] processor ticks of the whole machine since it started; empty when unknown.
static func stolen_ticks() -> PackedInt64Array:
	var said: PackedStringArray = _proc("/proc/stat")
	if said.size() < 9:
		return []
	var all: int = 0
	for i: int in range(1, 9):
		all += said[i].to_int()
	return [said[8].to_int(), all]


## Adds what the last window took: processor, memory, and bytes through `host`.
class Span extends RefCounted:
	var _from: int = Time.get_ticks_usec()
	var _worked: float = NetLog.work_seconds()
	var _stolen: PackedInt64Array = NetLog.stolen_ticks()

	func close(host: ENetConnection, whole_machine: bool) -> Dictionary:
		var time: int = Time.get_ticks_usec()
		var span: int = maxi(time - _from, 1)
		var out: Dictionary = {"window_us": span, "cpu_cores": OS.get_processor_count()}
		var worked: float = NetLog.work_seconds()
		if worked >= 0.0 and _worked >= 0.0:
			out["cpu_pct"] = snappedf((worked - _worked) * 100000000.0 / span / OS.get_processor_count(), 0.01)
		var memory: int = NetLog.memory_bytes()
		if memory >= 0:
			out["rss_bytes"] = memory
		if host != null:
			out["tx_bytes"] = int(host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA))
			out["rx_bytes"] = int(host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA))
		var stolen: PackedInt64Array = NetLog.stolen_ticks() if whole_machine else PackedInt64Array()
		if stolen.size() == 2 and _stolen.size() == 2 and stolen[1] > _stolen[1]:
			out["steal_pct"] = snappedf((stolen[0] - _stolen[0]) * 100.0 / (stolen[1] - _stolen[1]), 0.01)
		_from = time
		_worked = worked
		_stolen = stolen
		return out
