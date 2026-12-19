class_name DiegeticTag
extends Control
## T-704: one character's head tag: name in its team colour, a hurt bar after damage, shield
## points and the curse countdown. It follows a point in the 3D world, projected each frame.
##
## Behind the camera (or too close to its near plane) a tag fades out where it last was instead
## of being projected: a point behind the lens projects mirrored and would jump across the screen.
## Visibility eases in and out, so a point grazing the screen edge cannot flicker.
##
## Hurt bar timings follow the original: it appears on a hit, shows the lost chunk at once, starts
## sliding the chunk down after 0.4 s and fades over 2 s (1 s when the character dies).

const HEAD_OFFSET: Vector3 = Vector3(0.0, 1.0, 0.0)
const SIZE: Vector2 = Vector2(120.0, 46.0)
const BAR_SIZE: Vector2 = Vector2(64.0, 7.0)
const SHIELD_HEIGHT: float = 4.0
const NAME_FONT_SIZE: int = 15
const CURSE_FONT_SIZE: int = 18
const BAR_FADE_SECONDS: float = 2.0
const DEATH_FADE_SECONDS: float = 1.0
const CHUNK_FLASH_SECONDS: float = 0.1
const CHUNK_HOLD_SECONDS: float = 0.4
const CHUNK_DRAIN_PER_SECOND: float = 1.2
const FADE_PER_SECOND: float = 8.0
## A point closer than this to the camera plane counts as behind (no projection).
const MIN_DEPTH: float = 0.05
## Tags stay up this far past the screen edge before fading.
const SCREEN_MARGIN: float = 48.0

var display_name: String = ""
var team_color: Color = Color.WHITE
## 0..1 on screen.
var visibility: float = 0.0
var dying: bool = false

var _actor: WeakRef
var _health: HealthComponent
var _status: StatusComponent
var _fraction: float = 1.0
var _chunk: float = 1.0
var _chunk_age: float = 0.0
var _bar_left: float = 0.0
var _death_left: float = 0.0
var _shield_peak: float = 0.0
var _curse_seconds: int = 0
var _font: Font


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = SIZE
	modulate.a = 0.0
	_font = ThemeDB.fallback_font


## Follows `actor`; reads its Health and Status components when it has them.
func setup(actor: Node3D, label: String, color: Color) -> void:
	_actor = weakref(actor) if is_instance_valid(actor) else null
	display_name = label.substr(0, 16)
	team_color = color if is_finite(color.r + color.g + color.b + color.a) else Color.WHITE
	if is_instance_valid(actor):
		_health = actor.get_node_or_null(^"Health") as HealthComponent
		_status = actor.get_node_or_null(^"Status") as StatusComponent
	_fraction = _health_fraction()
	_chunk = _fraction
	queue_redraw()


func actor() -> Node3D:
	var node: Node3D = _actor.get_ref() as Node3D if _actor != null else null
	return node if is_instance_valid(node) and node.is_inside_tree() and not node.is_queued_for_deletion() else null


## A hit landed: show the bar with the lost chunk.
func on_damaged() -> void:
	if dying:
		return
	var now: float = _health_fraction()
	if _bar_left <= 0.0:
		_chunk = _fraction
	_chunk = maxf(_chunk, now)
	_fraction = now
	_chunk_age = 0.0
	_bar_left = CHUNK_HOLD_SECONDS + BAR_FADE_SECONDS
	queue_redraw()


## The character died: fade the whole tag over 1 s, then free it.
func on_died() -> void:
	if dying:
		return
	dying = true
	_death_left = DEATH_FADE_SECONDS
	_bar_left = minf(_bar_left, DEATH_FADE_SECONDS)


## True once the tag has nothing left to show; the HUD frees it.
func finished() -> bool:
	return (dying and _death_left <= 0.0) or (not dying and actor() == null)


func hurt_bar_alpha() -> float:
	return clampf(_bar_left / BAR_FADE_SECONDS, 0.0, 1.0)


func curse_seconds() -> int:
	return _curse_seconds


func shield_fraction() -> float:
	if not is_instance_valid(_status) or _shield_peak <= 0.0:
		return 0.0
	return clampf(_status.shield_points() / _shield_peak, 0.0, 1.0)


## Per frame from the HUD. `step` is real seconds (the HUD keeps running in slow motion).
func refresh(camera: Camera3D, screen: Rect2, step: float) -> void:
	if not is_finite(step) or step < 0.0:
		step = 0.0
	step = minf(step, 0.25)
	var body: Node3D = actor()
	if dying:
		_death_left = maxf(0.0, _death_left - step)
	if body != null and not dying:
		_track_health(step)
		_track_status()
	_bar_left = maxf(0.0, _bar_left - step)
	var target: float = 0.0
	if body != null and is_instance_valid(camera) and camera.is_inside_tree():
		var at: Dictionary = project(camera, body.global_position + HEAD_OFFSET, screen, SCREEN_MARGIN)
		if at.on_screen:
			position = (at.position as Vector2) - Vector2(SIZE.x * 0.5, SIZE.y)
			target = 1.0
	visibility = move_toward(visibility, target, FADE_PER_SECOND * step)
	var death_alpha: float = clampf(_death_left / DEATH_FADE_SECONDS, 0.0, 1.0) if dying else 1.0
	modulate.a = visibility * death_alpha
	queue_redraw()


func _track_health(step: float) -> void:
	var now: float = _health_fraction()
	if now < _fraction - 0.0001 and _bar_left <= 0.0:
		on_damaged()
	_fraction = now
	_chunk_age += step
	if _chunk_age >= CHUNK_HOLD_SECONDS:
		_chunk = move_toward(_chunk, _fraction, CHUNK_DRAIN_PER_SECOND * step)
	_chunk = maxf(_chunk, _fraction)


func _track_status() -> void:
	if not is_instance_valid(_status):
		_curse_seconds = 0
		return
	var shield: float = _status.shield_points()
	_shield_peak = maxf(_shield_peak, shield) if shield > 0.0 else 0.0
	_curse_seconds = ceili(_status.curse_time_left()) if _status.is_cursed() else 0


func _health_fraction() -> float:
	if not is_instance_valid(_health) or not is_instance_valid(_health.character_config):
		return 1.0
	var top: float = _health.character_config.max_health
	if not is_finite(top) or top <= 0.0 or not is_finite(_health.current_health):
		return 0.0
	return clampf(_health.current_health / top, 0.0, 1.0)


func _draw() -> void:
	if _font == null:
		return
	var centre_x: float = SIZE.x * 0.5
	var y: float = SIZE.y - 2.0
	var bar_alpha: float = hurt_bar_alpha()
	if bar_alpha > 0.0:
		var bar: Rect2 = Rect2(Vector2(centre_x - BAR_SIZE.x * 0.5, y - BAR_SIZE.y), BAR_SIZE)
		draw_rect(bar.grow(1.0), Color(0.0, 0.0, 0.0, 0.7 * bar_alpha))
		var chunk_color: Color = Color(1, 1, 1, bar_alpha) if _chunk_age < CHUNK_FLASH_SECONDS else Color(0.9, 0.2, 0.15, bar_alpha)
		draw_rect(Rect2(bar.position, Vector2(BAR_SIZE.x * _chunk, BAR_SIZE.y)), chunk_color)
		draw_rect(Rect2(bar.position, Vector2(BAR_SIZE.x * _fraction, BAR_SIZE.y)), _health_color(_fraction, bar_alpha))
		y -= BAR_SIZE.y + 3.0
	var shield: float = shield_fraction()
	if shield > 0.0:
		var strip: Rect2 = Rect2(Vector2(centre_x - BAR_SIZE.x * 0.5, y - SHIELD_HEIGHT), Vector2(BAR_SIZE.x, SHIELD_HEIGHT))
		draw_rect(strip.grow(1.0), Color(0.0, 0.0, 0.0, 0.6))
		draw_rect(Rect2(strip.position, Vector2(BAR_SIZE.x * shield, SHIELD_HEIGHT)), Color(0.45, 0.8, 1.0))
		y -= SHIELD_HEIGHT + 3.0
	var text: String = display_name
	if _curse_seconds > 0:
		text += "  "
	var width: float = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FONT_SIZE).x
	var curse: String = str(_curse_seconds) if _curse_seconds > 0 else ""
	var curse_width: float = _font.get_string_size(curse, HORIZONTAL_ALIGNMENT_LEFT, -1, CURSE_FONT_SIZE).x
	var start: Vector2 = Vector2(centre_x - (width + curse_width) * 0.5, y - 2.0)
	draw_string_outline(_font, start, text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FONT_SIZE, 4, Color(0, 0, 0, 0.8))
	draw_string(_font, start, text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FONT_SIZE, team_color.lightened(0.25))
	if not curse.is_empty():
		var at: Vector2 = start + Vector2(width, 1.0)
		draw_string_outline(_font, at, curse, HORIZONTAL_ALIGNMENT_LEFT, -1, CURSE_FONT_SIZE, 4, Color(0, 0, 0, 0.9))
		draw_string(_font, at, curse, HORIZONTAL_ALIGNMENT_LEFT, -1, CURSE_FONT_SIZE, Color(1.0, 0.25, 0.2))


static func _health_color(fraction: float, alpha: float) -> Color:
	var color: Color = Color(0.95, 0.25, 0.2).lerp(Color(0.35, 0.9, 0.35), clampf(fraction * 1.6 - 0.2, 0.0, 1.0))
	color.a = alpha
	return color


## Where a world point lands on screen: {on_screen, behind, position}. Points behind the camera
## are never unprojected (that mirrors them); `position` is then Vector2.ZERO.
static func project(camera: Camera3D, world: Vector3, screen: Rect2, margin: float = 0.0) -> Dictionary:
	var result: Dictionary = {"on_screen": false, "behind": true, "position": Vector2.ZERO}
	if not is_instance_valid(camera) or not camera.is_inside_tree() or not world.is_finite():
		return result
	var local: Vector3 = camera.global_transform.affine_inverse() * world
	if not local.is_finite() or -local.z < maxf(camera.near, MIN_DEPTH):
		return result
	var point: Vector2 = camera.unproject_position(world)
	if not point.is_finite():
		return result
	result.behind = false
	result.position = point
	result.on_screen = screen.grow(maxf(margin, -minf(screen.size.x, screen.size.y) * 0.45)).has_point(point)
	return result


## For an off-screen target: a point on the safe frame (`screen` shrunk by `inset`) in the target's
## direction, and that direction. Behind the camera the direction comes from the camera's own
## axes, so a target just behind the left shoulder still points left.
static func edge_marker(camera: Camera3D, world: Vector3, screen: Rect2, inset: float) -> Dictionary:
	var safe: Rect2 = screen.grow(-clampf(inset, 0.0, minf(screen.size.x, screen.size.y) * 0.45))
	var centre: Vector2 = safe.get_center()
	var result: Dictionary = {"position": centre, "direction": Vector2.DOWN}
	if not is_instance_valid(camera) or not camera.is_inside_tree() or not world.is_finite():
		return result
	var local: Vector3 = camera.global_transform.affine_inverse() * world
	if not local.is_finite():
		return result
	var direction: Vector2
	if -local.z >= maxf(camera.near, MIN_DEPTH):
		direction = camera.unproject_position(world) - screen.get_center()
	else:
		direction = Vector2(local.x, -local.y)
	if not direction.is_finite() or direction.length_squared() < 0.000001:
		direction = Vector2.DOWN
	direction = direction.normalized()
	var half: Vector2 = safe.size * 0.5
	var reach_x: float = half.x / absf(direction.x) if absf(direction.x) > 0.000001 else INF
	var reach_y: float = half.y / absf(direction.y) if absf(direction.y) > 0.000001 else INF
	result.position = centre + direction * minf(reach_x, reach_y)
	result.direction = direction
	return result
