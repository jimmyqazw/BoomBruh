class_name NetMeter
extends RefCounted
## How one online game looked and felt on this screen (T-741): the client_match row of docs/net_metrics/. NetClient
## tells it what happens. What counts as a jerk is the same as in tests/net_feel.gd, so its numbers compare.

## Speed on the screen leaping by more than this between two pictures (m/s), and a place farther off than this (m) is
## another life or a new start.
const LEAP: float = 2.5
const ELSEWHERE: float = 1.5
## Somebody this near (m): a fight.
const FIGHT: float = 2.4
const HITCH: float = 0.05
const BIG: float = 0.5
const GAP: float = 0.5
const LOOK_EVERY: float = 0.25
## How often the server gets the numbers so far, in case this player is suddenly gone.
const TELL_EVERY: float = 10.0
const LONGEST: int = 250


class Seen extends RefCounted:
	var body: int = 0
	var at: Vector3 = Vector3.INF
	var speed: Vector3 = Vector3.INF

	## Whether the speed leapt since the last picture.
	func jerks(who: NetPuppet, delta: float) -> bool:
		var now: Vector3 = who.torso().global_position
		if body != who.get_instance_id() or who.dead or not now.is_finite() or now.distance_to(at) > NetMeter.ELSEWHERE:
			body = who.get_instance_id()
			at = Vector3.INF if who.dead else now
			speed = Vector3.INF
			return false
		var fast: Vector3 = (now - at) / delta
		fast.y = 0.0
		var leapt: bool = speed.is_finite() and fast.distance_to(speed) > NetMeter.LEAP
		at = now
		speed = fast
		return leapt


var guesses: int = 0
var wrong: int = 0
## A blow throws the character about as well, and that is no fault of the line: to be held against the jerks.
var hits_taken: int = 0
var _on: bool = false
var _number: int = 0
var _started: float = 0.0
var _load: float = -1.0
var _late: float = 0.0
var _played: float = 0.0
var _shown_for: float = 0.0
var _pictures: int = 0
var _hitches: int = 0
var _lengths: PackedInt32Array = []
var _fight: float = 0.0
var _jerks_run: int = 0
var _jerks_fight: int = 0
var _others: int = 0
var _seen: Dictionary[int, Seen] = {}
var _felt: PackedFloat32Array = []
var _trips: PackedFloat32Array = []
var _behinds: PackedFloat32Array = []
var _up: float = 0.0
var _down: float = 0.0
var _events: PackedFloat32Array = []
var _errors: PackedFloat32Array = []
var _errors_read: int = 0
var _is_off: bool = false
var _big: int = 0
var _gaps: int = 0
var _look_left: float = 0.0
var _tell_left: float = TELL_EVERY


func is_on() -> bool:
	return _on


## A game was announced; nothing of it is loaded yet. `errors_so_far`: NetLead's, which go on over all games.
func start(time: float, errors_so_far: int) -> void:
	_on = NetReport.is_on()
	_number = NetReport.next_number() if _on else 0
	_started = time
	_errors_read = errors_so_far


## The first picture of it: whether the game was already running then.
func shown(time: float, running: bool) -> void:
	if _load < 0.0:
		_load = time - _started
		_late = maxf(_load - NetServer.COUNTDOWN, 0.0) if running else 0.0


## After every picture while the game runs.
func picture(delta: float, own: NetPuppet, puppets: Array, late: Callable) -> void:
	if not _on or delta <= 0.0:
		return
	_pictures += 1
	_shown_for += delta
	_hitches += int(delta > HITCH)
	if _lengths.is_empty():
		_lengths.resize(LONGEST + 1)
	_lengths[clampi(roundi(delta * 1000.0), 0, LONGEST)] += 1
	var here: Dictionary[int, bool] = {}
	var near: float = INF
	var alive: bool = is_instance_valid(own) and not own.dead
	for who: NetPuppet in puppets:
		if not is_instance_valid(who) or who.is_queued_for_deletion():
			continue
		var id: int = who.get_instance_id()
		here[id] = true
		if not _seen.has(id):
			_seen[id] = Seen.new()
		if who != own:
			_others += int(_seen[id].jerks(who, maxf(delta, 0.001)))
			if alive and not who.dead:
				near = minf(near, who.torso().global_position.distance_to(own.torso().global_position))
	if alive:
		_played += delta
		_fight += delta if near <= FIGHT else 0.0
		if _seen[own.get_instance_id()].jerks(own, maxf(delta, 0.001)):
			if near <= FIGHT:
				_jerks_fight += 1
			else:
				_jerks_run += 1
	for id: int in _seen.keys():
		if not here.has(id):
			_seen.erase(id)
	_look_left -= delta
	if _look_left <= 0.0:
		_look_left = LOOK_EVERY
		var now: Dictionary = late.call()
		if float(now["felt"]) > 0.0:
			_felt.append(float(now["felt"]) * 1000.0)
		if float(now["trip"]) > 0.0:
			_trips.append(float(now["trip"]) * 1000.0)
		_behinds.append(float(now["behind"]) * 1000.0)
		_up += float(now["up"])
		_down += float(now["down"])
		_read_errors(now["errors"])
	_tell_left -= delta
	if _tell_left <= 0.0:
		_tell_left = TELL_EVERY
		tell(false)


func _read_errors(all: PackedFloat32Array) -> void:
	for i: int in range(_errors_read, all.size()):
		_errors.append(all[i])
		_big += int(all[i] > BIG and not _is_off)
		_is_off = all[i] > BIG
	_errors_read = all.size()


## The server's word about something came `seconds` after the picture had passed it.
func event_came(seconds: float) -> void:
	if _on:
		_events.append(maxf(seconds, 0.0) * 1000.0)


## This long since the state before.
func state_came(seconds: float) -> void:
	_gaps += int(_on and seconds > GAP)


func tell(complete: bool) -> void:
	if not _on or _pictures == 0:
		return
	var looks: float = maxf(_behinds.size(), 1.0)
	var left: int = ceili(_pictures * 0.01)
	var slowest: int = LONGEST
	while slowest > 0 and left > _lengths[slowest]:
		left -= _lengths[slowest]
		slowest -= 1
	var out: Dictionary = {"complete": int(complete), "played_s": snappedf(_played, 0.1), "felt_delay_p50_ms": NetLog.share_of(_felt, 0.5), "felt_delay_p95_ms": NetLog.share_of(_felt, 0.95),
		"rtt_p50_ms": NetLog.share_of(_trips, 0.5), "behind_p95_ms": NetLog.share_of(_behinds, 0.95), "loss_up_pct": snappedf(_up * 100.0 / looks, 0.01), "loss_down_pct": snappedf(_down * 100.0 / looks, 0.01),
		"own_jerks_run": _jerks_run, "own_jerks_fight": _jerks_fight, "fight_s": snappedf(_fight, 0.1), "others_jerks": _others, "hits_taken": hits_taken,
		"correction_p95_m": NetLog.share_of(_errors, 0.95, 0.001), "big_corrections": _big, "wrong_guesses": wrong, "guesses": guesses, "events_late_p95_ms": NetLog.share_of(_events, 0.95),
		"gaps_500": _gaps, "fps_avg": snappedf(_pictures / _shown_for, 0.1), "frame_p99_ms": slowest, "hitches": _hitches, "load_s": snappedf(_load, 0.01), "late_start_s": snappedf(_late, 0.01)}
	for key: String in out.keys():
		if out[key] == null:
			out.erase(key)
	NetReport.row("client_match", out, _number)
	_on = not complete
