extends Node
## Many rooms at once on one server (T-734): opens them through the lobby with two light players each, who run about and
## punch, and says for each room how fast its match ran. 120 steps a second is full speed; less is slow motion.
##   godot --headless --path . res://tests/net_crowd.tscn -- [--host=127.0.0.1] [--port=43310] [--rooms=8] [--bots=2] [--seconds=30]

const FULL_SPEED: float = 120.0


class Walker extends Node:
	var host: String = ""
	var code: String = ""
	var bots: int = 0
	var why: String = ""
	var seat: int = 0
	var room: PartyRoom = PartyRoom.new()
	var states: int = 0
	## The match's step and the time of the first and the newest state looked at.
	var from: Vector2 = Vector2.ZERO
	var to: Vector2 = Vector2.ZERO
	var gap: float = 0.0
	var _last: float = 0.0
	var _link: NetLink
	var _asked: int = 0
	var _started: bool = false
	var _command: NetProtocol.Command = NetProtocol.Command.new()
	var _count: int = 0

	func dial(port: int) -> void:
		if _link != null:
			_link.queue_free()
		_link = NetLink.new()
		_link.opened.connect(func() -> void:
			var hello: Dictionary = {"version": NetProtocol.VERSION, "name": "人群", "character": ""}
			if code.is_empty():
				hello.merge({"want": "create", "rules": {"picks": {"modes": ["死鬥"], "arenas": ["football"]}, "length": 7}})
			else:
				hello.merge({"want": "join", "code": code})
			_link.send(NetProtocol.pack_text(NetProtocol.Kind.HELLO, hello), true))
		_link.got.connect(_read)
		_link.closed.connect(func() -> void: why = why if not why.is_empty() else "連線中斷")
		add_child(_link)
		_link.start(host, port)

	func _read(data: PackedByteArray) -> void:
		if data[0] == NetProtocol.Kind.STATE:
			_take(data)
			return
		if not [NetProtocol.Kind.WELCOME, NetProtocol.Kind.ROOM, NetProtocol.Kind.REFUSED, NetProtocol.Kind.MOVED].has(data[0]):
			return
		var body: Dictionary = NetProtocol.unpack(data)
		match data[0]:
			NetProtocol.Kind.MOVED:
				dial(int(body["port"]))
			NetProtocol.Kind.REFUSED:
				why = str(body["reason"])
			NetProtocol.Kind.WELCOME:
				seat = int(body["seat"])
				_link.keep(str(body["key"]))
				room.restore(body["room"])
			NetProtocol.Kind.ROOM:
				room.restore(body)
				if seat == 1 and room.players() >= 2 and not _started:
					if _asked < bots:
						_asked += 1
						_say({"do": "bot", "team": 1 + _asked % 2, "step": 1})
					elif room.bot_total() >= bots:
						_started = true
						_say({"do": "start", "seat": 1})

	func _say(command: Dictionary) -> void:
		_link.send(NetProtocol.pack_text(NetProtocol.Kind.COMMAND, command), true)

	func _take(data: PackedByteArray) -> void:
		var time: float = NetClient.now()
		if states > 0:
			gap = maxf(gap, time - _last)
		_last = time
		# Reading them all would cost this program more than it measures.
		if states % 30 == 0:
			to = Vector2(NetProtocol.read_state(data).tick, time)
			if states == 0:
				from = to
		states += 1

	func speed() -> float:
		return (to.x - from.x) / (to.y - from.y) if to.y > from.y else 0.0

	func _physics_process(_delta: float) -> void:
		_count += 1
		if states == 0 or _count % NetProtocol.INPUT_EVERY != 0:
			return
		_command.number = (_command.number + 1) & 0xffff
		_command.step = _count & 0xffff
		_command.move = Vector2.from_angle(_count * 0.01 + seat * PI)
		_command.run = 1.0
		if _count % 90 == 0:
			var button: int = _count / 90 % NetProtocol.BUTTONS.size()
			_command.presses[button] = (_command.presses[button] + 1) & 0xff
		_link.send(NetProtocol.pack_command(_command), false)


func _ready() -> void:
	var rooms: int = clampi(NetProtocol.argument("rooms", "8").to_int(), 1, NetLobby.MOST_ROOMS)
	var port: int = NetProtocol.argument("port", str(NetProtocol.PORT)).to_int()
	var hosts: Array[Walker] = []
	var all: Array[Walker] = []
	for i: int in rooms:
		hosts.append(_walker(port, ""))
	all.assign(hosts)
	await _until(func() -> bool: return hosts.all(func(one: Walker) -> bool: return one.seat > 0 or not one.why.is_empty()), 40.0)
	for one: Walker in hosts:
		if one.seat > 0:
			all.append(_walker(port, one.room.code))
	await _until(func() -> bool: return all.all(func(one: Walker) -> bool: return one.states > 0 or not one.why.is_empty()), 30.0)
	await get_tree().create_timer(clampf(NetProtocol.argument("seconds", "30").to_float(), 1.0, 3600.0)).timeout
	var good: int = 0
	for one: Walker in hosts:
		var fast: bool = one.why.is_empty() and one.speed() > FULL_SPEED * 0.97
		good += int(fast)
		print("房間 %s：%s" % [one.room.code if one.seat > 0 else "------",
			one.why if not one.why.is_empty() else "%s，每秒 %.0f 步，最長停頓 %.0f 毫秒" % ["正常" if fast else "太慢", one.speed(), one.gap * 1000.0]])
	print("CROWD %d/%d 個房間同時比賽且速度正常" % [good, rooms])
	get_tree().quit(0 if good == rooms else 1)


func _walker(port: int, code: String) -> Walker:
	var one: Walker = Walker.new()
	one.host = NetProtocol.argument("host", "127.0.0.1")
	one.code = code
	one.bots = clampi(NetProtocol.argument("bots", "2").to_int(), 0, 6)
	add_child(one)
	one.dial(port)
	return one


func _until(done: Callable, seconds: float) -> void:
	var end: float = NetClient.now() + seconds
	while not done.call() and NetClient.now() < end:
		await get_tree().create_timer(0.1).timeout
