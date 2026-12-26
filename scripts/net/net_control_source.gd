class_name NetControlSource
extends ControlSource
## A far player's buttons on the server (T-905). The commands say in which step of the player's own machine each button
## and stick was as it was, and here they come about in the same rhythm, however unevenly the packets arrive (T-739):
## a little later than the quickest could be, as much as the line is uneven, BUFFER_MOST at most.

## Steps kept back at most, the packets that tell how uneven the line is, and the share of them that must be in time.
## The rest is not lost, only a few steps late; waiting for nearly all of them made fights worse (40 ms more on an uneven
## line).
const BUFFER_MOST: int = 8
const GAPS: int = 240
const RECENT: int = 40
const IN_TIME: float = 0.8
## Steps between two single steps back to a shorter wait.
const EASE_EVERY: int = 60
## One step to and fro is not worth a change.
const SLACK: int = 1
## Without a word the buttons stay as they are for so many steps, then they are let go.
const SILENT_STEPS: int = 60
## Changes that wait for their step at most, whatever a client claims.
const COMING_MOST: int = 128
## Steps it goes on past the newest command.
const PAST_HEAD: int = 24

## The number of the newest command, -1 before the first, and the player's step that has been reached.
var last: int = -1
var cursor: int = -1
## Server steps ahead of the player's.
var offset: int = 0
var loss: NetLoss = NetLoss.new(600)
## Its hand is chosen by how often it punched (NetProtocol.punch_hand).
var actor: SpazBody
var _now: NetProtocol.Moment = NetProtocol.Moment.new()
var _now_step: int = -1
var _now_number: int = -1
var _head: int = -1
var _newest: int = -1
var _behind: int = -1
## The player's step -> [the command's number, how the buttons are from then on].
var _coming: Dictionary[int, Array] = {}
var _gaps: PackedInt32Array = []
var _wanted: int = 0
var _eased: int = 0
var _heard: int = 0
## The way of the quickest command lately: `offset` beyond it is what the buffer adds.
var _quickest: int = 0
## For the measurements (T-741): steps a silent player's buttons were let go, and presses that were lost because two came as one.
var silent: int = 0
var merged: int = 0


## A command came in server step `tick`. False for one that is older than another that is here already; what that one
## did not say is still used.
func take(command: NetProtocol.Command, tick: int) -> bool:
	var step: int = command.step if _head < 0 else _head + NetProtocol.apart(command.step, _head)
	loss.note(command.number)
	var is_new: bool = last < 0 or NetProtocol.newer(command.number, last)
	if last < 0:
		_now.presses = command.moments[0].presses.duplicate() if not command.moments.is_empty() else command.presses.duplicate()
		offset = tick - step
	if is_new:
		last = command.number
		_newest = command.newest
		_behind = command.behind
		_heard = tick
	_head = maxi(_head, step)
	for moment: NetProtocol.Moment in command.all_moments():
		var from: int = step - moment.age
		var known: int = int(_coming[from][0]) if _coming.has(from) else (_now_number if from == _now_step else -1)
		if from >= _now_step and (known < 0 or NetProtocol.newer(command.number, known)) and (_coming.has(from) or _coming.size() < COMING_MOST):
			_coming[from] = [command.number, moment]
	_gaps.append(tick - step)
	if _gaps.size() > GAPS:
		_gaps.remove_at(0)
	var sorted: PackedInt32Array = _gaps.duplicate()
	sorted.sort()
	# A machine that stood still for a moment is behind by that for good: only the last ones tell the quickest way.
	var quickest: int = Array(_gaps.slice(-RECENT)).min()
	_quickest = quickest
	_wanted = clampi(sorted[int((sorted.size() - 1) * IN_TIME)], quickest, quickest + BUFFER_MOST)
	return is_new


## Once in every server step, after what arrived was taken.
func advance(tick: int) -> void:
	if _head < 0:
		return
	if _wanted > offset:
		offset = _wanted
		_eased = tick
	elif _wanted < offset - SLACK and tick - _eased >= EASE_EVERY:
		offset -= 1
		_eased = tick
	cursor = maxi(cursor, mini(tick - offset, _head + PAST_HEAD))
	var due: Array = _coming.keys().filter(func(step: int) -> bool: return step <= cursor)
	due.sort()
	for step: int in due:
		var what: Array = _coming[step]
		_coming.erase(step)
		_apply(step, what[0], what[1])
	if tick - _heard > SILENT_STEPS:
		silent += 1
		_now.move = Vector2.ZERO
		_now.run = 0.0
		_now.held = 0


func _apply(step: int, number: int, moment: NetProtocol.Moment) -> void:
	var before: PackedByteArray = _now.presses
	_now = moment.copy()
	_now_step = step
	_now_number = number
	if is_instance_valid(actor):
		actor.punch_hand = NetProtocol.punch_hand(moment.presses)
	for i: int in NetProtocol.BUTTONS.size():
		# One press at most each time, however far the count jumped.
		if moment.presses[i] != before[i]:
			merged += posmod(moment.presses[i] - before[i], 256) - 1
			press(NetProtocol.BUTTONS[i])


## Steps since a command last came, and the steps each one is held back.
func quiet_for(tick: int) -> int:
	return tick - _heard if last >= 0 else 0


func buffered() -> int:
	return maxi(offset - _quickest, 0)


## Server steps since the newest state was sent that the player had when it did what happens now, at step `tick`; -1
## when unknown. That is the way there and back, and the wait here.
func ago(tick: int) -> int:
	if last < 0 or _newest < 0:
		return -1
	return maxi(NetProtocol.apart(tick, _newest) + _head - cursor, 0)


## Server steps between now and what the player sees of the others; 0 when the own character is not ahead of them.
func sees_back(tick: int) -> int:
	var steps: int = ago(tick)
	return steps + _behind if steps >= 0 and _behind >= 0 else 0


func move_vector() -> Vector2:
	return _now.move


func run_strength() -> float:
	return _now.run


func is_held(action: StringName) -> bool:
	if action == MOVE:
		return _now.move != Vector2.ZERO
	if action == RUN:
		return _now.run > 0.0
	var index: int = NetProtocol.BUTTONS.find(action)
	return index >= 0 and _now.held & (1 << index) != 0
