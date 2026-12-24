extends NetClient
## Measures what a player feels (T-729): from pressing until the own character is seen to act, at 60 pictures a second.
## Stands still, walks a moment, punches, again and again, against a real server with a net_probe --still as the other player.
##   godot --headless --path . res://tests/net_latency.tscn -- --port=<server's> --code-file=<file> [--seconds=40] [--lag= --jitter= --loss=]
##   --bombs: pulls bombs out and throws them instead; how soon each is seen, and the largest jump of one in the air.
##   With a window and --shots=<folder>: a punch, a jump, walking with a bomb and throwing it, picture by picture, cut out round the character.

var _pilot: ScriptedControlSource = ScriptedControlSource.new()
var _age: float = 0.0
var _step: int = 0
var _next: float = 0.0
var _asked: float = -1.0
var _rest: Vector3 = Vector3.ZERO
var _punched: float = -1.0
var _walk: PackedFloat32Array = []
var _punch: PackedFloat32Array = []
var _presses: int = 0
var _waits: PackedFloat32Array = []
var _work: PackedFloat32Array = []


func _ready() -> void:
	Engine.max_fps = 60
	source = _pilot
	service = NetRoomService.new()
	add_child(service)
	SaveManager.load_save("user://net_latency.json")
	GameSettings.set_show_latency(true)
	SaveManager.set_setting(NetRoomService.ADDRESS_KEY, "127.0.0.1:" + NetProtocol.argument("port", str(NetProtocol.PORT)))
	service.entered.connect(func() -> void:
		seat = service.seat
		if not service.link.got.is_connected(_read):
			service.link.got.connect(_read)
		var file: FileAccess = FileAccess.open(NetProtocol.argument("code-file"), FileAccess.WRITE)
		file.store_string(service.room.code)
		file.close())
	service.changed.connect(func() -> void:
		if service.room.phase == PartyRoom.Phase.LOBBY and _mirror == null and service.room.players() >= 2:
			service.send.call_deferred({"do": "start", "seat": seat}))
	service.join_failed.connect(_stop)
	service.dropped.connect(_stop)
	service.create_online({"picks": {"modes": ["死鬥"], "arenas": ["football"]}, "length": 1}, JoinLobby.default_device())
	super()
	EventBus.punch_thrown.connect(func(who: Node3D) -> void:
		if _punched >= 0.0 and who == _me():
			_punch.append(now() - _punched)
			_punched = -1.0)
	var eye: Node = Node.new()
	eye.set_script(load("res://tests/net_latency_eye.gd"))
	eye.set("owner_view", self)
	add_child(eye)


func _me() -> NetPuppet:
	if _mirror == null:
		return null
	for puppet: Variant in _puppets.values():
		var member: TeamManager.Member = _mirror.teams.member_of(puppet) if is_instance_valid(puppet) else null
		if member != null and member.seat == seat:
			return puppet
	return null


func _process(delta: float) -> void:
	super(delta)
	_age += delta
	if not _states.is_empty():
		_waits.append(_behind)
		_work.append(Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS))
	if _age > NetProtocol.argument("seconds", "40").to_float():
		_stop("")
		return
	var me: NetPuppet = _me()
	if me == null or me.dead or me.visual == null or _mirror.state != MatchDirector.State.PLAYING:
		_asked = -1.0
		_pilot.set_move(Vector2.ZERO)
		return
	if _age < _next:
		return
	_step += 1
	if NetProtocol.argument("bombs") == "true":
		_bomb_step()
		return
	match _step % 3:
		0:
			_pilot.set_move(Vector2.ZERO)
			_asked = -1.0
			_next = _age + 0.8 + randf() * 0.05
		1:
			_rest = me.visual.drawn(SpazBody.Part.TORSO).origin
			_pilot.set_move(Vector2.RIGHT if _step % 2 == 0 else Vector2.LEFT)
			_asked = now()
			_next = _age + 0.6
			if _presses == 5:
				_film("carry")
		2:
			_pilot.set_move(Vector2.ZERO)
			_asked = -1.0
			_punched = now()
			_presses += 1
			var action: StringName = {4: ControlSource.JUMP, 5: ControlSource.BOMB}.get(_presses, ControlSource.PUNCH)
			_pilot.press(action)
			if _presses in [3, 4, 6]:
				_film({3: "punch", 4: "jump", 6: "throw"}[_presses])
			_next = _age + 0.6


var _pull: PackedFloat32Array = []
var _throw: PackedFloat32Array = []
var _jump: float = 0.0
var _bomb: Node3D
var _bomb_was: Vector3 = Vector3.ZERO
var _bomb_time: float = 0.0
var _swapped: int = 0
var _asked_for: String = ""
var _asked_at: float = 0.0
var _held_off: Vector3 = Vector3.ZERO


func _bomb_step() -> void:
	_pilot.set_move(Vector2.RIGHT.rotated(_step * 0.7) if _step % 3 == 1 else Vector2.ZERO)
	_next = _age + [3.4, 0.4, 0.6][_step % 3]
	if _step % 3 == 2 or _step % 3 == 0:
		_asked_for = "pull" if _step % 3 == 2 else "throw"
		_asked_at = now()
		_pilot.press(ControlSource.BOMB)


## The bomb nearest to the own hands: when it is there, when it leaves, and whether it ever jumps on the screen.
func _look_bombs(me: NetPuppet) -> void:
	if not is_instance_valid(_bomb):
		_bomb = null
		for child: Node in _world.get_children():
			if child is NetBomb and (child as Node3D).visible and (child as Node3D).global_position.distance_to(me.torso().global_position) < 2.0:
				_bomb = child
				_bomb_was = _bomb.global_position
				_bomb_time = now()
		if _bomb != null and _asked_for == "pull":
			_pull.append(now() - _asked_at)
			_asked_for = ""
		return
	var step: float = _bomb.global_position.distance_to(_bomb_was)
	var passed: float = maxf(now() - _bomb_time, 0.012)
	_bomb_time = now()
	_jump = maxf(_jump, step / passed)
	_bomb_was = _bomb.global_position
	var off: Vector3 = _bomb.global_position - me.torso().global_position
	if _asked_for != "throw":
		_held_off = off
	elif off.distance_to(_held_off) > 0.12:
		_throw.append(now() - _asked_at)
		_asked_for = ""


## After everything of this picture has been placed.
func look() -> void:
	var me: NetPuppet = _me()
	if me != null and NetProtocol.argument("bombs") == "true" and not me.dead:
		_look_bombs(me)
	if me == null or _asked < 0.0 or me.visual == null:
		return
	var at: Vector3 = me.visual.drawn(SpazBody.Part.TORSO).origin
	if Vector2(at.x - _rest.x, at.z - _rest.z).length() > 0.06:
		_walk.append(now() - _asked)
		_asked = -1.0


func _film(what: String) -> void:
	var parts: Array[Image] = []
	for i: int in 16 if not NetProtocol.argument("shots").is_empty() else 0:
		await RenderingServer.frame_post_draw
		var me: NetPuppet = _me()
		if me == null:
			return
		var picture: Image = get_viewport().get_texture().get_image()
		var middle: Vector2 = _camera.unproject_position(me.torso().global_position) * picture.get_width() / get_viewport().get_visible_rect().size.x
		@warning_ignore("integer_division")
		var side: int = picture.get_width() / 14
		var part: Image = picture.get_region(Rect2i(Vector2i(middle) - Vector2i(side, side) / 2, Vector2i(side, side)))
		part.resize(160, 160)
		parts.append(part)
		await get_tree().process_frame
	# Writing files takes long enough to spoil what is being filmed.
	for i: int in parts.size():
		parts[i].save_png("%s/%s_%02d.png" % [NetProtocol.argument("shots"), what, i])


func _stop(why: String) -> void:
	set_process(false)
	if not why.is_empty():
		print("LATENCY ", why)
	_walk.sort()
	_punch.sort()
	var trips: PackedFloat32Array = round_trips.duplicate()
	trips.sort()
	var middle: Callable = func(of: PackedFloat32Array) -> int: return roundi(Array(of).reduce(func(sum: float, one: float) -> float: return sum + one, 0.0) / maxi(of.size(), 1) * 1000.0)
	if NetProtocol.argument("bombs") == "true":
		print("BOMBS seen after %d ms (%d), thrown after %d ms (%d), fastest on the screen %.1f m/s" % [middle.call(_pull), _pull.size(), middle.call(_throw), _throw.size(), _jump])
	var errors: PackedFloat32Array = _lead.errors.duplicate()
	errors.sort()
	if not errors.is_empty():
		print("LEAD off by %.3f m in the middle, %.3f at 95 %%, taken back %d times" % [errors[errors.size() / 2], errors[int(errors.size() * 0.95)], _lead.losses])
	print("WORK %.2f ms" % (Array(_work).reduce(func(sum: float, one: float) -> float: return sum + one, 0.0) / maxi(_work.size(), 1) * 1000.0))
	print("LATENCY walk %d ms (%d), punch %d ms (%d), answer %d ms, behind %d ms" % [middle.call(_walk), _walk.size(), middle.call(_punch), _punch.size(), middle.call(trips), middle.call(_waits)])
	get_tree().quit()
