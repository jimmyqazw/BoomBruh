class_name KeepAwayMode
extends GameMode
## Keep Away (original keepaway.py). A neutral flag starts in the middle. Every second exactly one
## team holding it gains a second; first to rule.target_score seconds (30) wins. Nobody holding it
## (or, in principle, several teams) stops the clock. The flag goes back to the start after
## flag_reset_time seconds (20) without a holder, or at once when it leaves the arena.
## The seconds the holding team still needs stand over the carrier's head, as in the original.
## Each member's own holding seconds are kept apart from the team clock (member.score).

const FLAG: PackedScene = preload("res://scenes/items/game_flag.tscn")
const RESPAWN_SECONDS: float = 0.1
## Height of the countdown over the flag's middle: clear of the cloth.
const COUNTDOWN_HEIGHT: float = 1.45
const NEUTRAL_COLOR: Color = Color(0.95, 0.95, 0.95)

var start_point: Vector3
var flag: GameFlag
var holding_team: int = 0
var countdown: Label3D
var _second_left: float = 1.0
var _returning: float = -1.0
var _reset_limit: float = 20.0


func setup() -> void:
	_reset_limit = rule.option_float(&"flag_reset_time", 20.0, 1.0, 600.0)
	var items: Array[Node3D] = director.anchors(&"ItemPoints")
	var own: Vector3 = director.flag_point()
	if own.is_finite():
		start_point = own
	elif items.is_empty():
		start_point = director.arena_centre()
	else:
		start_point = Vector3.ZERO
		for marker: Node3D in items:
			start_point += marker.global_position
		start_point /= float(items.size())


func round_started() -> void:
	if not is_instance_valid(countdown):
		countdown = make_countdown()
		add_child(countdown)
	flag = null
	holding_team = 0
	_second_left = 1.0
	_spawn_flag()


func _spawn_flag() -> void:
	_returning = -1.0
	flag = FLAG.instantiate() as GameFlag
	flag.team = 0
	flag.color = NEUTRAL_COLOR
	flag.name = "KeepAwayFlag"
	flag.home = start_point
	add_child(flag)
	flag.global_position = start_point + Vector3.UP * 0.2


func reset_flag() -> void:
	if is_instance_valid(flag) and not flag.is_queued_for_deletion():
		flag.queue_free()
	flag = null
	holding_team = 0
	if _returning < 0.0:
		_returning = RESPAWN_SECONDS



## Also drawn by an online player's machine.
static func make_countdown() -> Label3D:
	var label: Label3D = Label3D.new()
	label.name = "Countdown"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.font_size = 96
	label.pixel_size = 0.009
	label.outline_size = 28
	label.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
	label.render_priority = 20
	label.outline_render_priority = 19
	label.top_level = true
	label.visible = false
	return label


func _process(_delta: float) -> void:
	if not is_instance_valid(countdown):
		return
	var carrier: SpazBody = flag.holder() if is_instance_valid(flag) and flag.live() else null
	countdown.visible = carrier != null and holding_team != 0
	if not countdown.visible:
		return
	countdown.text = str(maxi(rule.target_score - director.score(holding_team), 0))
	countdown.modulate = carrier.body_color.lightened(0.45)
	var at: Vector3 = flag.get_global_transform_interpolated().origin
	if at.is_finite():
		countdown.global_position = at + Vector3.UP * COUNTDOWN_HEIGHT


func tick(delta: float) -> void:
	if _returning >= 0.0:
		_returning -= delta
		if _returning < 0.0:
			_spawn_flag()
		return
	if not is_instance_valid(flag) or not flag.is_inside_tree() or flag.is_queued_for_deletion():
		reset_flag()
		return
	if director.out_of_bounds(flag.global_position):
		reset_flag()
		return
	var carrier: SpazBody = flag.holder()
	var holder: TeamManager.Member = director.teams.member_of(carrier) if carrier != null else null
	holding_team = holder.team if holder != null and holder.alive else 0
	if holding_team == 0 and not flag.at_home():
		flag.idle_seconds += delta
		if flag.idle_seconds >= _reset_limit:
			reset_flag()
			return
	else:
		flag.idle_seconds = 0.0
	_second_left -= delta
	if _second_left > 0.0:
		return
	_second_left += 1.0
	if holding_team == 0 or director.state != MatchDirector.State.PLAYING:
		return
	holder.score += 1
	director.add_score(holding_team, 1)
	if rule.has_winning_score(director.score(holding_team)):
		director.request_end()


func hud_text() -> String:
	return "HOLD %d s" % rule.target_score


func hud_targets() -> Dictionary[Node3D, Color]:
	var out: Dictionary[Node3D, Color] = {}
	if is_instance_valid(flag):
		out[flag] = Color(0.95, 0.90, 0.80)
	return out
