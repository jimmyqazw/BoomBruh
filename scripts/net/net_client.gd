class_name NetClient
extends Node3D
## One player's end of an online match (T-905): sends the buttons, shows what the server says. No physics here.
## Made by MainMenu when an online room starts (T-723) and kept for the whole series; `service` holds the line.
##
## What is drawn lies a little in the past, between two states that have both arrived, so motion stays smooth. A state
## that is lost or late is bridged by going on as before for a moment (T-730), so one of them does not delay the rest.
## The own character is ahead of that (NetLead).
## How far is measured from how unevenly the states come in. Every picture is placed anew, whatever the physics does.
##
## A press shows on the own character at once (T-729): sound, arm and trunk. The server alone still decides whether it
## counts and what it hits; its own word for the same press is then not shown a second time.

## The player wants out of the room.
signal left

const MIN_BEHIND: float = 0.03
const MAX_BEHIND: float = 0.25
const TICK: float = 1.0 / 120.0
## A stick that moved this much is told at once instead of with the next regular command.
const STICK_MOVED: float = 0.1
## How far the newest state is gone on from, in seconds, and how fast the jerk after a wrong guess fades (1/s).
const STRETCH: float = 0.05
const SLIP_FADE: float = 18.0
## States remembered for how unevenly they come, and the share of them that must come in time.
const LATE_COUNT: int = 120
const IN_TIME: float = 0.9
## Something thrown was shown in the hands, ahead of the server's picture: fades into that (1/s).
const CARRY_FADE: float = 10.0
## How long after the expected answer a press shown early still waits for it.
const ANSWER_SLACK: float = 0.2
## A bomb pulled out here waits longer: its description must arrive, and may have to be sent twice.
const BOMB_SLACK: float = 0.4
## Silence after which the own character no longer goes on alone, and after which the player is told.
const QUIET: float = 0.5
const TELL_QUIET: float = 2.0
## A blast this close to the own character (beyond its radius) is shown the moment it is known.
const BLAST_NEAR: float = 1.0
const FEEL: FeelConfig = preload("res://config/feel_config.tres")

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
## How late the last states came, next to the one that took the shortest way.
var _late: PackedFloat32Array = []
var _uneven: float = 0.0
## The two states a guess went on from, while one is shown, and what is left of each jerk after one.
var _guessed: Array[NetProtocol.State] = []
var _slips: Dictionary[int, Vector3] = {}
var _carried: Dictionary[int, Vector3] = {}
var _lead: NetLead = NetLead.new()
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
## What was shown early and not yet answered: NetProtocol.Event -> until when each one waits.
var _early: Dictionary[int, Array] = {}
## Bombs that went off a moment before the picture has them gone -> until when they are hidden.
var _burst: Dictionary[int, float] = {}
## When the last state came.
var _heard: float = 0.0
var _punch_ready: float = 0.0
var _jump_ready: float = 0.0
## What the hands will hold when the server has caught up, while that is still on its way.
var _will_hold: bool = false
var _will_hold_until: float = 0.0
var _audio: AudioManager
var _latency: LatencyLabel


static func create(what: NetRoomService) -> NetClient:
	var view: NetClient = NetClient.new()
	view.name = "NetClient"
	view.service = what
	return view


func _ready() -> void:
	process_physics_priority = -50
	process_priority = -50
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
		_show_press(action)


## The own character, null while it has none.
func _own_puppet() -> NetPuppet:
	if _mirror == null:
		return null
	for member: TeamManager.Member in _mirror.teams.members:
		if member.seat == seat and seat > 0:
			return member.actor() as NetPuppet
	return null


## Only what the server will most likely allow, going by the newest state there is.
func _show_press(action: StringName) -> void:
	var me: NetPuppet = _own_puppet()
	var who: NetProtocol.Character = _states[-1].characters.get(_puppets.find_key(me)) if is_instance_valid(me) and not _states.is_empty() else null
	if who == null or who.flags & (NetProtocol.DEAD | NetProtocol.FROZEN | NetProtocol.OUT) != 0:
		return
	var rule: GameModeRule = _mirror.active_rule()
	if (action == ControlSource.PUNCH and not rule.allow_punch) or (action == ControlSource.BOMB and not rule.allow_bombs) or (action == ControlSource.GRAB and not rule.allow_grab):
		return
	var time: float = now()
	var wait: float = latency() + _behind
	var holds: bool = _will_hold if time < _will_hold_until else who.holds != 0
	if _lead.leads() and _lead.in_hands() != null:
		holds = true
	if action == ControlSource.JUMP:
		var jumps: bool = _lead.ghost.legs.jump() if _lead.leads() else who.flags & NetProtocol.FOOTING != 0
		if jumps and time >= _jump_ready:
			_jump_ready = time + FEEL.jump_cooldown
			_expect(NetProtocol.Event.JUMP, time + wait)
			EventBus.publish_jump(me)
			if not _lead.leads():
				me.duck_down(wait)
	elif holds:
		_will_hold = false
		_will_hold_until = time + wait
		_expect(NetProtocol.Event.THROW, time + wait)
		var toss: NetToss = _lead.throw(action != ControlSource.BOMB and source.is_held(ControlSource.BOMB), time + wait + BOMB_SLACK)
		if toss != null:
			EventBus.publish_throw(me, toss.node, toss.body.linear_velocity)
			return
		_audio.play(&"throw", me.torso().global_position)
		me.duck_down(wait)
	elif action == ControlSource.BOMB:
		_will_hold = true
		_will_hold_until = time + wait
		_pull_bomb(time + wait + BOMB_SLACK)
	elif action == ControlSource.GRAB:
		if _lead.leads():
			_lead.ghost.start_pickup()
		else:
			me.throw_out(Vector2.ONE, wait)
	elif action == ControlSource.PUNCH and time >= _punch_ready:
		_punch_ready = time + (me.get_node(^"Status") as StatusComponent).punch_cooldown(FEEL.punch_cooldown_seconds)
		_expect(NetProtocol.Event.PUNCH, time + wait)
		var turn: float = _turn_rate(_puppets.find_key(me))
		var right: bool = NetProtocol.punch_hand(_command.presses) > 0 if absf(turn) < SpazBody.TURN_PICKS_HAND else turn > 0.0
		if _lead.leads():
			_lead.ghost.punch_hand = NetProtocol.punch_hand(_command.presses)
			if _lead.ghost.punch():
				me.swing(_lead.ghost.punches_right())
				EventBus.publish_punch(me)
				return
		me.swing(right)
		EventBus.publish_punch(me)
		me.throw_out(Vector2(0.0, 1.0) if right else Vector2(1.0, 0.0), wait + NetPuppet.ARM_FOLLOWS)


## The bomb is in the hands at once, if the server will have one for them.
func _pull_bomb(until: float) -> void:
	var newest: NetProtocol.State = _states[-1]
	var left: int = newest.hand & 7
	for toss: NetToss in _lead.tosses:
		left -= int(toss.id == 0 or not newest.things.has(toss.id))
	var toss: NetToss = _lead.pull(mini(newest.hand >> 3 & 7, NetThings.BOMBS.size() - 1), until) if left > 0 else null
	if toss == null:
		return
	toss.node = NetBomb.create(NetThings.BOMBS[toss.look])
	toss.node.position = toss.body.global_position
	_world.add_child(toss.node)


## How fast the trunk turned between the last two states (radians a second, as angular_velocity.y).
func _turn_rate(id: int) -> float:
	if _states.size() < 2 or not _states[-2].characters.has(id) or not _states[-1].characters.has(id):
		return 0.0
	var a: Vector3 = _states[-2].characters[id].poses[NetProtocol.TORSO].basis.z
	var b: Vector3 = _states[-1].characters[id].poses[NetProtocol.TORSO].basis.z
	return angle_difference(atan2(a.x, a.z), atan2(b.x, b.z)) / maxf((_states[-1].tick - _states[-2].tick) * TICK, TICK)


func _expect(kind: NetProtocol.Event, at: float) -> void:
	if not _early.has(kind):
		_early[kind] = []
	_early[kind].append(at + ANSWER_SLACK)


## Whether the server's word is for a press already shown.
func _shown_before(kind: NetProtocol.Event, who: NetPuppet) -> bool:
	if not _early.has(kind) or not is_instance_valid(who) or who != _own_puppet():
		return false
	while not _early[kind].is_empty() and float(_early[kind][0]) < now():
		_early[kind].pop_front()
	return _early[kind].pop_front() != null


## Seconds from sending a command until a state that has used it is here: the middle of the last half second, or
## longer while the server is silent. 0 before the first answer.
func latency() -> float:
	if round_trips.is_empty():
		return 0.0
	var last: PackedFloat32Array = round_trips.slice(-20)
	last.sort()
	var out: float = last[last.size() / 2]
	for at: float in _sent_at.values():
		return maxf(out, now() - at)
	return out


## The stick or a held button is no longer as the server was told.
func _moved() -> bool:
	if _busy():
		return false
	var held: int = 0
	for i: int in NetProtocol.BUTTONS.size():
		held |= int(source.is_held(NetProtocol.BUTTONS[i])) << i
	return held != _command.held or source.move_vector().distance_to(_command.move) > STICK_MOVED or absf(source.run_strength() - _command.run) > STICK_MOVED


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
	_lead.sent(_command.number, Engine.is_in_physics_frame())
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
	_lead.step(_own_puppet(), source, _busy())
	_lead.block(_puppets)
	if _count % NetProtocol.INPUT_EVERY == 0 or _moved():
		_send_command()
	if _notice_left > 0.0:
		_notice_left -= delta
		if _notice_left <= 0.0:
			_banner.hide()


func _process(delta: float) -> void:
	_show(delta)
	_mind_silence()
	if _latency != null:
		_latency.show_seconds(latency() if _mirror != null and not _states.is_empty() else 0.0)


## Nothing from the server: the line may come back, so the player waits and is told why (T-731).
func _mind_silence() -> void:
	if _mirror == null or _states.is_empty() or is_instance_valid(_places):
		return
	var quiet: float = now() - _heard
	if quiet > QUIET:
		_lead.lose()
	if quiet > TELL_QUIET:
		_say("連線不穩，等待伺服器回應…")
		_notice_left = 0.3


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
			if _at_once(int(body[1]) as NetProtocol.Event, body[2]):
				_play(int(body[1]) as NetProtocol.Event, body[2])
			else:
				_events.append(body)
		NetProtocol.Kind.RESULT:
			_show_places(body)


## Hits the own player gives or takes, and blasts close by or of the own bombs, do not wait until the picture is as far
## (T-731): the flash and the sound come as soon as the server's word is here.
func _at_once(kind: NetProtocol.Event, values: Array) -> bool:
	var me: NetPuppet = _own_puppet()
	if _shown < 0.0 or not is_instance_valid(me) or _states.is_empty():
		return false
	if kind == NetProtocol.Event.DAMAGE:
		var who: Variant = _puppets.get(int(values[0]))
		return is_instance_valid(who) and (who == me or _puppets.get(int(values[3])) == me)
	if kind != NetProtocol.Event.EXPLOSION:
		return false
	var at: Vector3 = values[0]
	var bomb: int = _bomb_at(at)
	if me.torso().global_position.distance_to(at) > float(values[1]) + BLAST_NEAR and not _lead.tossed_ids.has(bomb):
		return false
	if bomb != 0:
		_burst[bomb] = now() + _behind + 0.15
		_things[bomb].visible = false
	return true


## The bomb that went off at `at`, by the newest state that still has one there (on the screen it may be elsewhere yet);
## 0 for none.
func _bomb_at(at: Vector3) -> int:
	for i: int in range(_states.size() - 1, -1, -1):
		var bomb: int = 0
		var least: float = 1.0
		for id: int in _states[i].things:
			var far: float = _states[i].things[id].pose.origin.distance_to(at)
			if far < least and _things.get(id) is NetBomb and not _burst.has(id):
				bomb = id
				least = far
		if bomb != 0:
			return bomb
	return 0


func _take_state(state: NetProtocol.State) -> void:
	if state == null or _mirror == null:
		return
	_heard = now()
	var at: int = _states.size()
	while at > 0 and _states[at - 1].tick >= state.tick:
		if _states[at - 1].tick == state.tick:
			return
		at -= 1
	_states.insert(at, state)
	var ahead: float = state.tick * TICK - now()
	_ahead = maxf(ahead, _ahead - 0.00002)
	_late.append(_ahead - ahead)
	if _late.size() > LATE_COUNT:
		_late.remove_at(0)
	var sorted: PackedFloat32Array = _late.duplicate()
	sorted.sort()
	_uneven = sorted[int((sorted.size() - 1) * IN_TIME)]
	if at == _states.size() - 1:
		var own: Variant = _puppets.find_key(_own_puppet())
		if own != null:
			_lead.take(state, own, source)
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
	var wanted: float = clampf(NetProtocol.STATE_EVERY * TICK + _uneven + 0.005, MIN_BEHIND, MAX_BEHIND)
	_behind = move_toward(_behind, wanted, passed * 0.1)
	var goal: float = time + _ahead - _behind
	var before: float = _shown
	if _shown < 0.0 or goal - _shown > 0.5:
		_shown = goal
	else:
		# Up to a tenth faster or slower, never backwards.
		_shown = maxf(_shown, minf(move_toward(_shown + passed, goal, passed * 0.1), _states[-1].tick * TICK + STRETCH))
	if is_instance_valid(_rail) and before >= 0.0:
		_rail.advance(_shown - before)
	while _states.size() > 2 and _states[1].tick * TICK <= _shown:
		_states.pop_front()
	var from: NetProtocol.State = _states[0]
	var to: NetProtocol.State = _states[1] if _states.size() > 1 else from
	var span: float = (to.tick - from.tick) * TICK
	var blend: float = clampf((_shown - from.tick * TICK) / span, 0.0, 1.0 + STRETCH / span) if span > 0.0 else 1.0
	if not _guessed.is_empty() and _guessed[1] != to:
		_note_slips(from, to, blend)
		_guessed.clear()
	if blend > 1.0:
		_guessed = [from, to]
	_place(from, to, blend, delta)
	_mirror.show_state(to)
	while not _events.is_empty() and int(_events[0][0]) * TICK <= _shown + TICK:
		var event: Array = _events.pop_front()
		_play(int(event[1]) as NetProtocol.Event, event[2])


## A guess was shown and the truth is here: how far off it was, for everyone.
func _note_slips(from: NetProtocol.State, to: NetProtocol.State, blend: float) -> void:
	var span: float = (_guessed[1].tick - _guessed[0].tick) * TICK
	var old: float = clampf((_shown - _guessed[0].tick * TICK) / span, 0.0, 1.0 + STRETCH / span)
	for id: int in to.characters:
		if from.characters.has(id) and _guessed[0].characters.has(id) and _guessed[1].characters.has(id):
			var was: Vector3 = _torso(_guessed[0], id).lerp(_torso(_guessed[1], id), old)
			var slip: Vector3 = was - _torso(from, id).lerp(_torso(to, id), blend) + _slips.get(id, Vector3.ZERO)
			_slips[id] = slip if slip.length() < 1.0 else Vector3.ZERO


static func _torso(state: NetProtocol.State, id: int) -> Vector3:
	return state.characters[id].poses[NetProtocol.TORSO].origin


func _place(from: NetProtocol.State, to: NetProtocol.State, blend: float, delta: float) -> void:
	for id: int in to.characters:
		var who: NetProtocol.Character = to.characters[id]
		if not is_instance_valid(_puppets.get(id)):
			if who.member == 0 and not _specs.has(id):
				continue  # An enemy whose looks have not come yet.
			_add_puppet(who)
		_puppets[id].pose(from.characters.get(id, who), who, blend, delta)
		if _slips.has(id):
			_slips[id] *= exp(-SLIP_FADE * delta)
			_puppets[id].slide(_slips[id])
			if _slips[id].length_squared() < 0.000001:
				_slips.erase(id)
	for id: int in _puppets.keys():
		if not to.characters.has(id):
			_puppets[id].queue_free()
			_puppets.erase(id)
			_slips.erase(id)
	var me: NetPuppet = _own_puppet()
	var mine: int = to.characters[_puppets.find_key(me)].holds if _puppets.find_key(me) != null else 0
	var along: Transform3D = _lead.dress(delta, mine != 0 and _lead.toss_of(mine) == null)
	var fall: float = _lead.landed()
	if fall > 0.0 and me != null:
		_expect(NetProtocol.Event.LAND, now() + latency() + _behind)
		EventBus.publish_landing(me, fall)
	for id: int in to.things:
		var thing: NetProtocol.Thing = to.things[id]
		if not _specs.has(id):
			continue
		if not _things.has(id) and str(_specs[id]["kind"]) == "bomb" and not _others_hold(to, id, me):
			var pulled: NetToss = _lead.waiting(int(_specs[id]["look"]))
			if pulled != null:
				_lead.adopt(pulled, id)
				_things[id] = pulled.node
		if not _things.has(id):
			_add_thing(id, thing.pose.origin)
		if _burst.has(id) and now() > _burst[id]:
			_burst.erase(id)   # another one went off next to it
			if _things.has(id):
				_things[id].visible = true
		if _things.has(id):
			NetThings.show(_things[id], _specs[id], from.things.get(id, thing), thing, blend, delta)
			if _lead.toss_of(id) == null:
				_carry_along(id, along, id == mine, delta)
			else:
				_carried.erase(id)
	for id: int in _things.keys():
		if not to.things.has(id) and NetThings.moves(_specs[id]):
			_drop_thing(id)
	if _things.get(mine) is NetBomb and (_will_hold or now() >= _will_hold_until):
		_lead.hold_known(mine, _things[mine], int(_specs[mine]["look"]))
	_lead.show_tosses(mine, _things, now(), delta)
	_countdown.hide()
	for id: int in _puppets:
		var who: NetProtocol.Character = to.characters[id]
		var held: NetPuppet = _puppets.get(who.holds)
		var thing: Node3D = _things.get(who.holds)
		_puppets[id].grip(held.parts[clampi(who.holds_part, 0, NetProtocol.PARTS - 1)] if is_instance_valid(held) else thing as RigidBody3D)
		if _puppets[id] == me:
			var toss: NetToss = _lead.in_hands()
			if toss != null and is_instance_valid(toss.node):
				me.grip(toss.node)
			elif _lead.toss_of(who.holds) != null and who.holds != 0:
				me.grip(null)
		if thing is GameFlag and to.things[who.holds].mark:
			_countdown.show()
			_countdown.text = str(to.things[who.holds].value)
			_countdown.modulate = _puppets[id].body_color.lightened(0.45)
			_countdown.global_position = thing.global_position + Vector3.UP * KeepAwayMode.COUNTDOWN_HEIGHT
		if _badges.has(id):
			_show_badge(_puppets[id], _badges[id])


func _others_hold(state: NetProtocol.State, id: int, me: NetPuppet) -> bool:
	for who: int in state.characters:
		if state.characters[who].holds == id and _puppets.get(who) != me:
			return true
	return false


## What the own character holds goes with it. Once let go, it slides over to where the server has it.
func _carry_along(id: int, along: Transform3D, held: bool, delta: float) -> void:
	var node: Node3D = _things[id]
	if held:
		var at: Vector3 = node.global_position
		node.global_transform = along * node.global_transform
		_carried[id] = node.global_position - at
	elif _carried.has(id):
		_carried[id] *= exp(-CARRY_FADE * delta)
		node.global_position += _carried[id]
		if _carried[id].length_squared() < 0.0001:
			_carried.erase(id)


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
	_carried.erase(id)
	_burst.erase(id)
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
			EventBus.publish_explosion(values[0], values[1], StringName(str(values[2])) if values.size() > 2 else &"")
		NetProtocol.Event.DAMAGE:
			if is_instance_valid(who):
				var cause: Node3D = _puppets.get(int(values[3]))
				EventBus.entity_damaged.emit(who, float(values[1]), float(values[2]), cause, StringName(str(values[4])))
		NetProtocol.Event.PUNCH:
			if _shown_before(kind, who):
				who.arm_answered(bool(values[1]))
			elif is_instance_valid(who):
				who.swing(bool(values[1]))
				EventBus.publish_punch(who)
		NetProtocol.Event.JUMP:
			if _shown_before(kind, who):
				who.duck_answered()
			else:
				EventBus.publish_jump(who)
		NetProtocol.Event.LAND:
			if not _shown_before(kind, who):
				EventBus.publish_landing(who, values[1])
		NetProtocol.Event.THROW:
			var heard: bool = _shown_before(kind, who)
			if heard:
				who.duck_answered()
			if heard and _lead.tossed_ids.has(int(values[1])):
				return
			# The flying thing still gets its trail.
			_audio.enabled = not heard
			EventBus.publish_throw(who, _node_of(int(values[1])), values[2])
			_audio.enabled = true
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
		_rehearse(item)
	_world.add_child(_mirror)
	_hud.visible = true
	_hud.bind(_mirror)


## Joins a character's looks while the arena is being loaded, not when it comes in (T-731).
func _rehearse(info: Dictionary) -> void:
	var entry: CharacterEntry = ContentCatalog.character(StringName(str(info.get("character", ""))))
	if entry == null:
		return
	var puppet: NetPuppet = NetPuppet.create(load(ModelQuality.path(entry.model_path)) as PackedScene, Color.WHITE)
	puppet.position = Vector3.DOWN * 500.0
	_world.add_child(puppet)
	puppet.queue_free()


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
	_late.clear()
	_guessed.clear()
	_slips.clear()
	_carried.clear()
	_burst.clear()
	_lead.clear()
	_shown = -1.0
	_early.clear()
	_will_hold_until = 0.0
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
	_audio = AudioManager.new()
	add_child(_audio)
	_music = MusicManager.new()
	add_child(_music)
	_hud = (load("res://scenes/ui/hud_in_game.tscn") as PackedScene).instantiate() as HudInGame
	_hud.camera = _camera
	add_child(_hud)
	_registry = ArenaRegistry.new()
	_registry.arena_changed.connect(_on_arena)
	add_child(_registry)
	_lead.name = "Lead"
	add_child(_lead)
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
	_latency = LatencyLabel.new()
	layer.add_child(_latency)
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
