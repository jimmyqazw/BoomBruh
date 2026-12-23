class_name NetClient
extends Node3D
## One player's end of an online match (T-905): sends the buttons, shows what the server says. No physics here.
## Made by MainMenu when an online room starts (T-723) and kept for the whole series; `service` holds the line.
##
## What is drawn lies a little in the past, always between two states that have both arrived, so motion stays smooth.
## How far is measured from how unevenly the states come in.

## The player wants out of the room.
signal left

const MIN_BEHIND: float = 0.03
const MAX_BEHIND: float = 0.25
const TICK: float = 1.0 / 120.0

var service: NetRoomService
var seat: int = 0
var source: ControlSource
var _command: NetProtocol.Command = NetProtocol.Command.new()
var _count: int = 0
var _states: Array[NetProtocol.State] = []
var _events: Array[Array] = []
var _roster: Dictionary[int, Dictionary] = {}
var _puppets: Dictionary[int, NetPuppet] = {}
## What lies on the field and what the server told about it (NetThings), and the looks of co-op enemies.
var _things: Dictionary[int, Node3D] = {}
var _specs: Dictionary[int, Dictionary] = {}
var _badges: Dictionary[int, String] = {}
var _rail: RailLine
## Keep Away: the seconds the carrier still needs, over the flag.
var _countdown: Label3D
var _mirror: NetMirror
var _registry: ArenaRegistry
var _camera: GroupCamera
var _hud: HudInGame
var _world: Node3D
var _environment: Environment
var _sun: DirectionalLight3D
var _banner: Label
## Server time minus this machine's, taken from the states that took the shortest way.
var _ahead: float = -INF
var _uneven: float = 0.0
## Longest recent hole between two states: one lost state makes it twice as long.
var _gap: float = 0.0
var _behind: float = 0.06
var _shown: float = -1.0
var _last_time: float = 0.0
var _music: MusicManager
var _ui: CanvasLayer
var _pause: PauseSettings
var _places: PodiumResults
var _notice_left: float = 0.0
## number -> when it was sent, for the round trip of a button press.
var _sent_at: Dictionary[int, float] = {}
var round_trips: PackedFloat32Array = []


static func create(what: NetRoomService) -> NetClient:
	var view: NetClient = NetClient.new()
	view.name = "NetClient"
	view.service = what
	return view


func _ready() -> void:
	process_physics_priority = -50
	_build_view()
	seat = service.seat
	if source == null:
		source = InputHub.control_source(seat)
	source.action_pressed.connect(_press)
	service.device_changed.connect(_listen)
	service.link.got.connect(_read)
	service.notice.connect(_note)
	_say("準備開始…")


func _exit_tree() -> void:
	Engine.time_scale = 1.0


static func now() -> float:
	return Time.get_ticks_usec() / 1000000.0


# ---- buttons ----------------------------------------------------------------------------------------------

## The player went on with another device.
func _listen() -> void:
	source.action_pressed.disconnect(_press)
	source = InputHub.control_source(seat)
	source.action_pressed.connect(_press)


func _input(event: InputEvent) -> void:
	if event.is_echo() or _busy():
		return
	if event.is_pressed() and (event is InputEventKey or event is InputEventJoypadButton):
		service.join(InputHub.device_of_event(event))
	for action: StringName in NetProtocol.BUTTONS:
		if source.is_event_press(event, action):
			_press(action)


## A press leaves at once instead of waiting for the next regular command.
func _press(action: StringName) -> void:
	var index: int = NetProtocol.BUTTONS.find(action)
	if index >= 0 and not _busy():
		_command.presses[index] = (_command.presses[index] + 1) & 0xff
		_send_command()


func _send_command() -> void:
	if service.link == null or not service.link.is_open():
		return
	_command.number = (_command.number + 1) & 0xffff
	_command.move = source.move_vector() if not _busy() else Vector2.ZERO
	_command.run = source.run_strength() if not _busy() else 0.0
	_command.held = 0
	for i: int in NetProtocol.BUTTONS.size():
		if not _busy() and source.is_held(NetProtocol.BUTTONS[i]):
			_command.held |= 1 << i
	_sent_at[_command.number] = now()
	service.link.send(NetProtocol.pack_command(_command), false)


## A window over the game takes the buttons.
func _busy() -> bool:
	return is_instance_valid(_pause) or is_instance_valid(_places)


func _unhandled_input(event: InputEvent) -> void:
	if not _busy() and InputHub.asks_for_menu(event):
		get_viewport().set_input_as_handled()
		_open_menu()


## The match goes on behind it: it runs on the server.
func _open_menu() -> void:
	_pause = (load("res://scenes/ui/pause_settings.tscn") as PackedScene).instantiate() as PauseSettings
	_pause.in_game = true
	_pause.resumed.connect(_pause.queue_free)
	_pause.leave_requested.connect(func() -> void: left.emit())
	_ui.add_child(_pause)


# ---- what the server says ----------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	GameSession.follow_rings(get_tree())
	_count += 1
	if _count % NetProtocol.INPUT_EVERY == 0:
		_send_command()
	if _notice_left > 0.0:
		_notice_left -= delta
		if _notice_left <= 0.0:
			_banner.hide()
	_show(delta)


func _read(data: PackedByteArray) -> void:
	if data.is_empty():
		return
	if data[0] == NetProtocol.Kind.STATE:
		_take_state(NetProtocol.read_state(data))
		return
	if not [NetProtocol.Kind.START, NetProtocol.Kind.EVENT, NetProtocol.Kind.RESULT].has(data[0]):
		return
	var body: Variant = NetProtocol.unpack(data)
	match data[0]:
		NetProtocol.Kind.START:
			_start(body)
		NetProtocol.Kind.EVENT:
			_events.append(body)
		NetProtocol.Kind.RESULT:
			_show_places(body)


func _take_state(state: NetProtocol.State) -> void:
	if state == null or _mirror == null:
		return
	var at: int = _states.size()
	while at > 0 and _states[at - 1].tick >= state.tick:
		if _states[at - 1].tick == state.tick:
			return
		at -= 1
	if at > 0:
		_gap = maxf((state.tick - _states[at - 1].tick) * TICK, _gap * 0.999)
	_states.insert(at, state)
	var ahead: float = state.tick * TICK - now()
	_ahead = maxf(ahead, _ahead - 0.00002)
	_uneven = maxf(_ahead - ahead, _uneven * 0.995)
	if _sent_at.has(state.answered):
		round_trips.append(now() - _sent_at[state.answered])
		for number: int in _sent_at.keys():
			if not NetProtocol.newer(number, state.answered):
				_sent_at.erase(number)
	state_taken(state)


## For the test: every state as it arrived.
func state_taken(_state: NetProtocol.State) -> void:
	pass


func _show(delta: float) -> void:
	var time: float = now()
	var passed: float = clampf(time - _last_time, 0.0, 0.25)
	_last_time = time
	if _states.is_empty() or _mirror == null:
		return
	var wanted: float = clampf(maxf(_gap, NetProtocol.STATE_EVERY * TICK) + _uneven + 0.005, MIN_BEHIND, MAX_BEHIND)
	_behind = move_toward(_behind, wanted, passed * 0.1)
	var goal: float = time + _ahead - _behind
	var before: float = _shown
	if _shown < 0.0 or goal - _shown > 0.5:
		_shown = goal
	else:
		# Up to a tenth faster or slower, never backwards.
		# With nothing newer to show it waits there; running on would make everyone jump when the next state comes.
		_shown = maxf(_shown, minf(move_toward(_shown + passed, goal, passed * 0.1), _states[-1].tick * TICK))
	if is_instance_valid(_rail) and before >= 0.0:
		_rail.advance(_shown - before)
	while _states.size() > 2 and _states[1].tick * TICK <= _shown:
		_states.pop_front()
	var from: NetProtocol.State = _states[0]
	var to: NetProtocol.State = _states[1] if _states.size() > 1 else from
	var span: float = (to.tick - from.tick) * TICK
	var blend: float = clampf((_shown - from.tick * TICK) / span, 0.0, 1.0) if span > 0.0 else 1.0
	_place(from, to, blend, delta)
	_mirror.show_state(to)
	while not _events.is_empty() and int(_events[0][0]) * TICK <= _shown + TICK:
		var event: Array = _events.pop_front()
		_play(int(event[1]) as NetProtocol.Event, event[2])


func _place(from: NetProtocol.State, to: NetProtocol.State, blend: float, delta: float) -> void:
	for id: int in to.characters:
		var who: NetProtocol.Character = to.characters[id]
		if not is_instance_valid(_puppets.get(id)):
			if who.member == 0 and not _specs.has(id):
				continue  # An enemy whose looks have not come yet.
			_add_puppet(who)
		_puppets[id].pose(from.characters.get(id, who), who, blend, delta)
	for id: int in _puppets.keys():
		if not to.characters.has(id):
			_puppets[id].queue_free()
			_puppets.erase(id)
	for id: int in to.things:
		var thing: NetProtocol.Thing = to.things[id]
		if not _specs.has(id):
			continue
		if not _things.has(id):
			_add_thing(id, thing.pose.origin)
		if _things.has(id):
			NetThings.show(_things[id], _specs[id], from.things.get(id, thing), thing, blend, delta)
	for id: int in _things.keys():
		if not to.things.has(id) and NetThings.moves(_specs[id]):
			_drop_thing(id)
	_countdown.hide()
	for id: int in _puppets:
		var who: NetProtocol.Character = to.characters[id]
		var held: NetPuppet = _puppets.get(who.holds)
		var thing: Node3D = _things.get(who.holds)
		_puppets[id].grip(held.parts[clampi(who.holds_part, 0, NetProtocol.PARTS - 1)] if is_instance_valid(held) else thing as RigidBody3D)
		if thing is GameFlag and to.things[who.holds].mark:
			_countdown.show()
			_countdown.text = str(to.things[who.holds].value)
			_countdown.modulate = _puppets[id].body_color.lightened(0.45)
			_countdown.global_position = thing.global_position + Vector3.UP * KeepAwayMode.COUNTDOWN_HEIGHT
		if _badges.has(id):
			_show_badge(_puppets[id], _badges[id])


func _add_thing(id: int, at: Vector3) -> void:
	var node: Node3D = NetThings.build(_specs[id])
	if node == null:
		return
	node.position = at
	_world.add_child(node)
	NetThings.settle(node, _specs[id])
	_things[id] = node


func _drop_thing(id: int) -> void:
	if is_instance_valid(_things.get(id)):
		_things[id].queue_free()
	_things.erase(id)
	_specs.erase(id)


func _node_of(id: int) -> Node3D:
	var node: Variant = _puppets.get(id, _things.get(id))
	return node if is_instance_valid(node) else null


## The place or lap over a runner of the race.
func _show_badge(puppet: NetPuppet, text: String) -> void:
	var badge: RaceBadge = puppet.get_node_or_null(^"RaceBadge") as RaceBadge
	if badge == null:
		badge = RaceBadge.new()
		badge.name = "RaceBadge"
		badge.position = Vector3.UP * RaceMode.LABEL_HEIGHT
		puppet.add_child(badge)
	if badge.text != text:
		badge.show_text(text)


func _add_puppet(who: NetProtocol.Character) -> void:
	var info: Dictionary = _roster.get(who.member, {}) if who.member > 0 else _specs[who.id]
	var entry: CharacterEntry = ContentCatalog.character(StringName(str(info.get("character", ""))))
	var look: PackedScene = load(ModelQuality.path(entry.model_path)) as PackedScene if entry != null else null
	var puppet: NetPuppet = NetPuppet.create(look, _mirror.teams.team_color(int(info["team"])) if info.has("team") else info.get("color", Color.WHITE))
	puppet.position = who.poses[NetProtocol.TORSO].origin
	_world.add_child(puppet)
	_puppets[who.id] = puppet
	if _mirror.active_rule().teams() > 1:
		GameSession.add_ring(puppet)
	var member: TeamManager.Member = _mirror.teams.member(who.member)
	EventBus.publish_character_spawned(puppet, member.seat if member != null else 0)
	if member == null or member.is_bot():
		_camera.remove_target(puppet)  # As in a local match, the camera follows people.
	if member != null and who.flags & NetProtocol.DEAD == 0:
		_mirror.teams.bind_actor(member, puppet)
		_mirror.member_spawned.emit(member, puppet)


## Happenings go out on this machine's EventBus, where sound, effects and the camera listen as in a local match.
func _play(kind: NetProtocol.Event, values: Array) -> void:
	var who: NetPuppet = _puppets.get(int(values[0])) if not values.is_empty() and values[0] is int else null
	match kind:
		NetProtocol.Event.EXPLOSION:
			EventBus.publish_explosion(values[0], values[1])
		NetProtocol.Event.DAMAGE:
			if is_instance_valid(who):
				var cause: Node3D = _puppets.get(int(values[3]))
				EventBus.entity_damaged.emit(who, float(values[1]), float(values[2]), cause, StringName(str(values[4])))
		NetProtocol.Event.PUNCH:
			EventBus.publish_punch(who)
		NetProtocol.Event.JUMP:
			EventBus.publish_jump(who)
		NetProtocol.Event.LAND:
			EventBus.publish_landing(who, values[1])
		NetProtocol.Event.THROW:
			EventBus.publish_throw(who, _node_of(int(values[1])), values[2])
		NetProtocol.Event.DIED:
			EventBus.publish_character_died(who, _puppets.get(int(values[1])))
		NetProtocol.Event.ROUND_START:
			EventBus.publish_round_start(values[0])
		NetProtocol.Event.ROUND_END:
			var winners: Array[int] = []
			winners.assign(values[0])
			EventBus.publish_round_end(winners)
		NetProtocol.Event.THING:
			var id: int = int(values[0])
			if _things.has(id):
				_drop_thing(id)
			_specs[id] = values[1]
			if not NetThings.moves(_specs[id]):
				_add_thing(id, Vector3.ZERO)
		NetProtocol.Event.GONE:
			_drop_thing(int(values[0]))
		NetProtocol.Event.BADGE:
			_badges[int(values[0])] = str(values[1])
		NetProtocol.Event.LINE:
			_mirror.told.line = str(values[0])
		NetProtocol.Event.TARGETS:
			_mirror.told.marks.clear()
			for pair: Array in values:
				_mirror.told.marks[int(pair[0])] = pair[1]
		NetProtocol.Event.TRAIN:
			if is_instance_valid(_rail):
				_rail.warn_as_told(int(values[0]), float(values[1]), float(values[2]))
		NetProtocol.Event.PICKUP:
			EventBus.publish_powerup_pickup(who, StringName(str(values[1])))
		NetProtocol.Event.FROZEN:
			EventBus.publish_frozen(who, float(values[1]))
		NetProtocol.Event.SHATTERED:
			EventBus.publish_shattered(who)
		NetProtocol.Event.GOAL:
			EventBus.publish_goal_entry(int(values[0]), _node_of(int(values[1])))
		NetProtocol.Event.FELL:
			EventBus.publish_entity_fell_out(who)
		NetProtocol.Event.TAKEN_OVER:
			var left_one: TeamManager.Member = _mirror.teams.member(int(values[0]))
			if left_one != null:
				left_one.seat = 0
				if left_one.actor() != null:
					_camera.remove_target(left_one.actor())


# ---- the view ----------------------------------------------------------------------------------------------

func _start(what: Dictionary) -> void:
	var game: Dictionary = what["game"]
	var arena: StringName = StringName(str(game["arena"]))
	var rule: GameModeRule = PlaylistManager.build_rule(game) if str(game["mode"]).begins_with("res://config/") else null
	if rule == null or not ArenaRegistry.MAPS.has(arena):
		_say("這個版本不能玩這場比賽，請更新遊戲")
		return
	_clear_match()
	_banner.hide()
	_registry.switch_arena(arena)
	if is_instance_valid(_rail):
		_rail.clear()
	NetThings.warm()
	_mirror = NetMirror.new()
	_mirror.rule = rule
	_mirror.told.find = _node_of
	_mirror.teams.looks.assign(what.get("looks", []))
	_mirror.teams.configure(rule)
	for item: Dictionary in what["roster"]:
		_roster[int(item["member"])] = item
		var member: TeamManager.Member = _mirror.teams.add_member(int(item["seat"]), null, int(item["team"]))
		if int(item["seat"]) > 0:
			_hud.names[member.seat] = str(item["name"])
	_world.add_child(_mirror)
	_hud.visible = true
	_hud.bind(_mirror)


## Everyone's place after a game. The host may go on at once, else it goes on by itself.
func _show_places(what: Dictionary) -> void:
	if is_instance_valid(_pause):
		_pause.queue_free()
	if is_instance_valid(_places):
		_places.queue_free()
	_hud.visible = false
	_places = (load("res://scenes/ui/podium_results.tscn") as PackedScene).instantiate() as PodiumResults
	_places.continued.connect(func() -> void: service.send({"do": "next"}))
	_places.chose.connect(func(id: StringName) -> void:
		if id == &"leave":
			left.emit()
		else:
			service.send({"do": String(id)}))
	_ui.add_child(_places)
	_places.offer(&"leave", "離開房間")
	_places.name_continue(str(what.get("next", "")))
	if not service.is_host():
		_places.hide_continue()
	else:
		if bool(what.get("back", false)):
			_places.offer(&"back", "回到房間")
		if bool(what.get("again", false)):
			_places.offer(&"again", "再玩一次")
	var places: Array[Dictionary] = []
	for item: Dictionary in what.get("places", []):
		var entry: CharacterEntry = ContentCatalog.character(StringName(str(item.get("character", ""))))
		item["model"] = entry.model_path if entry != null else ""
		places.append(item)
	var lines: PackedStringArray = []
	if not str(what.get("note", "")).is_empty():
		lines.append(str(what["note"]))
	lines.append("%d 秒後%s" % [int(what.get("seconds", 0)), str(what.get("next", ""))])
	_places.show_results(str(what.get("title", "")), places, "，".join(lines))


func _clear_match() -> void:
	if is_instance_valid(_places):
		_places.queue_free()
	_states.clear()
	_events.clear()
	_roster.clear()
	_ahead = -INF
	_uneven = 0.0
	_gap = 0.0
	_shown = -1.0
	for node: Variant in _puppets.values() + _things.values():
		if is_instance_valid(node):
			(node as Node).queue_free()
	_puppets.clear()
	_things.clear()
	_specs.clear()
	_badges.clear()
	_countdown.hide()
	_hud.bind(null)
	if is_instance_valid(_mirror):
		_mirror.queue_free()
	_mirror = null


func _say(text: String) -> void:
	_banner.text = text
	_banner.show()
	_notice_left = 0.0


func _note(text: String) -> void:
	_say(text)
	_notice_left = 3.0


func _build_view() -> void:
	var world: WorldEnvironment = WorldEnvironment.new()
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_COLOR
	_environment.background_color = Color(0.55, 0.68, 0.82)
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_color = Color(0.7, 0.7, 0.75)
	world.environment = _environment
	add_child(world)
	_sun = DirectionalLight3D.new()
	_sun.rotation_degrees = Vector3(-55, -30, 0)
	add_child(_sun)
	_camera = GroupCamera.new()
	add_child(_camera)
	_camera.make_current()
	var juice: JuiceDirector = JuiceDirector.new()
	juice.camera = _camera
	# Slow motion would only slow this screen while the server plays on.
	juice.finisher_enabled = false
	add_child(juice)
	add_child(VfxPool.new())
	add_child(HitFeedback.new())
	add_child(AudioManager.new())
	_music = MusicManager.new()
	add_child(_music)
	_hud = (load("res://scenes/ui/hud_in_game.tscn") as PackedScene).instantiate() as HudInGame
	_hud.camera = _camera
	add_child(_hud)
	_registry = ArenaRegistry.new()
	_registry.arena_changed.connect(_on_arena)
	add_child(_registry)
	_world = Node3D.new()
	add_child(_world)
	_countdown = KeepAwayMode.make_countdown()
	_world.add_child(_countdown)
	var layer: CanvasLayer = CanvasLayer.new()
	layer.layer = 6
	add_child(layer)
	_banner = Label.new()
	_banner.set_anchors_preset(Control.PRESET_CENTER)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	HudStyle.ribbon(_banner, 40)
	layer.add_child(_banner)
	_ui = CanvasLayer.new()
	_ui.layer = 15
	add_child(_ui)


func _on_arena(id: StringName, map: Node3D) -> void:
	_camera.arena = map
	_music.set_arena(id)
	_rail = null
	for zone: Node in get_tree().get_nodes_in_group(&"ai_avoid"):
		if zone is RailLine and map.is_ancestor_of(zone):
			_rail = zone as RailLine
			_rail.follow()
	var look: ArenaLook = ArenaLook.of(id)
	if look != null:
		look.apply(_environment, _sun)
	_camera.snap()
