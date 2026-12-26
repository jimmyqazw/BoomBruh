extends "res://tests/net_probe.gd"
## How smoothly the own character is drawn online (T-738). The one with --make is measured; the other stands, or walks
## at it with --chase. `--walk` picks how it moves: square (runs every other round), run (always runs), slow (never),
## tap (run button on and off), stops (runs and stands), weave (the stick turns all the time), jump (runs and jumps).
##   server: net_feel_server.tscn -- --port= --case=alone|near|flag|hurt
## With --both=true the other walks in the same way, and "other jerks" tells how smoothly it is drawn.
##   both:   net_feel.tscn -- --port= --code-file= --report= --seconds= [--make] [--walk=] [--chase=true] [--fists=true] [--stall=<ms>] [--lag= --jitter= --loss=]
## RESULT: jerks, pictures in which the speed on the screen leaps by more than 2.5 m/s; pulled, metres a minute the
## character was moved to where the server has it; back, pictures in which it goes against the stick.

const LEAP: float = 2.5

var _play_time: float = 0.0
var _way: Vector2 = Vector2.ZERO
var _way_since: float = 0.0
var _drawn_was: Vector3 = Vector3.INF
var _speed_was: Vector3 = Vector3.INF
var _drawn: int = 0
var _behind_count: int = 0
var _back_count: int = 0
var _jerks: int = 0
var _holding: int = 0
var _hops: float = 0.0
var _others_at: Vector3 = Vector3.INF
var _others_speed: Vector3 = Vector3.INF
var _others_jerks: int = 0
var _next_stall: float = 3.0
## The other one, as drawn for the step the server will be at when a press made now gets there: step -> place; and how
## far that was from the truth (m), for those drawn where they are by now, within reach of a punch or nearly.
var _aimed: Dictionary[int, Vector3] = {}
var _aim_off: PackedFloat32Array = []


func state_taken(state: NetProtocol.State) -> void:
	super(state)
	for id: int in state.characters:
		if _aimed.has(state.tick) and is_instance_valid(_puppets.get(id)) and _puppets[id] != _own_puppet():
			var off: Vector3 = _aimed[state.tick] - state.characters[id].poses[NetProtocol.TORSO].origin
			_aim_off.append(Vector2(off.x, off.z).length())


func _note_aim() -> void:
	for puppet: NetPuppet in _puppets.values():
		if puppet != _own_puppet() and _lead.sees_now() and puppet.torso().global_position.distance_to(_own_puppet().torso().global_position) < 1.6:
			_aimed[_lead._step + _lead._between] = puppet.torso().global_position


func _physics_process(delta: float) -> void:
	super(delta)
	if _mirror == null or _mirror.state != MatchDirector.State.PLAYING or _own_puppet() == null:
		return
	_play_time += delta
	var at: Vector3 = _own_puppet().torso().global_position
	if NetProtocol.argument("make") != "true" and NetProtocol.argument("both") != "true":
		var to: Vector3 = Vector3.ZERO
		for puppet: NetPuppet in _puppets.values() if NetProtocol.argument("chase") == "true" else []:
			to = puppet.torso().global_position - at if puppet != _own_puppet() else to
		_pilot.set_move(Vector2(to.x, to.z).limit_length(1.0))
		_pilot.set_run(0.0)
		return
	var how: String = NetProtocol.argument("walk", "square")
	var way: Vector2 = [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP][int(_play_time / 0.8) % 4]
	var run: float = 1.0 if how != "slow" else 0.0
	match how:
		"square":
			run = 1.0 if int(_play_time / 3.2) % 2 == 0 else 0.0
		"tap":
			run = 1.0 if fmod(_play_time, 0.7) < 0.35 else 0.0
		"stops":
			way = way if fmod(_play_time, 0.8) < 0.5 else Vector2.ZERO
		"weave":
			way = Vector2.RIGHT.rotated(_play_time * 2.2 + sin(_play_time * 5.0))
		"jump":
			if _play_time > _hops:
				_hops = _play_time + 0.9
				_pilot.press(ControlSource.JUMP)
	# Stays on the pitch.
	if Vector2(at.x / 9.0, at.z / 4.5).length() > 1.0:
		way = -Vector2(at.x, at.z).normalized()
	if way.distance_to(_way) > 0.3:
		_way = way
		_way_since = 0.0
	_way_since += delta
	_pilot.set_move(way)
	_pilot.set_run(run)


func _process(delta: float) -> void:
	super(delta)
	var stall: float = NetProtocol.argument("stall", "0").to_float()
	if stall > 0.0 and _play_time > _next_stall:
		_next_stall = _play_time + 2.0
		OS.delay_msec(int(stall))
	if NetProtocol.argument("make") != "true" or _mirror == null or _own_puppet() == null or _play_time < 2.0 or delta < 0.001:
		return
	_note_aim()
	for puppet: NetPuppet in _puppets.values():
		if puppet == _own_puppet():
			continue
		var there: Vector3 = puppet.torso().global_position
		var fast: Vector3 = (there - _others_at) / delta if _others_at != Vector3.INF and there.distance_to(_others_at) < 1.5 else Vector3.INF
		fast.y = 0.0
		if fast.is_finite() and _others_speed.is_finite():
			_others_jerks += int(fast.distance_to(_others_speed) > LEAP)
		_others_at = there
		_others_speed = fast
	var at: Vector3 = _own_puppet().torso().global_position
	if _own_puppet().dead or (_drawn_was != Vector3.INF and at.distance_to(_drawn_was) > 1.5):
		_drawn_was = Vector3.INF
		_speed_was = Vector3.INF
		return
	if _drawn_was != Vector3.INF:
		_drawn += 1
		_behind_count += int(_lead.weight < 1.0)
		var who: NetProtocol.Character = _states[-1].characters.get(_puppets.find_key(_own_puppet()))
		_holding += int(who != null and who.holds != 0)
		var speed: Vector3 = (at - _drawn_was) / delta
		speed.y = 0.0
		_back_count += int(_way_since > 0.4 and _way != Vector2.ZERO and Vector2(speed.x, speed.z).dot(_way) < -0.3)
		if _speed_was != Vector3.INF:
			if speed.distance_to(_speed_was) > LEAP:
				_jerks += 1
				if NetProtocol.argument("tell") == "true":
					print("JERK %.2f by %.1f delta %.4f slip %.2f holds %d item %d weight %.2f ghost %s gas %.2f" % [_play_time, speed.distance_to(_speed_was), delta, _lead._slip.length(), who.holds, _lead.item_id, _lead.weight, _lead.ghost.velocity.snappedf(0.1), _lead.ghost.run_gas])
		_speed_was = speed
	_drawn_was = at


func _finish() -> void:
	if NetProtocol.argument("make") == "true":
		var errors: PackedFloat32Array = _lead.errors.duplicate()
		errors.sort()
		var most: int = errors.size() - 1
		_aim_off.sort()
		print("AIM off %.2f m in the middle, %.2f at 90 %% (%d) | punches %d, hits given or taken %d" % [_aim_off[_aim_off.size() / 2] if not _aim_off.is_empty() else -1.0, _aim_off[int(_aim_off.size() * 0.9)] if not _aim_off.is_empty() else -1.0, _aim_off.size(), _punches, _damage.size()])
		var minutes: float = maxf(_play_time, 0.1) / 60.0
		print("RESULT jerks %.1f/s | other %.1f/s | trip %.0f ms, behind %.0f (needs %.0f) | pulled %.0f m/min | off %.3f m, 95%% %.3f | taken back %.0f/min | pushes %d | not ahead %d%% | back %.1f%% | holds %d%% | %d pictures" % [_jerks / _play_time, _others_jerks / _play_time, latency() * 1000.0, _behind * 1000.0, _uneven * 1000.0 + 30.0, _lead.pulled / minutes,
			errors[most / 2] if most >= 0 else -1.0, errors[int(most * 0.95)] if most >= 0 else -1.0, _lead.losses / minutes, _lead.pushes, 100 * _behind_count / maxi(_drawn, 1), 100.0 * _back_count / maxi(_drawn, 1), 100 * _holding / maxi(_drawn, 1), _drawn])
	super()
