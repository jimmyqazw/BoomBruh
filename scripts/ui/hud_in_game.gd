class_name InGameHud
extends CanvasLayer
## T-704 in-match HUD: head tags, off-screen flag/ball arrows and the fixed scoreboard
## (team scores, clock, start countdown, mode line, respawns, winner banner).
##
## It reads the match and never changes it: characters, hits and deaths come from EventBus;
## scores, clock and mode text are read from the bound MatchDirector (found through its group
## when none is set). Without a director the tags still work for any character EventBus reports.
## Text is ASCII only so no CJK fallback font is loaded (ARCHITECTURE_CORE §5).

const SCAN_SECONDS: float = 0.5
const GO_SECONDS: float = 0.8
const LOW_TIME_SECONDS: float = 10.0
const MARKER_INSET: float = 40.0
const MARKER_LIFT: Vector3 = Vector3(0.0, 0.6, 0.0)
const MAX_STEP: float = 0.25
const FLAG_COLOR_FALLBACK: Color = Color(0.95, 0.95, 0.95)
const BALL_COLOR: Color = Color(1.0, 0.95, 0.6)
const SCORE_FONT_SIZE: int = 26
const LOW_TIME_COLOR: Color = Color(1.0, 0.35, 0.3)

## Leave empty to use the first MatchDirector in the tree.
@export var director: MatchDirector
## Leave empty to use the viewport's current camera.
@export var camera: Camera3D

var _tags: Dictionary[int, DiegeticTag] = {}
var _markers: Dictionary[int, TargetMarker] = {}
var _team_labels: Dictionary[int, Label] = {}
var _countdown_left: float = 0.0
var _go_left: float = 0.0
var _scan_left: float = 0.0

@onready var _tags_root: Control = _part(^"Tags")
@onready var _markers_root: Control = _part(^"Markers")
@onready var _scoreboard: HBoxContainer = get_node_or_null(^"Top/Scoreboard") as HBoxContainer
@onready var _clock: Label = get_node_or_null(^"Top/Clock") as Label
@onready var _mode_line: Label = get_node_or_null(^"Top/ModeLine") as Label
@onready var _countdown: Label = get_node_or_null(^"Countdown") as Label
@onready var _banner: Label = get_node_or_null(^"Banner") as Label
@onready var _respawn: Label = get_node_or_null(^"Respawn") as Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	EventBus.character_spawned.connect(_on_character_spawned)
	EventBus.character_died.connect(_on_character_died)
	EventBus.entity_damaged.connect(_on_entity_damaged)
	EventBus.round_started.connect(_on_round_started)
	EventBus.round_ended.connect(_on_round_ended)
	for label: Label in [_countdown, _banner]:
		if label != null:
			label.hide()
	bind(director)


func _exit_tree() -> void:
	for pair: Array in [
		[EventBus.character_spawned, _on_character_spawned], [EventBus.character_died, _on_character_died],
		[EventBus.entity_damaged, _on_entity_damaged], [EventBus.round_started, _on_round_started],
		[EventBus.round_ended, _on_round_ended],
	]:
		var bus_signal: Signal = pair[0]
		if bus_signal.is_connected(pair[1]):
			bus_signal.disconnect(pair[1])
	bind(null)


## Shows another match; null clears the scoreboard (tags keep working).
func bind(match_director: MatchDirector) -> void:
	if is_instance_valid(director) and director.state_changed.is_connected(_on_state_changed):
		director.state_changed.disconnect(_on_state_changed)
	director = match_director if is_instance_valid(match_director) else null
	if director != null:
		director.state_changed.connect(_on_state_changed)
		if director.state == MatchDirector.State.COUNTDOWN:
			_countdown_left = director.active_rule().countdown()
	_clear_scoreboard()
	_scan_left = 0.0


## Untyped so a freed or null node is simply "no tag".
func tag_for(actor: Variant) -> DiegeticTag:
	return _tags.get((actor as Object).get_instance_id()) if is_instance_valid(actor) else null


func tag_count() -> int:
	return _tags.size()


func marker_for(target: Variant) -> TargetMarker:
	return _markers.get((target as Object).get_instance_id()) if is_instance_valid(target) else null


func team_label(team: int) -> Label:
	return _team_labels.get(team)


func clock_text() -> String:
	return _clock.text if _clock != null and _clock.visible else ""


func countdown_text() -> String:
	return _countdown.text if _countdown != null and _countdown.visible else ""


func banner_text() -> String:
	return _banner.text if _banner != null and _banner.visible else ""


func mode_text() -> String:
	return _mode_line.text if _mode_line != null else ""


func respawn_text() -> String:
	return _respawn.text if _respawn != null else ""


# --- Frame ---------------------------------------------------------------------------------------

func _process(delta: float) -> void:
	# Game time drives the countdown; fades use unscaled time so slow motion does not stall them.
	var game_step: float = clampf(delta, 0.0, MAX_STEP) if is_finite(delta) else 0.0
	var real_step: float = clampf(game_step / maxf(Engine.time_scale, 0.01), 0.0, MAX_STEP)
	if director != null and not is_instance_valid(director):
		bind(null)
	if director == null and is_inside_tree():
		var found: MatchDirector = get_tree().get_first_node_in_group(MatchDirector.GROUP) as MatchDirector
		if _usable(found):
			bind(found)
	var view: Camera3D = _camera()
	var screen: Rect2 = get_viewport().get_visible_rect() if is_inside_tree() else Rect2()
	_refresh_tags(view, screen, real_step)
	_scan_left -= real_step
	if _scan_left <= 0.0:
		_scan_left = SCAN_SECONDS
		_scan_targets()
	_refresh_markers(view, screen, real_step)
	_refresh_scoreboard(game_step, real_step)


func _camera() -> Camera3D:
	if is_instance_valid(camera) and camera.is_inside_tree():
		return camera
	return get_viewport().get_camera_3d() if is_inside_tree() else null


func _refresh_tags(view: Camera3D, screen: Rect2, step: float) -> void:
	for id: int in _tags.keys():
		var tag: DiegeticTag = _tags[id]
		if not is_instance_valid(tag):
			_tags.erase(id)
			continue
		tag.refresh(view, screen, step)
		if tag.finished():
			_tags.erase(id)
			tag.queue_free()


# --- Characters ----------------------------------------------------------------------------------

func _on_character_spawned(character: Node3D, seat: int) -> void:
	if not is_instance_valid(character) or _tags_root == null:
		return
	var old: DiegeticTag = _tags.get(character.get_instance_id())
	if is_instance_valid(old):
		old.queue_free()
	_add_tag(character, "P%d" % seat if seat > 0 else "Bot")


func _add_tag(character: Node3D, label: String) -> void:
	var color: Color = Color.WHITE
	var member: TeamManager.Member = _member(character)
	if member != null:
		label = member.label()
		color = director.teams.team_color(member.team)
	var tag: DiegeticTag = DiegeticTag.new()
	tag.setup(character, label, color)
	_tags_root.add_child(tag)
	_tags[character.get_instance_id()] = tag


func _on_character_died(character: Node3D, _killer: Node3D) -> void:
	var tag: DiegeticTag = tag_for(character)
	if tag != null:
		tag.on_died()


func _on_entity_damaged(entity: Node3D, damage: float, _stun: float, _source: Node3D, _weapon: StringName) -> void:
	var tag: DiegeticTag = tag_for(entity)
	if tag != null and is_finite(damage) and damage > 0.0:
		tag.on_damaged()


func _member(character: Node) -> TeamManager.Member:
	if director == null or not is_instance_valid(director.teams):
		return null
	return director.teams.member_of(character)


# --- Flags and balls -----------------------------------------------------------------------------

func _scan_targets() -> void:
	if _markers_root == null or not is_inside_tree():
		return
	# Wave bots are spawned by their mode without an EventBus announcement: tag them here.
	for bot: Node in get_tree().get_nodes_in_group(&"ai_bots"):
		if bot is CharacterBody3D and _usable(bot) and tag_for(bot) == null:
			_add_tag(bot as CharacterBody3D, "")
	var found: Dictionary[int, Node3D] = {}
	for ball: Node in get_tree().get_nodes_in_group(&"sport_ball"):
		if ball is Node3D and _usable(ball):
			found[ball.get_instance_id()] = ball
	var root: Node = director if director != null else get_tree().current_scene
	if is_instance_valid(root):
		for body: Node in root.find_children("*", "RigidBody3D", true, false):
			if body is GameFlag and _usable(body):
				found[body.get_instance_id()] = body
	for id: int in _markers.keys():
		if not found.has(id):
			var gone: TargetMarker = _markers[id]
			_markers.erase(id)
			if is_instance_valid(gone):
				gone.queue_free()
	for id: int in found:
		if _markers.has(id):
			continue
		var target: Node3D = found[id]
		var marker: TargetMarker = TargetMarker.new()
		marker.target = weakref(target)
		marker.color = (target as GameFlag).color if target is GameFlag else BALL_COLOR
		_markers_root.add_child(marker)
		_markers[id] = marker


func _refresh_markers(view: Camera3D, screen: Rect2, step: float) -> void:
	for id: int in _markers.keys():
		var marker: TargetMarker = _markers[id]
		if not is_instance_valid(marker):
			_markers.erase(id)
			continue
		var target: Node3D = marker.target.get_ref() as Node3D if marker.target != null else null
		var off_screen: bool = false
		if _usable(target) and view != null:
			var world: Vector3 = target.global_position + MARKER_LIFT
			var seen: Dictionary = DiegeticTag.project(view, world, screen, -MARKER_INSET)
			off_screen = not seen.on_screen
			if off_screen:
				var edge: Dictionary = DiegeticTag.edge_marker(view, world, screen, MARKER_INSET)
				marker.position = edge.position
				marker.direction = edge.direction
		marker.fade(1.0 if off_screen else 0.0, step)


static func _usable(node: Node) -> bool:
	return is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion()


# --- Scoreboard ----------------------------------------------------------------------------------

func _refresh_scoreboard(game_step: float, real_step: float) -> void:
	var playing: bool = director != null and director.state != MatchDirector.State.IDLE
	_refresh_scores(playing)
	if _clock != null:
		var left: float = director.time_left() if playing else 0.0
		_clock.visible = playing and is_finite(left) and left > 0.0
		if _clock.visible:
			var whole: int = ceili(left)
			_clock.text = "%d:%02d" % [whole / 60, whole % 60]
			_clock.modulate = LOW_TIME_COLOR if left <= LOW_TIME_SECONDS else Color.WHITE
	if _mode_line != null:
		_mode_line.text = director.mode.hud_text() if playing and is_instance_valid(director.mode) else ""
	if _countdown != null:
		if playing and director.state == MatchDirector.State.COUNTDOWN:
			_countdown_left = maxf(0.0, _countdown_left - game_step)
			_countdown.text = str(maxi(1, ceili(_countdown_left)))
			_countdown.show()
		elif _go_left > 0.0:
			_go_left = maxf(0.0, _go_left - game_step)
			_countdown.text = "GO!"
			_countdown.visible = _go_left > 0.0
		else:
			_countdown.hide()
	if _respawn != null:
		_respawn.text = _respawn_line() if playing else ""


func _refresh_scores(playing: bool) -> void:
	if _scoreboard == null:
		return
	if not playing:
		_clear_scoreboard()
		return
	var scores: Dictionary[int, int] = director.scores()
	var ids: Array[int] = director.teams.team_ids()
	if ids.size() != _team_labels.size() or ids.any(func(team: int) -> bool: return not _team_labels.has(team)):
		_clear_scoreboard()
		for team: int in ids:
			var label: Label = Label.new()
			label.add_theme_font_size_override(&"font_size", SCORE_FONT_SIZE)
			label.add_theme_constant_override(&"outline_size", 6)
			label.add_theme_color_override(&"font_outline_color", Color(0, 0, 0, 0.85))
			label.add_theme_color_override(&"font_color", director.teams.team_color(team).lightened(0.2))
			_scoreboard.add_child(label)
			_team_labels[team] = label
	for team: int in ids:
		_team_labels[team].text = "%s %d" % [director.teams.team_name(team), scores.get(team, 0)]


func _clear_scoreboard() -> void:
	for label: Label in _team_labels.values():
		if is_instance_valid(label):
			label.queue_free()
	_team_labels.clear()


func _respawn_line() -> String:
	var waiting: PackedStringArray = []
	for member: TeamManager.Member in director.teams.members:
		if not member.out and not member.alive and director.is_waiting(member):
			waiting.append(member.label())
	return "" if waiting.is_empty() else "RESPAWNING: " + ", ".join(waiting)


func _on_state_changed(state: MatchDirector.State) -> void:
	if not is_instance_valid(director):
		return
	if state == MatchDirector.State.COUNTDOWN:
		_countdown_left = director.active_rule().countdown()
	if state == MatchDirector.State.PLAYING:
		_go_left = GO_SECONDS


func _on_round_started(_round_number: int) -> void:
	if _banner != null:
		_banner.hide()


func _on_round_ended(winners: Array[int]) -> void:
	if _banner == null:
		return
	var names: PackedStringArray = []
	if director != null and is_instance_valid(director.teams):
		for team: int in winners:
			names.append(director.teams.team_name(team))
	_banner.text = "DRAW" if names.is_empty() else "%s WINS!" % " & ".join(names)
	_banner.show()


func _part(path: NodePath) -> Control:
	var part: Control = get_node_or_null(path) as Control
	if part == null:
		part = Control.new()
		part.name = String(path)
		part.set_anchors_preset(Control.PRESET_FULL_RECT)
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(part)
	return part


## An arrow on the safe frame pointing at a flag or ball that is off screen.
class TargetMarker extends Control:
	const RADIUS: float = 13.0
	var target: WeakRef
	var color: Color = Color.WHITE
	var direction: Vector2 = Vector2.DOWN:
		set(value):
			direction = value.normalized() if value.is_finite() and value.length_squared() > 0.000001 else Vector2.DOWN
			queue_redraw()

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		modulate.a = 0.0

	func fade(target_alpha: float, step: float) -> void:
		modulate.a = move_toward(modulate.a, clampf(target_alpha, 0.0, 1.0), 8.0 * maxf(step, 0.0))
		visible = modulate.a > 0.0

	func shown() -> bool:
		return visible and modulate.a > 0.0

	func _draw() -> void:
		var side: Vector2 = direction.orthogonal()
		var tip: Vector2 = direction * (RADIUS + 11.0)
		draw_circle(Vector2.ZERO, RADIUS + 2.0, Color(0, 0, 0, 0.7))
		draw_circle(Vector2.ZERO, RADIUS, color)
		draw_colored_polygon(PackedVector2Array([
			tip, direction * RADIUS + side * 8.0, direction * RADIUS - side * 8.0,
		]), color)
