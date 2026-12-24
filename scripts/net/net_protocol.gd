class_name NetProtocol
extends RefCounted
## What travels between the match server and the players (T-905). The server alone runs physics and rules; a client
## sends buttons and gets poses back. Nothing a client sends can carry a position, a hit or a score.
##   client -> server: HELLO (once), COMMAND (a change of the room), INPUT (60 a second)
##   server -> client: WELCOME, ROOM, NOTICE, START, EVENT, RESULT, REFUSED, MOVED (reliable), STATE (60 a second, a lost one is not sent again)
## A server with several rooms (NetLobby) answers HELLO with MOVED: the room is at another port of the same machine.
## Numbers are packed small, bit by bit: a character with its 14 body parts is about 130 bytes, so that a state with
## eight of them fits into one packet of the network (PACKET_BYTES). A larger one is split, and lost if any part is.

const VERSION: int = 6
const PORT: int = 43310
const MAX_CLIENTS: int = 8
## Physics steps between two states (120 steps a second).
const STATE_EVERY: int = 2
const INPUT_EVERY: int = 2
const NAME_LENGTH: int = 16
## Silence after which the other side counts as gone, in ms (ENet would wait up to 30 s); long enough to load an arena.
## A phone that changes from Wi-Fi to mobile, or a short hole in the line, must not end the match (PO 2026-12-24).
const GONE_FROM: int = 20000
const GONE_AT_LAST: int = 30000
## Between the programs of one server, where silence means that the other one is dead.
const NEAR_GONE_FROM: int = 5000
const NEAR_GONE_AT_LAST: int = 12000
## What fits into one packet on the way (ENet's 1392 less its own headers).
const PACKET_BYTES: int = 1360
## Longest HELLO or COMMAND.
const TEXT_BYTES: int = 4096

enum Kind { HELLO = 1, INPUT, WELCOME, ROOM, START, EVENT, STATE, REFUSED, COMMAND, RESULT, NOTICE, MOVED }
enum Event { EXPLOSION = 1, DAMAGE, PUNCH, JUMP, LAND, THROW, DIED, ROUND_START, ROUND_END,
	THING, GONE, BADGE, LINE, TARGETS, TRAIN, PICKUP, FROZEN, SHATTERED, GOAL, FELL, TAKEN_OVER }

const BUTTONS: Array[StringName] = [ControlSource.JUMP, ControlSource.PUNCH, ControlSource.GRAB, ControlSource.BOMB]
const INPUT_BYTES: int = 11
const PARTS: int = 14
const TORSO: int = SpazBody.Part.TORSO
## Places are sent in steps of a millimetre: body parts from the torso, up to NEAR or WIDE steps away.
const STEP: float = 0.001
const NEAR_BITS: int = 11
const NEAR: int = 1023
const WIDE_BITS: int = 14
const WIDE: int = 8191
const POINT_BITS: int = 21
const POINT_HALF: int = 1048575
const TURN_BITS: int = 11
const TURN_HALF: int = 1023
const ROOT_HALF: float = 0.70710678
const DEAD: int = 1
const FROZEN: int = 2
const GLOVES: int = 4
const GLOVES_ENDING: int = 8
## Knocked out, and feet on the ground: what a press of a button can do now.
const OUT: int = 16
const FOOTING: int = 32
## Wears the speed power-up.
const FAST: int = 64
const FAR: float = 1000.0


## Numbers of any width up to 42 bits, one after the other.
class Bits extends RefCounted:
	var data: PackedByteArray = []
	## Read past the end: what came out is worthless.
	var cut: bool = false
	var _held: int = 0
	var _count: int = 0
	var _at: int = 0

	func put(value: int, bits: int) -> void:
		_held |= value << _count
		_count += bits
		while _count >= 8:
			data.append(_held & 0xff)
			_held >>= 8
			_count -= 8

	func done() -> PackedByteArray:
		if _count > 0:
			data.append(_held & 0xff)
			_held = 0
			_count = 0
		return data

	func take(bits: int) -> int:
		while _count < bits:
			if _at >= data.size():
				cut = true
				return 0
			_held |= data[_at] << _count
			_at += 1
			_count += 8
		var value: int = _held & ((1 << bits) - 1)
		_held >>= bits
		_count -= bits
		return value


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
	## What that client could pull out now (hand_of).
	var hand: int = 0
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


## The hand a standing player punches with, so their own screen can swing it before the server answers: left (-1) and
## right (1) in turn. A turning body picks its own (SpazBody.punch).
static func punch_hand(presses: PackedByteArray) -> int:
	return 1 if presses[BUTTONS.find(ControlSource.PUNCH)] % 2 == 0 else -1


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
	var out: Bits = Bits.new()
	out.put(Kind.STATE, 8)
	out.put(state.answered & 0xffff, 16)
	out.put(state.hand & 0xff, 8)
	out.put(state.tick & 0xffffffff, 32)
	out.put(state.phase, 4)
	out.put(clampi(ceili(state.phase_left * 100.0), 0, 0xffff), 16)
	out.put(clampi(ceili(state.time_left * 100.0), 0, 0xfffff), 20)
	out.put(state.scores.size(), 8)
	for team: int in state.scores:
		out.put(team, 8)
		out.put(clampi(state.scores[team], -2147483648, 2147483647) & 0xffffffff, 32)
	out.put(state.characters.size(), 8)
	for id: int in state.characters:
		var who: Character = state.characters[id]
		out.put(id, 16)
		out.put(who.member, 8)
		out.put(who.flags, 8)
		out.put(ceili(clampf(who.health, 0.0, 1.0) * 255.0), 8)
		var rare: bool = who.dead_age > 0.0 or who.shield > 0.0 or who.curse > 0.0 or who.holds != 0
		out.put(int(rare), 1)
		if rare:
			out.put(clampi(roundi(who.dead_age * 100.0), 0, 255), 8)
			out.put(ceili(clampf(who.shield, 0.0, 1.0) * 255.0), 8)
			out.put(clampi(ceili(who.curse * 10.0), 0, 255), 8)
			out.put(who.holds, 16)
			out.put(who.holds_part, 4)
		var centre: Vector3 = _put_point(out, who.poses[TORSO].origin)
		var steps: Array[Vector3i] = []
		var far: int = 0
		for part: int in PARTS:
			if part == TORSO:
				continue
			var from: Vector3 = (who.poses[part].origin - centre) / STEP
			var step: Vector3i = Vector3i(from.clampf(-WIDE, WIDE).round()) if from.is_finite() else Vector3i.ZERO
			steps.append(step)
			far = maxi(far, maxi(absi(step.x), maxi(absi(step.y), absi(step.z))))
		# A body in one piece fits into a metre around its torso; one blown apart does not.
		var half: int = NEAR if far <= NEAR else WIDE
		var bits: int = NEAR_BITS if far <= NEAR else WIDE_BITS
		out.put(int(far > NEAR), 1)
		for step: Vector3i in steps:
			out.put((step.x + half) | (step.y + half) << bits | (step.z + half) << (2 * bits), 3 * bits)
		for part: int in PARTS:
			_put_turn(out, who.poses[part].basis)
	out.put(mini(state.things.size(), 255), 8)
	var left: int = 255
	for id: int in state.things:
		if left == 0:
			break
		left -= 1
		var thing: Thing = state.things[id]
		out.put(id, 16)
		out.put(clampi(thing.value, 0, 65535), 16)
		out.put(int(thing.mark), 1)
		_put_point(out, thing.pose.origin)
		_put_turn(out, thing.pose.basis)
	return out.done()


## How many more bombs a player may pull out (up to 7) and which kind comes next (NetThings.BOMBS).
static func hand_of(left: int, look: int) -> int:
	return clampi(left, 0, 7) | clampi(look, 0, 7) << 3


## Writes which command was answered and the player's hand into a packed state, so one state serves every client.
static func address(packed: PackedByteArray, answered: int, hand: int = 0) -> PackedByteArray:
	var out: PackedByteArray = packed.duplicate()
	out.encode_u16(1, answered & 0xffff)
	out.encode_u8(3, hand & 0xff)
	return out


## Null for a cut or damaged state.
static func read_state(data: PackedByteArray) -> State:
	if data.is_empty() or data[0] != Kind.STATE:
		return null
	var from: Bits = Bits.new()
	from.data = data
	from.take(8)
	var out: State = State.new()
	out.answered = from.take(16)
	out.hand = from.take(8)
	out.tick = from.take(32)
	out.phase = from.take(4)
	out.phase_left = from.take(16) / 100.0
	out.time_left = from.take(20) / 100.0
	for i: int in from.take(8):
		var team: int = from.take(8)
		var score: int = from.take(32)
		if from.cut:
			return null
		out.scores[team] = score - 0x100000000 if score > 0x7fffffff else score
	for i: int in from.take(8):
		var who: Character = Character.new()
		who.id = from.take(16)
		who.member = from.take(8)
		who.flags = from.take(8)
		who.health = from.take(8) / 255.0
		if from.take(1) == 1:
			who.dead_age = from.take(8) / 100.0
			who.shield = from.take(8) / 255.0
			who.curse = from.take(8) / 10.0
			who.holds = from.take(16)
			who.holds_part = from.take(4)
		var centre: Vector3 = _get_point(from)
		var wide: bool = from.take(1) == 1
		var half: int = WIDE if wide else NEAR
		var bits: int = WIDE_BITS if wide else NEAR_BITS
		var mask: int = (1 << bits) - 1
		var places: PackedVector3Array = []
		for part: int in PARTS:
			if part == TORSO:
				places.append(centre)
				continue
			var step: int = from.take(3 * bits)
			places.append(centre + Vector3((step & mask) - half, (step >> bits & mask) - half, (step >> (2 * bits)) - half) * STEP)
		for part: int in PARTS:
			who.poses.append(Transform3D(_get_turn(from), places[part]))
		if from.cut:
			return null
		out.characters[who.id] = who
	for i: int in from.take(8):
		var thing: Thing = Thing.new()
		thing.id = from.take(16)
		thing.value = from.take(16)
		thing.mark = from.take(1) == 1
		var at: Vector3 = _get_point(from)
		thing.pose = Transform3D(_get_turn(from), at)
		if from.cut:
			return null
		out.things[thing.id] = thing
	return null if from.cut else out


## A place in millimetres, up to FAR metres from the middle of the world. Returns it as the other side will read it.
static func _put_point(out: Bits, at: Vector3) -> Vector3:
	var safe: Vector3 = (at.clampf(-FAR, FAR) / STEP).round() if at.is_finite() else Vector3.ZERO
	for axis: int in 3:
		out.put(int(safe[axis]) + POINT_HALF, POINT_BITS)
	return safe * STEP


static func _get_point(from: Bits) -> Vector3:
	var x: int = from.take(POINT_BITS) - POINT_HALF
	var y: int = from.take(POINT_BITS) - POINT_HALF
	return Vector3(x, y, from.take(POINT_BITS) - POINT_HALF) * STEP


## A turn in 35 bits: the three smaller parts of the quaternion in 11 bits each, the largest one's place in two.
static func _put_turn(out: Bits, basis: Basis) -> void:
	var spin: Quaternion = basis.get_rotation_quaternion() if basis.is_finite() and absf(basis.determinant()) > 0.000001 else Quaternion.IDENTITY
	var turn: Vector4 = Vector4(spin.x, spin.y, spin.z, spin.w)
	var largest: int = 0
	for i: int in range(1, 4):
		if absf(turn[i]) > absf(turn[largest]):
			largest = i
	var way: float = -1.0 if turn[largest] < 0.0 else 1.0
	var word: int = largest
	var at: int = 2
	for i: int in 4:
		if i != largest:
			word |= (clampi(roundi(turn[i] * way / ROOT_HALF * TURN_HALF), -TURN_HALF, TURN_HALF) + TURN_HALF) << at
			at += TURN_BITS
	out.put(word, at)


static func _get_turn(from: Bits) -> Basis:
	var word: int = from.take(2 + 3 * TURN_BITS)
	var largest: int = word & 3
	var turn: Vector4 = Vector4.ZERO
	var sum: float = 0.0
	var at: int = 2
	for i: int in 4:
		if i == largest:
			continue
		var value: float = ((word >> at & (1 << TURN_BITS) - 1) - TURN_HALF) / float(TURN_HALF) * ROOT_HALF
		turn[i] = value
		sum += value * value
		at += TURN_BITS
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
