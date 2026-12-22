class_name DiegeticTag
extends Control
## What floats over one character on the screen (T-704): a small felt dot in the team colour with the seat's number
## (players only, no words), a shield bar while shielded, and the curse countdown. Health is not repeated here: the
## original's life bar (HitFeedback) already shows it after each hit.
## It follows the head projected onto the screen and hides at once when the head is behind the camera or off screen,
## so it never flips or flickers. It reads the character's own components; a new effect needs no change here.

## Metres above the head's centre.
const LIFT: float = 0.55
## Pixels at a 900-pixel-tall screen; scaled with the screen.
const BAR: Vector2 = Vector2(56, 6)
const DOT: float = 11.0
const SHIELD: Color = Color(0.56, 0.74, 0.86)
const CURSE: Color = Color(0.86, 0.28, 0.20)

var actor: SpazBody
var seat: int = 0
var tint: Color = Color.WHITE
var camera: Camera3D

var _health: HealthComponent
var _status: StatusComponent
var _state: Array = []


static func create(body: SpazBody, seat_number: int, color: Color) -> DiegeticTag:
	var tag: DiegeticTag = DiegeticTag.new()
	tag.actor = body
	tag.seat = seat_number
	tag.tint = color
	return tag


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_instance_valid(actor):
		_health = actor.get_node_or_null(^"Health") as HealthComponent
		_status = actor.get_node_or_null(^"Status") as StatusComponent


func _process(_delta: float) -> void:
	if not is_instance_valid(actor) or actor.is_queued_for_deletion() or not actor.is_inside_tree():
		queue_free()
		return
	var view: Camera3D = camera if is_instance_valid(camera) else get_viewport().get_camera_3d()
	var anchor: Vector3 = anchor_point()
	if view == null or not view.is_inside_tree() or view.is_position_behind(anchor):
		visible = false
		return
	var at: Vector2 = view.unproject_position(anchor)
	var screen: Rect2 = get_viewport_rect().grow(40.0)
	if not at.is_finite() or not screen.has_point(at):
		visible = false
		return
	visible = true
	position = at
	var now: Array = state()
	if now != _state:
		_state = now
		queue_redraw()


## Where the tag sits in the world: above the head (the body before it has one).
func anchor_point() -> Vector3:
	var head: RigidBody3D = actor.head() if is_instance_valid(actor) else null
	if is_instance_valid(head) and head.is_inside_tree():
		return head.global_position + Vector3.UP * LIFT
	return actor.global_position + Vector3.UP * 1.6 if is_instance_valid(actor) else Vector3.ZERO


## What is drawn now: [shield share of max health, curse seconds or 0, dead]. For the tests.
func state() -> Array:
	var dead: bool = _health == null or _health.is_dead
	var most: float = _health.max_health() if _health != null else 0.0
	var shield: float = clampf(_status.shield_points() / most, 0.0, 1.0) if _status != null and most > 0.0 and not dead else 0.0
	var curse: int = ceili(_status.curse_time_left()) if _status != null and _status.is_cursed() and not dead else 0
	return [snappedf(shield, 0.01), curse, dead]


func _draw() -> void:
	if _state.is_empty() or bool(_state[2]):
		return
	var unit: float = clampf(get_viewport_rect().size.y / 900.0, 0.5, 3.0)
	var font: Font = HudStyle.font()
	var y: float = 0.0
	var shield: float = _state[0]
	if shield > 0.0:
		var size: Vector2 = BAR * unit
		var box: Rect2 = Rect2(Vector2(-size.x * 0.5, -size.y), size)
		draw_rect(box.grow(2.0 * unit), Color(HudStyle.EDGE, 0.85))
		draw_rect(Rect2(box.position, Vector2(size.x * shield, size.y)), SHIELD)
		y -= size.y + 10.0 * unit
	if seat > 0:
		var radius: float = DOT * unit
		var middle: Vector2 = Vector2(0, y - radius)
		draw_circle(middle, radius + 2.0 * unit, HudStyle.EDGE)
		draw_circle(middle, radius, tint.darkened(0.15))
		var text: String = str(seat)
		var size_px: int = int(15 * unit)
		var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		var base: Vector2 = middle + Vector2(-width * 0.5, size_px * 0.36)
		draw_string_outline(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, int(4 * unit), HudStyle.EDGE)
		draw_string(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, HudStyle.INK)
		y -= radius * 2.0 + 6.0 * unit
	var curse: int = _state[1]
	if curse > 0:
		var text: String = str(curse)
		var size_px: int = int(34 * unit)
		var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
		var base: Vector2 = Vector2(-width * 0.5, y - 4.0 * unit)
		draw_string_outline(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, int(8 * unit), HudStyle.EDGE)
		draw_string(font, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, CURSE)
