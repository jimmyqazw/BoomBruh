class_name NetProtocol
extends RefCounted
## What travels between the match server and the players (T-905). The server alone runs physics and rules; a client
## sends buttons and gets poses back. Nothing a client sends can carry a position, a hit or a score.
##   both ways: ALIVE (once a second)
##   client -> server, from players who share how it went: TRACE (NetTrace, reliable, beside the rest)
## After a hole in the line NetLink dials anew: HELLO with the key from WELCOME gives the player the place back, and
## the reliable messages missed meanwhile.
##   client -> server: HELLO (once a line), COMMAND (a change of the room), INPUT (60 a second)
##   server -> client: WELCOME, ROOM, NOTICE, START, EVENT, RESULT, REFUSED, MOVED (reliable), STATE (40 a second, a lost one is not sent again)
## A server with several rooms (NetLobby) answers HELLO with MOVED: the room is at another port of the same machine.
## Numbers are packed small, bit by bit (T-736). Of a character's 14 body parts only the trunk's place is told, and how
## each one is turned: the joints say where the others are, and a part that is elsewhere brings the difference along.
## So a character is about 65 bytes, and a state with eight of them fits into one packet of the network (PACKET_BYTES).
## A larger one is split, and lost if any part is. Characters far from the player come in every other state only.

const VERSION: int = 9
const PORT: int = 43310
const MAX_CLIENTS: int = 8
## Physics steps between two states (120 steps a second).
const STATE_EVERY: int = 3
const INPUT_EVERY: int = 2
const NAME_LENGTH: int = 16
## Silence after which the other side counts as gone, in ms (ENet would wait up to 30 s); long enough to load an arena.
## A hole in the line must not end the match: the player has a minute to come back (PO 2026-12-24).
const GONE_AT_LAST: int = 60000
## ENet itself gives up later than that: the programs decide.
const GONE_LINE: int = 90000
## Both sides say once a second that they are there, so silence means a hole in the line.
const ALIVE_SECONDS: float = 1.0
## Between the programs of one server, where silence means that the other one is dead.
const NEAR_GONE_FROM: int = 5000
const NEAR_GONE_AT_LAST: int = 12000
## What fits into one packet on the way (ENet's 1392 less its own headers).
const PACKET_BYTES: int = 1360
## Longest HELLO or COMMAND.
const TEXT_BYTES: int = 4096
## Longest TRACE.
const TRACE_BYTES: int = 4096

enum Kind { HELLO = 1, INPUT, WELCOME, ROOM, START, EVENT, STATE, REFUSED, COMMAND, RESULT, NOTICE, MOVED, ALIVE, TRACE }
enum Event { EXPLOSION = 1, DAMAGE, PUNCH, JUMP, LAND, THROW, DIED, ROUND_START, ROUND_END,
	THING, GONE, BADGE, LINE, TARGETS, TRAIN, PICKUP, FROZEN, SHATTERED, GOAL, FELL, TAKEN_OVER }

const BUTTONS: Array[StringName] = [ControlSource.JUMP, ControlSource.PUNCH, ControlSource.GRAB, ControlSource.BOMB]
## A command: its head and up to MOMENTS changes (T-739).
const INPUT_HEAD: int = 9
const INPUT_MOMENT: int = 9
const MOMENTS: int = 5
const PARTS: int = 14
const TORSO: int = SpazBody.Part.TORSO
## Places are sent in steps of two millimetres.
const STEP: float = 0.002
const POINT_BITS: int = 18
const POINT_HALF: int = 131071
## A part this close (m) to where its joint has it is not mentioned; one a little off is told in steps of NEAR_STEP,
## one blown away in STEP.
const JOINT_GIVE: float = 0.012
const NEAR_STEP: float = 0.004
const NEAR_BITS: int = 7
const NEAR: int = 63
const WIDE_BITS: int = 13
const WIDE: int = 4095
const TURN_BITS: int = 9
const TURN_HALF: int = 255
## The ball under a character is not drawn, and round: its turn is not told.
const BALL: int = SpazBody.Part.ROLLER
## Characters farther from the player than this (m) come in every other state. The player's machine shows those beyond
## FAR_SHOWN that much later, so it always has the two states around the moment it draws.
const FAR_SENT: float = 9.0
const FAR_SHOWN: float = 7.0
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
const FAR: float = 262.0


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

	## On to the next whole byte.
	func skip_rest() -> void:
		_held = 0
		_count = 0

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
## How the stick and buttons were from some step on (T-739): `age` steps before the command's own.
class Moment extends RefCounted:
	var age: int = 0
	var move: Vector2 = Vector2.ZERO
	var run: float = 0.0
	var held: int = 0
	var presses: PackedByteArray = [0, 0, 0, 0]

	func copy() -> Moment:
		var out: Moment = Moment.new()
		out.age = age
		out.move = move
		out.run = run
		out.held = held
		out.presses = presses.duplicate()
		return out

	func same(other: Moment) -> bool:
		return other != null and move.is_equal_approx(other.move) and is_equal_approx(run, other.run) and held == other.held and presses == other.presses


## `move`, `run`, `held` and `presses` are the newest of the last changes, `moments`, that come again with every command
## so that a lost one takes nothing with it.
class Command extends RefCounted:
	var number: int = 0
	## The physics step of the player's machine.
	var step: int = 0
	var moments: Array[Moment] = []
	var move: Vector2 = Vector2.ZERO
	var run: float = 0.0
	var held: int = 0
	var presses: PackedByteArray = [0, 0, 0, 0]
	## The step (its low 16 bits) of the newest state that had come, -1 for none, and how many steps before that the
	## player saw the others: -1 while the own character is not ahead of them (T-736).
	var newest: int = -1
	var behind: int = -1

	func all_moments() -> Array[Moment]:
		if not moments.is_empty():
			return moments
		var only: Moment = Moment.new()
		only.move = move
		only.run = run
		only.held = held
		only.presses = presses
		return [only]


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
	## The step (its low 16 bits) of the client this copy goes to whose buttons the server used last; 0 for none.
	var answered: int = 0
	## How much of what that client sends never came, in 255ths.
	var lost: int = 0
	## What that client could pull out now (hand_of).
	var hand: int = 0
	var phase: int = 0
	var phase_left: float = 0.0
	var time_left: float = 0.0
	var scores: Dictionary[int, int] = {}
	var characters: Dictionary[int, Character] = {}
	var things: Dictionary[int, Thing] = {}
	## Characters that are there but left out of this one.
	var skipped: PackedInt32Array = []


static func pack_command(command: Command) -> PackedByteArray:
	var moments: Array[Moment] = command.all_moments()
	var out: PackedByteArray = []
	out.resize(INPUT_HEAD + INPUT_MOMENT * moments.size())
	out.encode_u8(0, Kind.INPUT)
	out.encode_u16(1, command.number & 0xffff)
	out.encode_u16(3, command.step & 0xffff)
	out.encode_u16(5, maxi(command.newest, 0) & 0xffff)
	out.encode_u8(7, moments.size() | (0x80 if command.newest >= 0 else 0))
	out[8] = clampi(command.behind + 1, 0, 255)
	var at: int = INPUT_HEAD
	for moment: Moment in moments:
		var move: Vector2 = ControlSource.clean_vector(moment.move)
		out[at] = clampi(moment.age, 0, 255)
		out.encode_s8(at + 1, roundi(move.x * 127.0))
		out.encode_s8(at + 2, roundi(move.y * 127.0))
		out[at + 3] = roundi(clampf(moment.run, 0.0, 1.0) * 255.0)
		out[at + 4] = moment.held & 0x0f
		for i: int in 4:
			out[at + 5 + i] = moment.presses[i]
		at += INPUT_MOMENT
	return out


## The hand a standing player punches with, so their own screen can swing it before the server answers: left (-1) and
## right (1) in turn. A turning body picks its own (SpazBody.punch).
static func punch_hand(presses: PackedByteArray) -> int:
	return 1 if presses[BUTTONS.find(ControlSource.PUNCH)] % 2 == 0 else -1


## Null for anything that is not exactly a command.
static func read_command(data: PackedByteArray) -> Command:
	if data.size() < INPUT_HEAD + INPUT_MOMENT or data[0] != Kind.INPUT:
		return null
	var many: int = data[7] & 0x7f
	if many < 1 or many > MOMENTS or data.size() != INPUT_HEAD + INPUT_MOMENT * many:
		return null
	var out: Command = Command.new()
	out.number = data.decode_u16(1)
	out.step = data.decode_u16(3)
	out.newest = data.decode_u16(5) if data[7] & 0x80 != 0 else -1
	out.behind = data[8] - 1
	for i: int in many:
		var at: int = INPUT_HEAD + INPUT_MOMENT * i
		var moment: Moment = Moment.new()
		moment.age = data[at]
		moment.move = ControlSource.clean_vector(Vector2(data.decode_s8(at + 1), data.decode_s8(at + 2)) / 127.0)
		moment.run = data[at + 3] / 255.0
		moment.held = data[at + 4] & 0x0f
		moment.presses = data.slice(at + 5, at + 9)
		out.moments.append(moment)
	var now: Moment = out.moments[-1]
	out.move = now.move
	out.run = now.run
	out.held = now.held
	out.presses = now.presses.duplicate()
	return out


## How far 16-bit number `a` is after `b` (which may be larger than 16 bits), below 0 when before.
static func apart(a: int, b: int) -> int:
	return ((a - b + 0x8000) & 0xffff) - 0x8000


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
	var bodies: Array[PackedByteArray] = []
	for who: Character in state.characters.values():
		bodies.append(pack_character(who))
	return join_state(pack_head(state), bodies, state.skipped, pack_things(state))


## A state from its parts, so each is packed once and every player gets the characters that are due for them.
static func join_state(head: PackedByteArray, bodies: Array[PackedByteArray], skipped: PackedInt32Array, things: PackedByteArray) -> PackedByteArray:
	var out: PackedByteArray = head.duplicate()
	out.append(mini(bodies.size(), 255))
	for body: PackedByteArray in bodies:
		out.append_array(body)
	out.append(mini(skipped.size(), 255))
	for id: int in skipped:
		out.append(id & 0xff)
		out.append(id >> 8 & 0xff)
	out.append_array(things)
	return out


static func pack_head(state: State) -> PackedByteArray:
	var out: Bits = Bits.new()
	out.put(Kind.STATE, 8)
	out.put(state.answered & 0xffff, 16)
	out.put(state.hand & 0xff, 8)
	out.put(state.lost & 0xff, 8)
	out.put(state.tick & 0xffffffff, 32)
	out.put(state.phase, 4)
	out.put(clampi(ceili(state.phase_left * 100.0), 0, 0xffff), 16)
	out.put(clampi(ceili(state.time_left * 100.0), 0, 0xfffff), 20)
	out.put(state.scores.size(), 8)
	for team: int in state.scores:
		out.put(team, 8)
		out.put(clampi(state.scores[team], -2147483648, 2147483647) & 0xffffffff, 32)
	return out.done()


static func pack_character(who: Character) -> PackedByteArray:
	var out: Bits = Bits.new()
	out.put(who.id, 16)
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
	# Every place is reckoned from what the other side will have read, so small errors do not add up along a limb.
	var read: Array[Transform3D] = []
	read.resize(PARTS)
	var centre: Vector3 = _put_point(out, who.poses[TORSO].origin)
	read[TORSO] = Transform3D(_put_turn(out, who.poses[TORSO].basis), centre)
	for link: Array in _joints():
		var part: int = link[1]
		var turn: Basis = _put_turn(out, who.poses[part].basis) if part != BALL else Basis.IDENTITY
		var at: Vector3 = read[link[0]] * (link[2] as Vector3) - turn * (link[3] as Vector3)
		var off: Vector3 = who.poses[part].origin - at if who.poses[part].origin.is_finite() else Vector3.ZERO
		var most: float = maxf(absf(off.x), maxf(absf(off.y), absf(off.z)))
		if most <= JOINT_GIVE:
			out.put(0, 1)
		elif most <= NEAR * NEAR_STEP:
			out.put(1, 2)
			at += _put_offset(out, off, NEAR_STEP, NEAR, NEAR_BITS)
		else:
			out.put(3, 2)
			at += _put_offset(out, off, STEP, WIDE, WIDE_BITS)
		read[part] = Transform3D(turn, at)
	return out.done()


static func pack_things(state: State) -> PackedByteArray:
	var out: Bits = Bits.new()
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


static var _joint_table: Array[Array] = []


## [the part it hangs on, part, the joint seen from the first, seen from the second], from the trunk outwards.
static func _joints() -> Array[Array]:
	if _joint_table.is_empty():
		for link: Array in SpazBody._links():
			if int(link[2]) == TORSO:   # head and pelvis are joined the other way round
				_joint_table.append([TORSO, link[1], link[5], link[4]])
			else:
				_joint_table.append([link[1], link[2], link[4], link[5]])
	return _joint_table


## Whether the player whose own character is `own` (null: none, or it is dead) gets `who` in the `number`th state.
static func is_due(who: Character, own: Character, number: int) -> bool:
	if own == null or own.flags & DEAD != 0 or who == own or who.holds == own.id or own.holds == who.id:
		return true
	return (number + who.id) % 2 == 0 or who.poses[TORSO].origin.distance_to(own.poses[TORSO].origin) < FAR_SENT


## How many more bombs a player may pull out (up to 7) and which kind comes next (NetThings.BOMBS).
static func hand_of(left: int, look: int) -> int:
	return clampi(left, 0, 7) | clampi(look, 0, 7) << 3


## Writes which step of the player was reached, the hand and how much of what the player sends is lost into a packed state, so one state serves every client.
static func address(packed: PackedByteArray, answered: int, hand: int = 0, lost: float = 0.0) -> PackedByteArray:
	var out: PackedByteArray = packed.duplicate()
	out.encode_u16(1, answered & 0xffff)
	out.encode_u8(3, hand & 0xff)
	out.encode_u8(4, roundi(clampf(lost, 0.0, 1.0) * 255.0))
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
	out.lost = from.take(8)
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
	from.skip_rest()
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
		who.poses.resize(PARTS)
		var centre: Vector3 = _get_point(from)
		who.poses[TORSO] = Transform3D(_get_turn(from), centre)
		for link: Array in _joints():
			var part: int = link[1]
			var turn: Basis = _get_turn(from) if part != BALL else Basis.IDENTITY
			var at: Vector3 = who.poses[link[0]] * (link[2] as Vector3) - turn * (link[3] as Vector3)
			if from.take(1) == 1:
				at += _get_offset(from, STEP, WIDE, WIDE_BITS) if from.take(1) == 1 else _get_offset(from, NEAR_STEP, NEAR, NEAR_BITS)
			who.poses[part] = Transform3D(turn, at)
		from.skip_rest()
		if from.cut:
			return null
		out.characters[who.id] = who
	for i: int in from.take(8):
		out.skipped.append(from.take(16))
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


static func _put_offset(out: Bits, off: Vector3, step: float, half: int, bits: int) -> Vector3:
	var steps: Vector3i = Vector3i((off / step).clampf(-half, half).round())
	out.put((steps.x + half) | (steps.y + half) << bits | (steps.z + half) << (2 * bits), 3 * bits)
	return Vector3(steps) * step


static func _get_offset(from: Bits, step: float, half: int, bits: int) -> Vector3:
	var word: int = from.take(3 * bits)
	var mask: int = (1 << bits) - 1
	return Vector3((word & mask) - half, (word >> bits & mask) - half, (word >> (2 * bits)) - half) * step


## A place in steps of STEP, up to FAR metres from the middle of the world. Returns it as the other side will read it.
static func _put_point(out: Bits, at: Vector3) -> Vector3:
	var safe: Vector3 = (at.clampf(-FAR, FAR) / STEP).round() if at.is_finite() else Vector3.ZERO
	for axis: int in 3:
		out.put(int(safe[axis]) + POINT_HALF, POINT_BITS)
	return safe * STEP


static func _get_point(from: Bits) -> Vector3:
	var x: int = from.take(POINT_BITS) - POINT_HALF
	var y: int = from.take(POINT_BITS) - POINT_HALF
	return Vector3(x, y, from.take(POINT_BITS) - POINT_HALF) * STEP


## A turn in 29 bits: the three smaller parts of the quaternion in 9 bits each, the largest one's place in two (within
## half a degree). Returns it as the other side will read it.
static func _put_turn(out: Bits, basis: Basis) -> Basis:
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
	return _turn_of(word)


static func _get_turn(from: Bits) -> Basis:
	return _turn_of(from.take(2 + 3 * TURN_BITS))


static func _turn_of(word: int) -> Basis:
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
