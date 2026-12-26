class_name NetGhost
extends SpazBody
## The own character once more, unseen, on the player's machine (T-730): the same body and physics as on the server,
## driven by the buttons at once. NetLead shows it instead of the delayed pictures while nothing but the player moves
## it. It hits nothing, triggers nothing and tells nobody anything; the server's character is the real one.

## Only the other characters' blockers are here (NetLead), so that no area of the arena sees anything of this.
const BLOCK_LAYER: int = 1 << 19
## Where Carry sits in player_graybox.tscn (test_net compares them).
const HANDS_AT: Vector3 = Vector3(0.0, 1.13, 0.05)

var legs: Legs
var hands: Hands


## Walks and jumps as MovementComponent does, without telling the EventBus.
class Legs extends MovementComponent:
	var puppet: NetPuppet
	## A menu is open: hands off.
	var idle: bool = false

	func _ready() -> void:
		super()
		set_process_input(false)

	func _on_control_pressed(_action: StringName) -> void:
		pass

	func jump() -> bool:
		if _jump_cooldown_left > 0.0 or not _can_move() or not _body.jump():
			return false
		_jump_cooldown_left = feel_config.jump_cooldown
		return true

	func _physics_process(delta: float) -> void:
		if not _can_move():
			return
		_jump_cooldown_left = maxf(0.0, _jump_cooldown_left - delta)
		_drive()
		if idle:
			_body.move_input = Vector2.ZERO
			_body.run_input = 0.0

	func _speed_multiplier() -> float:
		return (puppet.get_node(^"Status") as StatusComponent).speed_multiplier() if is_instance_valid(puppet) else 1.0


## Holds and throws an unseen bomb exactly as CarryComponent does on the server, so the ghost also feels its weight.
class Hands extends CarryComponent:
	func _ready() -> void:
		super()
		set_process_input(false)

	func _on_control_pressed(_action: StringName) -> void:
		pass

	## Null when there is no room for it. `had_it`: the server's character has held it for a while.
	func pull(look: int, had_it: bool) -> NetBomb:
		if _usable(_held) or not global_position.is_finite():
			return null
		var bomb: NetBomb = NetBomb.create_loose(NetThings.BOMBS[look])
		if not had_it:
			var room: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
			room.shape = (bomb.get_node(^"Collision") as CollisionShape3D).shape
			room.transform = Transform3D(Basis.IDENTITY, global_position)
			room.collision_mask = 1
			if not get_world_3d().direct_space_state.intersect_shape(room, 1).is_empty():
				bomb.free()
				return null
		bomb.position = global_position
		_actor.get_parent().add_child(bomb)
		bomb.linear_velocity = _actor.torso().linear_velocity
		if not had_it:
			_pull_jolt(bomb)
		_attach(bomb)
		if had_it:
			_held_seconds = 60.0
		return bomb

	## An unseen flag that touches nothing but the ground; null when it cannot be held.
	func take_flag() -> RigidBody3D:
		if _usable(_held) or not global_position.is_finite():
			return null
		var flag: GameFlag = NetThings.scene("res://scenes/items/game_flag.tscn").instantiate() as GameFlag
		flag.visible = false
		flag.position = global_position
		_actor.get_parent().add_child(flag)
		CarryComponent.unregister_grabbable(flag)
		flag.collision_layer = 0
		flag.collision_mask = 0
		flag.linear_velocity = _actor.torso().linear_velocity
		_attach(flag)
		if held_body() != flag:
			flag.queue_free()
			return null
		return flag

	## The unseen flag is in no group, so that no mode takes it for its own.
	func _held_is_available() -> bool:
		return _held is GameFlag or super()

	func toss(lob: bool) -> bool:
		if not _usable(_held):
			return false
		_back_lob = lob
		_release(true)
		return true

	func drop() -> void:
		_release(false)

	## Without telling the EventBus.
	func _release(thrown: bool) -> void:
		var body: RigidBody3D = _detach(false, thrown) if is_instance_valid(_held) else null
		if thrown and _usable(body):
			_throw(body, _bound(_actor.velocity))
		held_changed.emit(null)


static func create(source: ControlSource, what: NetPuppet) -> NetGhost:
	var ghost: NetGhost = NetGhost.new()
	ghost.name = "NetGhost"
	ghost.graybox = false
	ghost._core_layer = 0
	ghost._limb_layer = 0
	ghost._core_mask = 1 | BLOCK_LAYER
	ghost._limb_mask = 1
	ghost.legs = Legs.new()
	ghost.legs.name = "Movement"
	ghost.legs.control = source
	ghost.legs.puppet = what
	ghost.add_child(ghost.legs)
	ghost.hands = Hands.new()
	ghost.hands.name = "Carry"
	ghost.hands.position = HANDS_AT
	ghost.add_child(ghost.hands)
	return ghost


## Where a part is after the last physics step, and its speed.
func part_now(index: int) -> Transform3D:
	return _states[index].transform


## Stands exactly as `poses` says, moving at `speeds`.
func take_over(poses: Array[Transform3D], speeds: PackedVector3Array) -> void:
	var torso_at: Transform3D = poses[Part.TORSO]
	var ahead: Vector3 = Vector3(-torso_at.basis.z.x, 0.0, -torso_at.basis.z.z)
	teleport(Transform3D(Basis.looking_at(ahead.normalized(), Vector3.UP) if ahead.length_squared() > 0.04 else global_basis, torso_at.origin))
	for index: int in parts.size():
		_place_part(index, poses[index])
		_states[index].linear_velocity = _bounded(speeds[index])
		_states[index].angular_velocity = Vector3.ZERO
	_previous_velocity = _states[Part.TORSO].linear_velocity
	knockout_left = 0.0
	balance = 255.0


## Taken over in the middle of a walk or run: goes on with it instead of setting off anew (T-738).
func stride(stick: Vector2, run: float) -> void:
	var pace: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var way: Vector3 = pace.normalized() if pace.length() > 0.3 else Vector3.ZERO
	_direction = Vector2(way.x, way.z) * minf(1.0, stick.length())
	_diff = Vector2.ZERO
	_diff_soft = Vector2.ZERO
	_accel = Vector3.ZERO
	_speed_smoothed = pace.length()
	var walks: float = walk_spin * config.roller_radius
	var adds: float = minf(1.0, pace.length() / maxf(0.01, config.gear_up_speed)) * run_spin_add * config.roller_radius
	run_gas = clampf((pace.length() - walks) / maxf(adds, 0.01), 0.0, 1.0) if run > 0.05 else 0.0
	_states[Part.ROLLER].angular_velocity = Vector3.UP.cross(pace) / config.roller_radius


## Moves all of it a little, without stopping it.
func shift(by: Vector3) -> void:
	for index: int in parts.size():
		var pose: Transform3D = part_now(index)
		pose.origin += by
		_place_part(index, pose)
	global_position += by
	_synced = global_transform


func _place_part(index: int, pose: Transform3D) -> void:
	parts[index].global_transform = pose
	_states[index].transform = pose
