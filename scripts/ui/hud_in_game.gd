class_name HudInGame
extends CanvasLayer
## The match's screen (T-704), for every mode: the scoreboard (teams or players, best first, in their colours) on a
## felt patch at the top left, the clock or the countdown at the top centre with the mode's own line under it, a tag
## over each character (DiegeticTag), and arrows at the screen's edge toward what the mode wants found (its
## hud_targets(): flags, the ball, the hill) while it is out of view. Everything comes from the director and the mode;
## a new mode shows up here by giving hud_text() and hud_targets().
##   var hud := HUD.instantiate() as HudInGame; add_child(hud); hud.bind(director)

const TEAM_WORDS: Array[String] = ["藍隊", "紅隊", "綠隊", "黃隊", "紫隊", "橘隊", "青隊", "粉隊"]
## Pixels from the screen's edge to an arrow's tip, at a 900-pixel-tall screen.
const EDGE_MARGIN: float = 34.0
const ARROW: float = 18.0

## seat -> the player's name (from their profile). Missing seats show "玩家 N".
var names: Dictionary[int, String] = {}
## Leave empty to follow the viewport's current camera.
var camera: Camera3D

var director: MatchDirector
var _root: Control
var _board: PanelContainer
var _rows: VBoxContainer
var _clock: Label
var _line: Label
var _arrows: Control
var _tags: Control
var _row_state: Array = []


func _ready() -> void:
	layer = 5
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_tags = Control.new()
	_tags.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tags.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_tags)
	_arrows = Control.new()
	_arrows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_arrows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_arrows.draw.connect(_draw_arrows)
	_root.add_child(_arrows)
	_board = PanelContainer.new()
	_board.position = Vector2(14, 12)
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.add_theme_stylebox_override(&"panel", HudStyle._box(HudStyle.PANEL, Vector4(22, 20, 22, 20), Vector2(20, 12)))
	_root.add_child(_board)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override(&"separation", 2)
	_board.add_child(_rows)
	var top: VBoxContainer = VBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top.offset_top = 10.0
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(top)
	_clock = Label.new()
	HudStyle.score(_clock, 30)
	_clock.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top.add_child(_clock)
	_line = Label.new()
	HudStyle.plain(_line, 18)
	_line.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top.add_child(_line)
	_board.hide()
	_clock.hide()
	_line.hide()


func bind(match_director: MatchDirector) -> void:
	if is_instance_valid(director) and director.member_spawned.is_connected(_on_spawned):
		director.member_spawned.disconnect(_on_spawned)
	director = match_director
	_row_state = []
	for tag: Node in _tags.get_children():
		tag.queue_free()
	if not is_instance_valid(director):
		return
	director.member_spawned.connect(_on_spawned)
	for member: TeamManager.Member in director.teams.members:
		if member.actor() != null:
			_on_spawned(member, member.actor())


func _process(_delta: float) -> void:
	if not is_instance_valid(director) or not director.is_inside_tree():
		_board.hide()
		_clock.hide()
		_line.hide()
		return
	_update_board()
	_update_top()
	_arrows.queue_redraw()


## The scoreboard's rows now: [name, score, colour] best first. For the tests.
func rows() -> Array:
	var out: Array = []
	var scores: Dictionary[int, int] = director.scores() if is_instance_valid(director) else {}
	var teams: Array = scores.keys()
	teams.sort_custom(func(a: int, b: int) -> bool: return scores[a] > scores[b] or (scores[a] == scores[b] and a < b))
	for team: int in teams:
		out.append([team_name(team), scores[team], director.teams.team_color(team)])
	return out


func team_name(team: int) -> String:
	var teams: TeamManager = director.teams
	if teams.team_mode:
		return TEAM_WORDS[clampi(teams.look_of(team) - 1, 0, TEAM_WORDS.size() - 1)]
	var who: TeamManager.Member = teams.member(team)
	if who == null:
		return "玩家 %d" % team
	if who.is_bot():
		return "電腦 %d" % who.id
	return names.get(who.seat, "玩家 %d" % who.seat)


## The clock's text: the countdown's number, "m:ss" while a timed round plays, empty otherwise. For the tests.
func clock_text() -> String:
	if not is_instance_valid(director):
		return ""
	if director.state == MatchDirector.State.COUNTDOWN:
		return str(maxi(ceili(director.state_time_left()), 1))
	if director.state == MatchDirector.State.PLAYING and director.active_rule().time_limit() > 0.0:
		var left: int = ceili(maxf(director.time_left(), 0.0))
		return "%d:%02d" % [left / 60, left % 60]
	return ""


func targets() -> Dictionary[Node3D, Color]:
	if not is_instance_valid(director) or not is_instance_valid(director.mode):
		return {}
	return director.mode.hud_targets()


func tags() -> Array[DiegeticTag]:
	var out: Array[DiegeticTag] = []
	for tag: Node in _tags.get_children():
		if tag is DiegeticTag and not tag.is_queued_for_deletion():
			out.append(tag)
	return out


func _on_spawned(member: TeamManager.Member, actor: SpazBody) -> void:
	if member == null or not is_instance_valid(actor):
		return
	var tag: DiegeticTag = DiegeticTag.create(actor, member.seat, director.teams.team_color(member.team))
	tag.camera = camera
	_tags.add_child(tag)


func _update_board() -> void:
	var now: Array = rows()
	if now == _row_state:
		return
	_row_state = now
	for old: Node in _rows.get_children():
		_rows.remove_child(old)
		old.queue_free()
	for row: Array in now:
		var line: HBoxContainer = HBoxContainer.new()
		line.add_theme_constant_override(&"separation", 10)
		var chip: Panel = Panel.new()
		var dot: StyleBoxFlat = StyleBoxFlat.new()
		dot.bg_color = (row[2] as Color).darkened(0.1)
		dot.set_corner_radius_all(8)
		dot.border_color = HudStyle.EDGE
		dot.set_border_width_all(2)
		chip.add_theme_stylebox_override(&"panel", dot)
		chip.custom_minimum_size = Vector2(16, 16)
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.add_child(chip)
		var who: Label = Label.new()
		who.text = row[0]
		HudStyle.plain(who, 19)
		who.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		who.custom_minimum_size = Vector2(92, 0)
		line.add_child(who)
		var points: Label = Label.new()
		points.text = str(row[1])
		HudStyle.plain(points, 21)
		points.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		points.custom_minimum_size = Vector2(34, 0)
		line.add_child(points)
		_rows.add_child(line)
	_board.visible = not now.is_empty()
	_board.size = Vector2.ZERO


func _update_top() -> void:
	var clock: String = clock_text()
	_clock.visible = not clock.is_empty()
	if _clock.text != clock:
		_clock.text = clock
	var extra: String = director.mode.hud_text() if is_instance_valid(director.mode) else ""
	_line.visible = not extra.is_empty() and director.state != MatchDirector.State.IDLE
	if _line.text != extra:
		_line.text = extra


## Each target out of view gets an arrow on the screen's edge, pointing at it, in its colour.
func _draw_arrows() -> void:
	var view: Camera3D = camera if is_instance_valid(camera) else _arrows.get_viewport().get_camera_3d()
	if view == null or not view.is_inside_tree():
		return
	var all: Dictionary[Node3D, Color] = targets()
	var screen: Rect2 = _arrows.get_viewport_rect()
	var unit: float = clampf(screen.size.y / 900.0, 0.5, 3.0)
	for target: Node3D in all:
		if not is_instance_valid(target) or not target.is_inside_tree():
			continue
		var place: Variant = edge_point(view, target.global_position, screen, EDGE_MARGIN * unit)
		if place == null:
			continue
		var tip: Vector2 = (place as Array)[0]
		var facing: Vector2 = (place as Array)[1]
		var side: Vector2 = facing.orthogonal()
		var size: float = ARROW * unit
		var points: PackedVector2Array = [tip, tip - facing * size + side * size * 0.6, tip - facing * size - side * size * 0.6]
		var outline: PackedVector2Array = points.duplicate()
		outline.append(tip)
		_arrows.draw_colored_polygon(points, all[target])
		_arrows.draw_polyline(outline, HudStyle.EDGE, 3.0 * unit, true)


## Where the arrow for `world` goes: null while it is on screen, else [tip, direction] on the edge inset by `margin`.
## A point behind the camera is mirrored first, so its arrow points the right way instead of flipping.
static func edge_point(view: Camera3D, world: Vector3, screen: Rect2, margin: float) -> Variant:
	var behind: bool = view.is_position_behind(world)
	var at: Vector2 = view.unproject_position(world)
	if not at.is_finite():
		return null
	var inner: Rect2 = screen.grow(-margin)
	if not behind and inner.has_point(at):
		return null
	var middle: Vector2 = screen.get_center()
	var away: Vector2 = at - middle
	if behind:
		away = -away
	if away.length_squared() < 0.0001:
		away = Vector2.DOWN
	var direction: Vector2 = away.normalized()
	var half: Vector2 = inner.size * 0.5
	var reach: float = minf(half.x / maxf(absf(direction.x), 0.0001), half.y / maxf(absf(direction.y), 0.0001))
	return [middle + direction * reach, direction]
