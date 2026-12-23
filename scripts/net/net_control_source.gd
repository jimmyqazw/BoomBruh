class_name NetControlSource
extends ControlSource
## A far player's buttons on the server (T-905), from the newest command that arrived.

var last: int = -1
var _command: NetProtocol.Command = NetProtocol.Command.new()
## How long the newest command has been used, so a silent player stops instead of running on.
var _age: float = 0.0


## False for one that is older than what was already used.
func take(command: NetProtocol.Command) -> bool:
	if last >= 0 and not NetProtocol.newer(command.number, last):
		return false
	var before: PackedByteArray = _command.presses if last >= 0 else command.presses
	last = command.number
	_command = command
	_age = 0.0
	for i: int in NetProtocol.BUTTONS.size():
		# One press at most per command, however far the count jumped.
		if command.presses[i] != before[i]:
			press(NetProtocol.BUTTONS[i])
	return true


func wait(seconds: float) -> void:
	_age += seconds
	if _age > 0.5:
		_command.move = Vector2.ZERO
		_command.run = 0.0
		_command.held = 0


func move_vector() -> Vector2:
	return _command.move


func run_strength() -> float:
	return _command.run


func is_held(action: StringName) -> bool:
	if action == MOVE:
		return _command.move != Vector2.ZERO
	if action == RUN:
		return _command.run > 0.0
	var index: int = NetProtocol.BUTTONS.find(action)
	return index >= 0 and _command.held & (1 << index) != 0
