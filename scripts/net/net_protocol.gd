class_name NetProtocol
extends RefCounted
## What travels between the match server and the players (T-905). The server alone runs physics and rules; a client
## sends buttons and gets poses back. Nothing a client sends can carry a position, a hit or a score.
##   client -> server: HELLO (once), COMMAND (a change of the room), INPUT (60 a second)
##   server -> client: WELCOME, ROOM, NOTICE, START, EVENT, RESULT, REFUSED, MOVED (reliable), STATE (40 a second, a lost one is not sent again)
## A server with several rooms (NetLobby) answers HELLO with MOVED: the room is at another port of the same machine.
## Numbers are packed small: a character with its 14 body parts is under 200 bytes.

const VERSION: int = 3
const PORT: int = 43310
const MAX_CLIENTS: int = 8
## Physics steps between two states (120 steps a second).
const STATE_EVERY: int = 3
const INPUT_EVERY: int = 2
const NAME_LENGTH: int = 16
## Silence after which the other side counts as gone, in ms (ENet would wait up to 30 s); long enough to load an arena.
const GONE_FROM: int = 5000
const GONE_AT_LAST: int = 12000
## Longest HELLO or COMMAND.
const TEXT_BYTES: int = 4096

enum Kind { HELLO = 1, INPUT, WELCOME, ROOM, START, EVENT, STATE, REFUSED, COMMAND, RESULT, NOTICE, MOVED }
enum Event { EXPLOSION = 1, DAMAGE, PUNCH, JUMP, LAND, THROW, DIED, ROUND_START, ROUND_END,
	THING, GONE, BADGE, LINE, TARGETS, TRAIN, PICKUP, FROZEN, SHATTERED, GOAL, FELL, TAKEN_OVER }

const BUTTONS: Array[StringName] = [ControlSource.JUMP, ControlSource.PUNCH, ControlSource.GRAB, ControlSource.BOMB]
const INPUT_BYTES: int = 11
const PARTS: int = 14
const TORSO: int = SpazBody.Part.TORSO
## Body parts are sent as steps of this many metres from the torso, up to 8 m away.
const PART_STEP: float = 8.0 / 32767.0
const ROOT_HALF: float = 0.70710678
const DEAD: int = 1
const FROZEN: int = 2
const FAR: float = 1000.0


## A client's buttons now. `presses` counts how often each of BUTTONS was pressed (it wraps at 256), so a tap
## between two packets, or one in a lost packet, still arrives with the next.
class Command extends RefCounted:
	var number: int = 0
	var move: Vector2 = Vector2.ZERO
	var run: float = 0.0
	var held: int = 0
	var presses: PackedByteArray = [0, 0, 0, 0]


class Character extends RefCounted:
	var id: int = 0
	var member: int = 0
	var flags: int = 0
	## 0..1 of full health.
	var health: float = 1.0
	var dead_age: float = 0.0
	## Its shield as a share of full health, and the seconds its curse has left.
	var shield: float = 0.0
	var curse: float = 0.0
	## The character or thing this one holds, and a character by which part; 0 for none.
	var holds: int = 0
	var holds_part: int = 0
	var poses: Array[Transform3D] = []


## Something on the field that moves. What it is came once with Event.THING; `value` and `mark` mean what NetThings says
## for its kind.
class Thing extends RefCounted:
	var id: int = 0
	var value: int = 0
	var mark: bool = false
	var pose: Transform3D = Transform3D.IDENTITY


class State extends RefCounted:
	var tick: int = 0
	## The last command of the client this copy goes to, as the server used it.
	var answered: int = 0
	var phase: int = 0
	var phase_left: float = 0.0
	var time_left: float = 0.0
	var scores: Dictionary[int, int] = {}
	var characters: Dictionary[int, Character] = {}
	var things: Dictionary[int, Thing] = {}


static func pack_command(command: Command) -> PackedByteArray:
	var out: PackedByteArray = []
	out.resize(INPUT_BYTES)
	out.encode_u8(0, Kind.INPUT)
	out.encode_u16(1, command.number & 0xffff)
	var move: Vector2 = ControlSource.clean_vector(command.move)
	out.encode_s8(3, roundi(move.x * 127.0))
	out.encode_s8(4, roundi(move.y * 127.0))
	out.encode_u8(5, roundi(clampf(command.run, 0.0, 1.0) * 255.0))
	out.encode_u8(6, command.held & 0xff)
	for i: int in 4:
		out[7 + i] = command.presses[i]
	return out


## Null for anything that is not exactly a command.
static func read_command(data: PackedByteArray) -> Command:
	if data.size() != INPUT_BYTES or data[0] != Kind.INPUT:
		return null
	var out: Command = Command.new()
	out.number = data.decode_u16(1)
	out.move = ControlSource.clean_vector(Vector2(data.decode_s8(3), data.decode_s8(4)) / 127.0)
	out.run = data[5] / 255.0
	out.held = data[6] & 0x0f
	out.presses = data.slice(7, 11)
	return out


## Whether 16-bit number `a` comes after `b`, across the wrap.
static func newer(a: int, b: int) -> bool:
	var ahead: int = (a - b) & 0xffff
	return ahead > 0 and ahead < 0x8000


## A message of plain values from the server.
static func pack(kind: Kind, body: Variant) -> PackedByteArray:
	var out: PackedByteArray = [kind]
	out.append_array(var_to_bytes(body))
	return out


## The values of such a message, or null. Objects are never decoded.
static func unpack(data: PackedByteArray) -> Variant:
	return bytes_to_var(data.slice(1)) if data.size() >= 5 else null


# ---- states ------------------------------------------------------------------------------------------------

static func pack_state(state: State) -> PackedByteArray:
	var out: StreamPeerBuffer = StreamPeerBuffer.new()
	out.put_u8(Kind.STATE)
	out.put_u16(state.answered & 0xffff)
	out.put_u32(state.tick)
	out.put_u8(state.phase)
	out.put_float(state.phase_left)
	out.put_float(state.time_left)
	out.put_u8(state.scores.size())
	for team: int in state.scores:
		out.put_u8(team)
		out.put_32(clampi(state.scores[team], -2147483648, 2147483647))
	out.put_u8(state.characters.size())
	for id: int in state.characters:
		var who: Character = state.characters[id]
		out.put_u16(id)
		out.put_u8(who.member)
		out.put_u8(who.flags)
		out.put_u8(ceili(clampf(who.health, 0.0, 1.0) * 255.0))
		out.put_u8(clampi(roundi(who.dead_age * 100.0), 0, 255))
		out.put_u8(ceili(clampf(who.shield, 0.0, 1.0) * 255.0))
		out.put_u8(clampi(ceili(who.curse * 10.0), 0, 255))
		out.put_u16(who.holds)
		out.put_u8(who.holds_part)
		var centre: Vector3 = who.poses[TORSO].origin
		_put_point(out, centre)
		for part: int in PARTS:
			if part != TORSO:
				var from: Vector3 = who.poses[part].origin - centre
				for axis: int in 3:
					out.put_16(clampi(roundi(from[axis] / PART_STEP), -32767, 32767))
			_put_turn(out, who.poses[part].basis)
	out.put_u8(mini(state.things.size(), 255))
	var left: int = 255
	for id: int in state.things:
		if left == 0:
			break
		left -= 1
		var thing: Thing = state.things[id]
		out.put_u16(id)
		out.put_u16(clampi(thing.value, 0, 65535))
		out.put_u8(1 if thing.mark else 0)
		_put_point(out, thing.pose.origin)
		_put_turn(out, thing.pose.basis)
	return out.data_array


## Writes which command was answered into a packed state, so one state serves every client.
static func address(packed: PackedByteArray, answered: int) -> PackedByteArray:
	var out: PackedByteArray = packed.duplicate()
	out.encode_u16(1, answered & 0xffff)
	return out


## Null for a cut or damaged state.
static func read_state(data: PackedByteArray) -> State:
	if data.size() < 18 or data[0] != Kind.STATE:
		return null
	var from: StreamPeerBuffer = StreamPeerBuffer.new()
	from.data_array = data
	from.seek(1)
	var out: State = State.new()
	out.answered = from.get_u16()
	out.tick = from.get_u32()
	out.phase = from.get_u8()
	out.phase_left = from.get_float()
	out.time_left = from.get_float()
	var teams: int = from.get_u8()
	if from.get_available_bytes() < teams * 5 + 1:
		return null
	for i: int in teams:
		var team: int = from.get_u8()
		out.scores[team] = from.get_32()
	var people: int = from.get_u8()
	if from.get_available_bytes() < people * (23 + (PARTS - 1) * 6 + PARTS * 6) + 1:
		return null
	for i: int in people:
		var who: Character = Character.new()
		who.id = from.get_u16()
		who.member = from.get_u8()
		who.flags = from.get_u8()
		who.health = from.get_u8() / 255.0
		who.dead_age = from.get_u8() / 100.0
		who.shield = from.get_u8() / 255.0
		who.curse = from.get_u8() / 10.0
		who.holds = from.get_u16()
		who.holds_part = from.get_u8()
		var centre: Vector3 = _get_point(from)
		for part: int in PARTS:
			var at: Vector3 = centre
			if part != TORSO:
				at += Vector3(from.get_16(), from.get_16(), from.get_16()) * PART_STEP
			who.poses.append(Transform3D(_get_turn(from), at))
		out.characters[who.id] = who
	var things: int = from.get_u8()
	if from.get_available_bytes() < things * 23:
		return null
	for i: int in things:
		var thing: Thing = Thing.new()
		thing.id = from.get_u16()
		thing.value = from.get_u16()
		thing.mark = from.get_u8() != 0
		var at: Vector3 = _get_point(from)
		thing.pose = Transform3D(_get_turn(from), at)
		out.things[thing.id] = thing
	return out


static func _put_point(out: StreamPeerBuffer, at: Vector3) -> void:
	var safe: Vector3 = at.clampf(-FAR, FAR) if at.is_finite() else Vector3.ZERO
	out.put_float(safe.x)
	out.put_float(safe.y)
	out.put_float(safe.z)


static func _get_point(from: StreamPeerBuffer) -> Vector3:
	var at: Vector3 = Vector3(from.get_float(), from.get_float(), from.get_float())
	return at if at.is_finite() else Vector3.ZERO


## A turn in 6 bytes: the three smaller parts of the quaternion in 15 bits each, the largest one's place in two bits.
static func _put_turn(out: StreamPeerBuffer, basis: Basis) -> void:
	var spin: Quaternion = basis.get_rotation_quaternion() if basis.is_finite() and absf(basis.determinant()) > 0.000001 else Quaternion.IDENTITY
	var turn: Vector4 = Vector4(spin.x, spin.y, spin.z, spin.w)
	var largest: int = 0
	for i: int in range(1, 4):
		if absf(turn[i]) > absf(turn[largest]):
			largest = i
	var way: float = -1.0 if turn[largest] < 0.0 else 1.0
	var slot: int = 0
	for i: int in 4:
		if i == largest:
			continue
		var value: int = clampi(roundi((turn[i] * way / ROOT_HALF * 0.5 + 0.5) * 32767.0), 0, 32767)
		out.put_u16(value | (((largest >> slot) & 1) << 15 if slot < 2 else 0))
		slot += 1


static func _get_turn(from: StreamPeerBuffer) -> Basis:
	var words: Array[int] = [from.get_u16(), from.get_u16(), from.get_u16()]
	var largest: int = (words[0] >> 15) | ((words[1] >> 15) << 1)
	var turn: Vector4 = Vector4.ZERO
	var sum: float = 0.0
	var slot: int = 0
	for i: int in 4:
		if i == largest:
			continue
		var value: float = ((words[slot] & 0x7fff) / 32767.0 * 2.0 - 1.0) * ROOT_HALF
		turn[i] = value
		sum += value * value
		slot += 1
	turn[largest] = sqrt(maxf(0.0, 1.0 - sum))
	return Basis(Quaternion(turn.x, turn.y, turn.z, turn.w).normalized())


## `--name=value` after `--` on the command line.
static func argument(name: String, fallback: String = "") -> String:
	for item: String in OS.get_cmdline_user_args():
		if item == "--" + name:
			return "true"
		if item.begins_with("--%s=" % name):
			return item.trim_prefix("--%s=" % name)
	return fallback


## What clients say in words (HELLO, COMMAND): JSON, escaped to plain letters. Unlike packed values, rubbish in it is
## simply not read.
static func pack_text(kind: Kind, body: Dictionary) -> PackedByteArray:
	var out: PackedByteArray = [kind]
	out.append_array(JSON.stringify(body).uri_encode().to_ascii_buffer())
	return out


## Empty for anything else.
static func read_text(data: PackedByteArray) -> Dictionary:
	if data.size() < 3 or data.size() > TEXT_BYTES:
		return {}
	for i: int in range(1, data.size()):
		if data[i] < 33 or data[i] > 126:
			return {}
	var json: JSON = JSON.new()
	return json.data if json.parse(data.slice(1).get_string_from_ascii().uri_decode()) == OK and json.data is Dictionary else {}


static func clean_name(value: Variant) -> String:
	var out: String = ""
	for letter: String in str(value).strip_edges():
		if letter.unicode_at(0) >= 32:
			out += letter
	return out.left(NAME_LENGTH)
