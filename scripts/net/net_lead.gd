class_name NetLead
extends Node3D
## Lets the own character answer the stick at once (T-730). A NetGhost walks here while the command is still on its way.
## Every state says where the server had the character after a certain command; the ghost was somewhere then too, and
## the difference is taken off it little by little. When something else moves the character (a hit, a blast, being
## carried, knocked out, frozen), the delayed pictures of the server are shown until it stands on its own again.
## Nothing of this goes to the server, so it changes nobody's chances.

const SWITCH_OUT: float = 0.12
const SWITCH_IN: float = 0.25
## States in a row (60 a second) in which the character stands on its own before the ghost leads again.
const CALM_STATES: int = 9
## Farther apart than this, or this much faster or slower: somebody else moved it.
const LOST_METRES: float = 0.9
const LOST_SPEED: float = 4.0
## Smaller differences are left alone.
const CLOSE: float = 0.02
const HISTORY: int = 180
const GAPS: int = 45
const ARMS: Array[int] = SpazVisual.ARMS

## 0 the server's picture, 1 the ghost.
var weight: float = 0.0
var ghost: NetGhost
## For the tests: the differences found, in metres, and how often the server's picture had to take over.
var errors: PackedFloat32Array = []
var losses: int = 0
var _puppet: NetPuppet
var _leads: bool = false
var _calm: int = 0
## Physics steps on this machine; what was sent when, and where the ghost was after each step.
var _step: int = 0
var _sent: Dictionary[int, int] = {}
var _places: Dictionary[int, Vector3] = {}
var _speeds: Dictionary[int, Vector3] = {}
## Server ticks less local steps for the same command, of the last ones; the smallest is the one that waited least.
## Only the last, because a machine that stalls leaves steps out for good.
var _gaps: PackedInt32Array = []
var _between: int = 0
## States in a row that could not be compared.
var _blind: int = 0
var _before: Array[Transform3D] = []
var _last: NetProtocol.State
var _blockers: Dictionary[int, RigidBody3D] = {}
## The own bombs shown ahead of the server, and the numbers of all that were thrown that way.
var tosses: Array[NetToss] = []
var tossed_ids: Dictionary[int, bool] = {}
## How far the ghost's picture has to be moved to where the character is drawn.
var _drawn_off: Transform3D = Transform3D.IDENTITY


func leads() -> bool:
	return _leads and is_instance_valid(ghost)


## At the start of every physics step: the bodies now stand where the last one left them.
func step(puppet: NetPuppet, source: ControlSource, idle: bool) -> void:
	_step += 1
	if puppet != _puppet or puppet == null:
		_drop()
		_puppet = puppet
	if puppet == null:
		return
	if not is_instance_valid(ghost):
		return
	for toss: NetToss in tosses:
		toss.step()
	ghost.legs.control = source
	ghost.legs.idle = idle
	ghost.knockout_left = 0.0
	_before.clear()
	for index: int in NetProtocol.PARTS:
		_before.append(ghost.part_now(index))
	_places[_step - 1] = _before[NetProtocol.TORSO].origin
	_speeds[_step - 1] = ghost.velocity
	_places.erase(_step - HISTORY)
	_speeds.erase(_step - HISTORY)
	if not _before[NetProtocol.TORSO].is_finite():
		_drop()


## A command leaves now. `inside` a physics step it counts for that step, else for the next.
func sent(number: int, inside: bool) -> void:
	_sent[number] = _step if inside else _step + 1
	_sent.erase((number - 256) & 0xffff)


## The newest state from the server, `id` being the own character.
func take(state: NetProtocol.State, id: int, source: ControlSource) -> void:
	var who: NetProtocol.Character = state.characters.get(id)
	if who == null or not is_instance_valid(_puppet):
		_last = null
		return
	if _sent.has(state.answered):
		_gaps.append(state.tick - _sent[state.answered])
		if _gaps.size() > GAPS:
			_gaps.remove_at(0)
		_between = Array(_gaps).min()
	var before: NetProtocol.Character = _last.characters.get(id) if _last != null else null
	var seconds: float = (state.tick - _last.tick) / 120.0 if _last != null else 0.0
	_last = state
	if before == null or seconds <= 0.0 or _gaps.is_empty():
		return
	var speed: Vector3 = (who.poses[NetProtocol.TORSO].origin - before.poses[NetProtocol.TORSO].origin) / seconds
	if not _on_its_own(state, id, who):
		lose()
		return
	if not leads():
		_calm = _calm + 1 if who.flags & NetProtocol.FOOTING != 0 else 0
		if _calm >= CALM_STATES:
			_start(who, before, seconds, state.tick, source)
		return
	var then: int = state.tick - _between
	if not _places.has(then):
		_blind += 1
		if _blind > GAPS:
			lose()
		return
	_blind = 0
	var off: Vector3 = who.poses[NetProtocol.TORSO].origin - _places[then]
	errors.append(off.length())
	if off.length() > LOST_METRES or (speed - _speeds[then]).length() > LOST_SPEED:
		losses += 1
		lose()
		return
	var flat: Vector3 = Vector3(off.x, 0.0, off.z)
	var by: Vector3 = flat * clampf(0.04 + flat.length() * 0.35, 0.0, 0.25) if flat.length() > CLOSE else Vector3.ZERO
	# Steps and the moment of a jump differ a little; only a real difference in height counts.
	if absf(off.y) > 0.15:
		by.y = off.y * 0.14
	if by != Vector3.ZERO:
		_shift(by)


## Moved by nobody else, and with its hands free or on something light.
func _on_its_own(state: NetProtocol.State, id: int, who: NetProtocol.Character) -> bool:
	if who.flags & (NetProtocol.DEAD | NetProtocol.FROZEN | NetProtocol.OUT) != 0 or state.characters.has(who.holds):
		return false
	for other: NetProtocol.Character in state.characters.values():
		if other.holds == id:
			return false
	return true


## From here on the server's picture.
func lose() -> void:
	_leads = false
	_calm = 0
	_blind = 0


## The ghost starts from the newest state, as far ahead as that is old.
func _start(who: NetProtocol.Character, before: NetProtocol.Character, seconds: float, tick: int, source: ControlSource) -> void:
	if not is_instance_valid(ghost):
		ghost = NetGhost.create(source, _puppet)
		ghost.position = who.poses[NetProtocol.TORSO].origin
		add_child(ghost)
	var speeds: PackedVector3Array = []
	for index: int in NetProtocol.PARTS:
		speeds.append((who.poses[index].origin - before.poses[index].origin) / seconds)
	# What the server says is in the hands comes back with hold_known().
	ghost.hands.drop()
	for toss: NetToss in tosses.duplicate():
		if not toss.tossed:
			_forget(toss)
	ghost.take_over(who.poses, speeds)
	var late: float = clampf((_step - (tick - _between)) / 120.0, 0.0, 0.3)
	var on: Vector3 = Vector3(speeds[NetProtocol.TORSO].x, 0.0, speeds[NetProtocol.TORSO].z) * late
	_places.clear()
	_speeds.clear()
	if on.length() > CLOSE and not _wall_ahead(who.poses[NetProtocol.TORSO].origin, on):
		ghost.shift(on)
	_before.clear()
	_leads = true


func _wall_ahead(from: Vector3, way: Vector3) -> bool:
	return not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + way + way.normalized() * 0.3, 1)).is_empty()


func _shift(by: Vector3) -> void:
	ghost.shift(by)
	for key: int in _places:
		_places[key] += by
	var held: NetToss = in_hands()
	if held != null:
		held.shift(by)
	for index: int in _before.size():
		_before[index].origin += by


## The others cannot be walked through. Their blockers stand where they are shown.
func block(puppets: Dictionary[int, NetPuppet]) -> void:
	for id: int in puppets:
		var other: NetPuppet = puppets[id]
		if other == _puppet or not is_instance_valid(other) or other.dead or other.parts.is_empty():
			_unblock(id)
			continue
		if not _blockers.has(id):
			_blockers[id] = _make_blocker()
			add_child(_blockers[id])
			_blockers[id].global_position = other.torso().global_position
		_blockers[id].global_position = other.torso().global_position
	for id: int in _blockers.keys():
		if not puppets.has(id):
			_unblock(id)


static func _make_blocker() -> RigidBody3D:
	var body: RigidBody3D = RigidBody3D.new()
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	body.collision_layer = NetGhost.BLOCK_LAYER
	body.collision_mask = 0
	var shape: CollisionShape3D = CollisionShape3D.new()
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = SpazBody.DEFAULT_CONFIG.torso_radius
	capsule.height = 0.9
	shape.shape = capsule
	body.add_child(shape)
	return body


func _unblock(id: int) -> void:
	if _blockers.has(id):
		_blockers[id].queue_free()
		_blockers.erase(id)


## Puts the shown character where the ghost is, as far as it leads. `held` carries something light: the arms stay as
## the server has them. Returns how what it holds has to be moved along.
func dress(delta: float, held: bool) -> Transform3D:
	weight = move_toward(weight, 1.0 if leads() else 0.0, delta / (SWITCH_IN if leads() else SWITCH_OUT))
	_drawn_off = Transform3D.IDENTITY
	if weight <= 0.0 or not is_instance_valid(ghost) or not is_instance_valid(_puppet):
		return Transform3D.IDENTITY
	var share: float = smoothstep(0.0, 1.0, weight)
	var part: float = Engine.get_physics_interpolation_fraction()
	var poses: Array[Transform3D] = []
	for index: int in NetProtocol.PARTS:
		var now: Transform3D = ghost.part_now(index)
		poses.append(_before[index].interpolate_with(now, part) if _before.size() == NetProtocol.PARTS else now)
	var chest: Transform3D = _puppet.parts[NetProtocol.TORSO].global_transform
	var along: Transform3D = poses[NetProtocol.TORSO] * chest.affine_inverse()
	if held:
		for index: int in ARMS:
			poses[index] = along * _puppet.parts[index].global_transform
	_puppet.wear(poses, share)
	_drawn_off = _puppet.parts[NetProtocol.TORSO].global_transform * poses[NetProtocol.TORSO].affine_inverse()
	return _puppet.parts[NetProtocol.TORSO].global_transform * chest.affine_inverse()


# ---- the own bombs -------------------------------------------------------------------------------------------

## The one in the ghost's hands, null when there is none.
func in_hands() -> NetToss:
	for toss: NetToss in tosses:
		if not toss.tossed and is_instance_valid(toss.body) and is_instance_valid(ghost) and ghost.hands.held_body() == toss.body:
			return toss
	return null


func toss_of(id: int) -> NetToss:
	for toss: NetToss in tosses:
		if toss.id == id:
			return toss
	return null


## Pulls one out at once. The caller gives it the node that is drawn.
func pull(look: int, until: float) -> NetToss:
	return _take(look, until, false) if leads() else null


## The server's character holds bomb `id`, so the ghost does too.
func hold_known(id: int, node: NetBomb, look: int) -> void:
	if not leads() or toss_of(id) != null or in_hands() != null:
		return
	var toss: NetToss = _take(look, 0.0, true)
	if toss != null:
		toss.id = id
		toss.node = node


func _take(look: int, until: float, had_it: bool) -> NetToss:
	var bomb: NetBomb = ghost.hands.pull(look, had_it)
	if bomb == null:
		return null
	var toss: NetToss = NetToss.new(bomb, look, until)
	tosses.append(toss)
	return toss


## Throws what the ghost holds; null when that is nothing.
func throw(lob: bool, until: float) -> NetToss:
	var toss: NetToss = in_hands() if leads() else null
	if toss == null or not ghost.hands.toss(lob):
		return null
	toss.tossed = true
	toss.until = until
	toss.share = weight if toss.id != 0 else 1.0
	if toss.id != 0:
		tossed_ids[toss.id] = true
	return toss


## Pulled out here, and the server has not shown it yet.
func waiting(look: int) -> NetToss:
	for toss: NetToss in tosses:
		if toss.id == 0 and toss.look == look:
			return toss
	return null


func adopt(toss: NetToss, id: int) -> void:
	toss.id = id
	if toss.tossed:
		tossed_ids[id] = true


## Draws the own bombs, once everything else stands as the server has it. `mine` is what the character holds there.
func show_tosses(mine: int, things: Dictionary[int, Node3D], time: float, delta: float) -> void:
	for toss: NetToss in tosses.duplicate():
		if not is_instance_valid(toss.node) or not is_instance_valid(toss.body) or (toss.id != 0 and things.get(toss.id) != toss.node):
			_forget(toss)
			continue
		var here: Transform3D = toss.drawn()
		var held: bool = in_hands() == toss
		if held:
			here = _drawn_off * here
		if toss.id == 0:
			if time > toss.until:
				_forget(toss)  # The server did not let it.
			else:
				toss.burn(here, delta)
			continue
		if not toss.fades and ((toss.tossed and mine != toss.id) or (mine != toss.id and time > toss.until) or (toss.tossed and time > toss.until) or (not toss.tossed and not held)):
			toss.fades = true
			if held:
				ghost.hands.drop()
		if toss.fades:
			toss.share -= delta / (NetToss.FLIGHT_FADE if toss.tossed and mine != toss.id else NetToss.DROP_FADE)
		elif not toss.tossed:
			toss.share = weight
		else:
			# Thrown just after the ghost took over: it still leaves the hands now.
			toss.share = move_toward(toss.share, 1.0, delta / NetToss.THROW_IN)
		if toss.share <= 0.0 and (toss.fades or not leads()):
			_forget(toss)
			continue
		toss.node.global_transform = toss.node.global_transform.interpolate_with(here, smoothstep(0.0, 1.0, toss.share))


func _forget(toss: NetToss) -> void:
	if is_instance_valid(ghost) and in_hands() == toss:
		ghost.hands.drop()
	if toss.id == 0 and is_instance_valid(toss.node):
		toss.node.queue_free()
	toss.free_body()
	tosses.erase(toss)


## Fell from this height since it was last asked: the landing the player hears.
func landed() -> float:
	if not leads() or ghost.touchdown_speed <= 0.0:
		return 0.0
	var fall: float = ghost.touchdown_speed
	ghost.touchdown_speed = 0.0
	return fall if weight >= 1.0 and fall >= MovementComponent.LANDING_MIN_FALL else 0.0


func clear() -> void:
	_drop()
	_puppet = null
	tossed_ids.clear()
	_sent.clear()
	_gaps.clear()
	for id: int in _blockers.keys():
		_unblock(id)


func _drop() -> void:
	lose()
	weight = 0.0
	_last = null
	for toss: NetToss in tosses.duplicate():
		_forget(toss)
	_places.clear()
	_speeds.clear()
	_before.clear()
	if is_instance_valid(ghost):
		ghost.queue_free()
	ghost = null
