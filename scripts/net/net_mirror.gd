class_name NetMirror
extends MatchDirector
## The server's match as the HUD reads it (T-905). It plays nothing itself.

## The mode as the HUD reads it: the line under the clock and what the arrows point at.
class Told extends GameMode:
	var line: String = ""
	## Thing's id -> colour; `find` gives its node.
	var marks: Dictionary[int, Color] = {}
	var find: Callable

	func hud_text() -> String:
		return line

	func hud_targets() -> Dictionary[Node3D, Color]:
		var out: Dictionary[Node3D, Color] = {}
		for id: int in marks:
			var node: Node3D = find.call(id)
			if node != null:
				out[node] = marks[id]
		return out


var told: Told = Told.new()


func _ready() -> void:
	super()
	told.name = "Mode"
	told.director = self
	told.rule = active_rule()
	mode = told
	add_child(told)


func _physics_process(_delta: float) -> void:
	pass


func show_state(from: NetProtocol.State) -> void:
	state = clampi(from.phase, 0, State.size() - 1) as State
	_state_left = from.phase_left
	_time_left = from.time_left
	for team: int in from.scores:
		if _scores.get(team) != from.scores[team]:
			EventBus.publish_score(team, from.scores[team])
	_scores = from.scores
	if is_playing():
		_report_time()
