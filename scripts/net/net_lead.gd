class_name NetLead
extends Node3D
## Lets the own character answer the stick at once (T-730). A NetGhost walks here while the command is still on its way.
## Every state says where the server had the character after a certain command; the ghost was somewhere then too, and
## the difference is taken off it little by little. A push from somebody else is given to the ghost as well (T-738).
## When it is no longer its own master (carried, knocked out, frozen), the delayed pictures of the server are shown
## until it stands on its own again: from where it was drawn, not from where that picture is.
## Nothing of this goes to the server, so it changes nobody's chances.

const SWITCH_OUT: float = 0.12
const SWITCH_IN: float = 0.25
## States in a row (40 a second) in which the character stands on its own before the ghost leads again.
const CALM_STATES: int = 6
## Farther apart than this: somebody else moved it.
const LOST_METRES: float = 0.9
## This much faster or slower (m/s) over the ground, or up and down, for so many states in a row: a push. A jump or a
## landing that comes a few steps sooner or later is none.
const PUSH_SPEED: float = 2.0
const PUSH_STATES: int = 2
## With nobody this close (m) and no ground underfoot the trunk swings by itself: only a longer one is a push (T-739).
const PUSH_NEAR: float = 3.0
const PUSH_STATES_ALONE: int = 6
const PUSH_HEIGHT: float = 3.0
const PUSH_HEIGHT_STATES: int = 4
## A push is made up for over this long at most (s).
const PUSH_BACK: float = 0.1
## One jumped and the other did not: heights are left alone for so many states, else the ghost would be lifted a round
## trip late, be in the air at the next press and miss that jump as well (T-739). Faster upwards than this (m/s) is no jump.
const HOP_STATES: int = 30
const JUMP_SPEED: float = 6.0
## How fast the picture catches up after a push, and after the server's picture took over (1/s).
const SLIP_FADE: float = 9.0
const OVER_FADE: float = 5.0
const OVER_MOST: float = 1.5
## The others are taken to where they are by now, at most this far on (s), and shown there within these distances (m),
## as long as the way there and back is short enough (s): else they are shown late, and the server takes that into account (T-736).
const ON_MOST: float = 0.15
const NEAR_ALL: float = 2.4
const NEAR_NONE: float = 3.6
const QUICK_LINE: float = 0.115
const SLOW_LINE: float = 0.145
## The other's speed is taken over this many steps.
const PACE_STEPS: int = 9
## Trunks closer than this touch (m); a step of the way to the server's place (1/s).
const TOUCH: float = 0.62
const BLOCK_PULL: float = 14.0
const ASIDE_RATE: float = 12.0
## Smaller differences are left alone.
const CLOSE: float = 0.02
const HISTORY: int = 180
const GAPS: int = 30
const ARMS: Array[int] = SpazVisual.ARMS

## 0 the server's picture, 1 the ghost.
var weight: float = 0.0
var ghost: NetGhost
## For the tests: the differences found, in metres, and how often the server's picture had to take over.
var errors: PackedFloat32Array = []
var losses: int = 0
## Metres the character was moved to where the server has it, all together.
var pulled: float = 0.0
var pushes: int = 0
var _puppet: NetPuppet
var _leads: bool = false
var _calm: int = 0
## Physics steps on this machine, and where the ghost was after each.
var _step: int = 0
var _places: Dictionary[int, Vector3] = {}
## The steps after which the ghost had no ground under it.
var _in_air: Dictionary[int, bool] = {}
var _hop: int = 0
## Server ticks less local steps for the same buttons: every state says it exactly (T-739).
var _between: int = 0
var _met: bool = false
## States in a row that could not be compared.
var _blind: int = 0
var _before: Array[Transform3D] = []
var _pushes: int = 0
var _pushes_up: int = 0
var _pushed_at: int = 0
## What is still drawn of a push already made up for, and how far the server's picture is moved after it took over.
var _slip: Vector3 = Vector3.ZERO
var _over: Vector3 = Vector3.ZERO
var _led_last: bool = false
## Where the picture had the trunk the last time.
var _drawn_at: Vector3 = Vector3.INF
## How far each of the others is drawn from where the late picture has it.
var _aside: Dictionary[int, Vector3] = {}
var _quick: bool = true
## The flag in the ghost's hands, by the server's number.
var item_id: int = 0
var _item: RigidBody3D
var _last: NetProtocol.State
var _blockers: Dictionary[int, RigidBody3D] = {}
## The own bombs shown ahead of the server, and the numbers of all that were thrown that way.
var tosses: Array[NetToss] = []
var tossed_ids: Dictionary[int, bool] = {}
## The server's word on throws of the own character: number of the thing -> [the step, the speed, how many steps the
## server let it fly at once].
var thrown: Dictionary[int, Array] = {}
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
	_places.erase(_step - HISTORY)
	_in_air[_step - 1] = not ghost.footing
	_in_air.erase(_step - HISTORY)
	if not _before[NetProtocol.TORSO].is_finite():
		_drop()


func now_step() -> int:
	return _step


## The newest state from the server, `id` being the own character.
func take(state: NetProtocol.State, id: int, source: ControlSource) -> void:
	_compare_tosses(state, id)
	var who: NetProtocol.Character = state.characters.get(id)
	if who == null or not is_instance_valid(_puppet):
		_last = null
		return
	if state.answered != 0:
		_between = state.tick - (_step + NetProtocol.apart(state.answered, _step))
		_met = true
	var before: NetProtocol.Character = _last.characters.get(id) if _last != null else null
	var seconds: float = (state.tick - _last.tick) / 120.0 if _last != null else 0.0
	_last = state
	if before == null or seconds <= 0.0 or not _met:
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
	if then >= _step:
		# On a very quick line the answer is here before the next step begins: the ghost stands where this one left it.
		then = _step
		_places[then] = ghost.part_now(NetProtocol.TORSO).origin
	if not _places.has(then):
		_blind += 1
		if _blind > GAPS:
			lose()
		return
	_blind = 0
	var off: Vector3 = who.poses[NetProtocol.TORSO].origin - _places[then]
	errors.append(off.length())
	var in_air: bool = _in_air.get(then, not ghost.footing)
	_hop = _hop + 1 if in_air != (who.flags & NetProtocol.FOOTING == 0) else 0
	if _hop > 0 and _hop <= HOP_STATES and speed.y < JUMP_SPEED:
		off.y = 0.0
		speed.y = (_places[then].y - _places[then - 3].y) * 40.0 if _places.has(then - 3) else 0.0
	var alone: bool = (in_air or _hop > 0 or (who.flags & before.flags & NetProtocol.FOOTING) == 0) and not _is_near(state, id, who)
	if _pushed(speed, then, roundi(seconds * 120.0), PUSH_STATES_ALONE if alone else PUSH_STATES):
		off = who.poses[NetProtocol.TORSO].origin - _places[then]
		off.y = off.y if _hop == 0 or _hop > HOP_STATES else 0.0
	if off.length() > LOST_METRES:
		losses += 1
		lose()
		return
	var flat: Vector3 = Vector3(off.x, 0.0, off.z)
	var by: Vector3 = flat * clampf(0.06 + flat.length() * 0.5, 0.0, 0.35) if flat.length() > CLOSE else Vector3.ZERO
	# Steps and the moment of a jump differ a little; only a real difference in height counts.
	if absf(off.y) > 0.15:
		by.y = off.y * 0.2
	if by != Vector3.ZERO:
		pulled += by.length()
		_shift(by)


func _is_near(state: NetProtocol.State, id: int, who: NetProtocol.Character) -> bool:
	for other: int in state.characters:
		if other != id and state.characters[other].poses[NetProtocol.TORSO].origin.distance_to(who.poses[NetProtocol.TORSO].origin) < PUSH_NEAR:
			return true
	for thing: NetProtocol.Thing in state.things.values():
		if thing.pose.origin.distance_to(who.poses[NetProtocol.TORSO].origin) < PUSH_NEAR:
			return true
	return false


## Somebody or something gave it another speed than the ghost had at the time: now the ghost has it as well, and is
## where that would have taken it.
func _pushed(speed: Vector3, then: int, steps: int, needed: int) -> bool:
	# Until the server's answer is from after the last push, it shows that one again.
	if steps <= 0 or then - steps < _pushed_at or not _places.has(then - steps):
		return false
	var other: Vector3 = speed - (_places[then] - _places[then - steps]) * 120.0 / steps
	var flat: Vector3 = Vector3(other.x, 0.0, other.z)
	_pushes = _pushes + 1 if flat.length() > PUSH_SPEED else 0
	_pushes_up = _pushes_up + 1 if absf(other.y) > PUSH_HEIGHT else 0
	var by: Vector3 = flat if _pushes >= needed else Vector3.ZERO
	if _pushes_up >= maxi(PUSH_HEIGHT_STATES, needed):
		by.y = other.y
	if by == Vector3.ZERO or not by.is_finite():
		return false
	pushes += 1
	_pushed_at = _step
	_pushes = 0
	_pushes_up = 0
	by = by.limit_length(SpazBody.DEFAULT_CONFIG.max_speed)
	ghost.velocity += by
	var most: int = roundi(PUSH_BACK * 120.0)
	for key: int in _places:
		_places[key] += by * (clampi(key - then, -steps * 2, most) / 120.0)
	var way: Vector3 = by * (mini(_step - then, most) / 120.0)
	if way.length() > CLOSE and not _wall_ahead(ghost.part_now(NetProtocol.TORSO).origin, way):
		_move(way)
		_slip -= way
	return true


## The flight of each own bomb against the server's at the same time after the throw.
func _compare_tosses(state: NetProtocol.State, id: int) -> void:
	for toss: NetToss in tosses:
		if not toss.tossed or toss.fades or not thrown.has(toss.id) or not state.things.has(toss.id):
			continue
		var from: int = int(thrown[toss.id][0])
		if state.tick < from or (state.tick == from and state.characters.has(id) and state.characters[id].holds == toss.id):
			continue
		for other: int in state.characters:
			if state.characters[other].holds == toss.id and (other != id or state.tick > from + 2):
				toss.fade(NetToss.REST_FADE)   # caught, or taken up again
		# The throw comes before the step's motion, and the state after it.
		toss.compare(state.things[toss.id].pose.origin, state.tick - from + 1 + int(thrown[toss.id][2]), thrown[toss.id][1])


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
	_hop = 0
	_pushes = 0
	_pushes_up = 0
	drop_item()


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
	_pushed_at = 0
	ghost.stride(source.move_vector(), source.run_strength())
	_slip = Vector3.ZERO
	var late: float = clampf((_step - (tick - _between)) / 120.0, 0.0, 0.3)
	var on: Vector3 = Vector3(speeds[NetProtocol.TORSO].x, 0.0, speeds[NetProtocol.TORSO].z) * late
	_places.clear()
	if on.length() > CLOSE and not _wall_ahead(who.poses[NetProtocol.TORSO].origin, on):
		ghost.shift(on)
	_before.clear()
	_leads = true


func _wall_ahead(from: Vector3, way: Vector3) -> bool:
	return not get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from, from + way + way.normalized() * 0.3, 1)).is_empty()


func _shift(by: Vector3) -> void:
	for key: int in _places:
		_places[key] += by
	_move(by)


func _move(by: Vector3) -> void:
	ghost.shift(by)
	if is_instance_valid(_item):
		var at: Transform3D = NetThings.place(_item)
		at.origin += by
		_item.global_transform = at
		PhysicsServer3D.body_set_state(_item.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, at)
	var held: NetToss = in_hands()
	if held != null:
		held.shift(by)
	for index: int in _before.size():
		_before[index].origin += by


## The others cannot be walked through, but pushed. Their blockers stand where they are by now, as far as that can be
## told from how they moved last (T-738). `states` are the newest from the server, `late` how far the picture is behind (s).
func block(puppets: Dictionary[int, NetPuppet], states: Array[NetProtocol.State], late: float) -> void:
	_quick = late < (SLOW_LINE if _quick else QUICK_LINE)
	for id: int in puppets:
		var other: NetPuppet = puppets[id]
		if other == _puppet or not is_instance_valid(other) or other.dead or other.parts.is_empty():
			_unblock(id)
			continue
		var now_at: Array[Vector3] = _on(id, states)
		if now_at.is_empty():
			now_at = [other.torso().global_position, Vector3.ZERO]
		if not _blockers.has(id):
			_blockers[id] = _make_blocker()
			add_child(_blockers[id])
			_blockers[id].global_position = now_at[0]
		_blockers[id].global_position = _shoved(_blockers[id].global_position, now_at[0], now_at[1])
	for id: int in _blockers.keys():
		if not puppets.has(id):
			_unblock(id)


## [where character `id` is by now, how fast it goes]; [] when it is not known.
func _on(id: int, states: Array[NetProtocol.State]) -> Array[Vector3]:
	var newest: NetProtocol.State
	for i: int in range(states.size() - 1, -1, -1):
		var state: NetProtocol.State = states[i]
		if not state.characters.has(id):
			continue
		var at: Vector3 = state.characters[id].poses[NetProtocol.TORSO].origin
		if newest == null:
			newest = state
		elif newest.tick - state.tick >= PACE_STEPS or i == 0:
			var here: Vector3 = newest.characters[id].poses[NetProtocol.TORSO].origin
			var pace: Vector3 = (here - at) * 120.0 / (newest.tick - state.tick)
			pace.y = 0.0
			# Whoever is thrown about or held cannot be told in advance.
			if not _on_its_own(newest, id, newest.characters[id]) or not _met or pace.length() > 12.0:
				return [here, Vector3.ZERO]
			var way: Vector3 = pace * clampf((_step + _between - newest.tick) / 120.0, 0.0, ON_MOST)
			return [here if way.length() > CLOSE and _wall_ahead(here, way) else here + way, pace]
	if newest == null:
		return []
	return [newest.characters[id].poses[NetProtocol.TORSO].origin, Vector3.ZERO]


## One step of a blocker: to `goal`, but walked into it gives way as it will on the server (SpazBody._take_shove).
func _shoved(at: Vector3, goal: Vector3, pace: Vector3) -> Vector3:
	if at.distance_to(goal) > LOST_METRES:
		return goal
	var pull: float = 1.0 - exp(-BLOCK_PULL / 120.0)
	var next: Vector3 = at + pace / 120.0
	if leads() and ghost.footing and not ghost.legs.idle:
		var stick: Vector2 = ghost.move_input
		var ahead: Vector3 = at - ghost.part_now(NetProtocol.TORSO).origin
		ahead.y = 0.0
		if stick.length() > 0.2 and ahead.length() < TOUCH and ahead.length() > 0.01:
			var heading: Vector3 = Vector3(stick.x, 0.0, stick.y).normalized()
			var facing: float = heading.dot(ahead.normalized())
			var body: SpazBodyConfig = ghost.config
			var fast: float = lerpf(body.shove_walk_speed, body.shove_run_speed, clampf(ghost.run_gas, 0.0, 1.0)) * facing * minf(1.0, stick.length())
			if facing > 0.3 and pace.dot(heading) > -0.5:
				var more: Vector3 = heading * maxf(fast - pace.dot(heading), 0.0) / 120.0
				if not _wall_ahead(at, heading * 0.05):
					next += more
					pull *= 0.25
	return next.lerp(goal, pull)


## Those close by are drawn where they are by now, so that the own character touches what it is seen to touch.
func set_aside(puppets: Dictionary[int, NetPuppet], delta: float) -> void:
	for id: int in _aside.keys():
		if not puppets.has(id) or not is_instance_valid(puppets[id]):
			_aside.erase(id)
	for id: int in puppets:
		var other: NetPuppet = puppets[id]
		if other == _puppet or not is_instance_valid(other) or other.parts.is_empty():
			continue
		var by: Vector3 = Vector3.ZERO
		if _quick and leads() and _blockers.has(id) and not other.frozen:
			var far: float = _blockers[id].global_position.distance_to(ghost.global_position)
			var way: Vector3 = _blockers[id].global_position - other.torso().global_position
			way.y = 0.0
			by = way.limit_length(OVER_MOST) * (1.0 - smoothstep(NEAR_ALL, NEAR_NONE, far))
		_aside[id] = _aside.get(id, Vector3.ZERO).lerp(by, 1.0 - exp(-ASIDE_RATE * delta))
		if _aside[id].length_squared() > 0.000001:
			other.slide(_aside[id])


## Somebody within reach is drawn where they are by now: the server must not look for them in the past.
func sees_now() -> bool:
	if not _quick or not leads():
		return false
	for id: int in _blockers:
		if _blockers[id].global_position.distance_to(ghost.global_position) < NEAR_ALL:
			return true
	return false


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
	if not is_instance_valid(_puppet) or _puppet.parts.is_empty():
		_drawn_at = Vector3.INF
		return Transform3D.IDENTITY
	var chest: Transform3D = _puppet.parts[NetProtocol.TORSO].global_transform
	if _led_last and not leads():
		# On from where it was seen: the late picture is brought there and slides back while it moves on.
		_over = _drawn_at - chest.origin if _drawn_at.is_finite() else Vector3.ZERO
		if _over.length() > OVER_MOST or _puppet.dead and _over.length() > 1.0:
			_over = Vector3.ZERO
	_led_last = leads()
	_over *= exp(-OVER_FADE * delta)
	_slip *= exp(-SLIP_FADE * delta)
	if _over.length_squared() > 0.000001:
		_puppet.slide(_over)
	if weight > 0.0 and is_instance_valid(ghost):
		var share: float = smoothstep(0.0, 1.0, weight)
		var part: float = Engine.get_physics_interpolation_fraction()
		var poses: Array[Transform3D] = []
		for index: int in NetProtocol.PARTS:
			var now: Transform3D = ghost.part_now(index)
			poses.append(_before[index].interpolate_with(now, part) if _before.size() == NetProtocol.PARTS else now)
			poses[index].origin += _slip
		var stands: Transform3D = _puppet.parts[NetProtocol.TORSO].global_transform
		if not leads():
			# Only how the body is held still comes from the ghost, not where it is.
			var back: Vector3 = stands.origin - poses[NetProtocol.TORSO].origin
			for index: int in NetProtocol.PARTS:
				poses[index].origin += back
		var along: Transform3D = poses[NetProtocol.TORSO] * stands.affine_inverse()
		if held:
			for index: int in ARMS:
				poses[index] = along * _puppet.parts[index].global_transform
		_puppet.wear(poses, share)
		var bare: Transform3D = poses[NetProtocol.TORSO]
		bare.origin -= _slip
		_drawn_off = _puppet.parts[NetProtocol.TORSO].global_transform * bare.affine_inverse()
	_drawn_at = _puppet.parts[NetProtocol.TORSO].global_position
	return _puppet.parts[NetProtocol.TORSO].global_transform * chest.affine_inverse()


# ---- a flag in the hands -------------------------------------------------------------------------------------

## The server's character holds flag `id`: the ghost feels its weight as well, and cannot run with it (T-738).
func hold_item(id: int) -> void:
	if not leads() or item_id == id or in_hands() != null:
		return
	drop_item()
	_item = ghost.hands.take_flag()
	item_id = id if _item != null else 0


func drop_item() -> void:
	if is_instance_valid(_item):
		if is_instance_valid(ghost) and ghost.hands.held_body() == _item:
			ghost.hands.drop()
		_item.queue_free()
	_item = null
	item_id = 0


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
	toss.start_speed = toss.body.linear_velocity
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
		var here: Transform3D = toss.drawn(delta)
		var held: bool = in_hands() == toss
		if held:
			here = _drawn_off * here
		if toss.id == 0:
			if time > toss.until:
				_forget(toss)  # The server did not let it.
			else:
				toss.burn(here, delta)
			continue
		var late: bool = time > toss.until
		if not toss.fades and ((not toss.tossed and (not held or (late and mine != toss.id))) or (toss.tossed and late and (mine == toss.id or not thrown.has(toss.id)))):
			toss.fade(NetToss.DROP_FADE)
			if held:
				ghost.hands.drop()
		if toss.fades:
			toss.share -= delta / toss.fade_seconds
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
	_aside.clear()
	tossed_ids.clear()
	thrown.clear()
	_met = false
	for id: int in _blockers.keys():
		_unblock(id)


func _drop() -> void:
	lose()
	weight = 0.0
	_led_last = false
	_over = Vector3.ZERO
	_slip = Vector3.ZERO
	_drawn_at = Vector3.INF
	_last = null
	for toss: NetToss in tosses.duplicate():
		_forget(toss)
	_places.clear()
	_before.clear()
	if is_instance_valid(ghost):
		ghost.queue_free()
	ghost = null
