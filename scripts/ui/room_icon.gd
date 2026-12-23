class_name RoomIcon
extends Control
## The little pictures on the room's buttons (T-713), drawn with lines so they stay sharp at any size and need no file.
##   button.add_child(RoomIcon.create(&"gear", 24.0, Color.BLUE))

const KINDS: Array[StringName] = [&"gear", &"map", &"invite", &"locked", &"open", &"bot", &"pencil", &"play", &"house", &"cross", &"back", &"plus"]

var kind: StringName = &"gear":
	set(value):
		kind = value
		queue_redraw()
var color: Color = Color.WHITE:
	set(value):
		color = value
		queue_redraw()


static func create(what: StringName, side: float, tint: Color) -> RoomIcon:
	var icon: RoomIcon = RoomIcon.new()
	icon.kind = what
	icon.color = tint
	icon.custom_minimum_size = Vector2(side, side)
	icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


## Drawn on a 24 × 24 sheet.
func _draw() -> void:
	var scale_by: float = minf(size.x, size.y) / 24.0
	draw_set_transform((size - Vector2.ONE * 24.0 * scale_by) * 0.5, 0.0, Vector2.ONE * scale_by)
	var middle: Vector2 = Vector2(12, 12)
	match kind:
		&"gear":
			draw_arc(middle, 6.0, 0.0, TAU, 32, color, 4.5, true)
			for i: int in 8:
				var way: Vector2 = Vector2.from_angle(TAU * i / 8.0)
				draw_line(middle + way * 7.5, middle + way * 11.0, color, 4.0, true)
		&"map":
			for i: int in 3:
				var drop: float = 3.0 if i == 1 else 0.0
				var x: float = 2.0 + i * 7.0
				draw_colored_polygon([Vector2(x, 3.0 + drop), Vector2(x + 6.0, 6.0 - drop), Vector2(x + 6.0, 21.0 - drop), Vector2(x, 18.0 + drop)], color)
		&"invite":
			draw_circle(Vector2(9, 7.5), 4.5, color, true, -1.0, true)
			draw_colored_polygon(_dome(Vector2(9, 21), 8.0), color)
			_plus(Vector2(19, 9), 4.0, 2.6)
		&"locked", &"open":
			_block(Rect2(4, 11, 16, 11), 3.0)
			var top: Vector2 = Vector2(12, 8.5)
			draw_arc(top, 4.8, PI, TAU, 20, color, 2.8, true)
			draw_line(top + Vector2(-4.8, 0), top + Vector2(-4.8, 3.5), color, 2.8, true)
			if kind == &"locked":
				draw_line(top + Vector2(4.8, 0), top + Vector2(4.8, 3.5), color, 2.8, true)
		&"bot":
			_block(Rect2(2, 8, 16, 13), 4.0)
			draw_line(Vector2(10, 8), Vector2(10, 4), color, 2.0, true)
			draw_circle(Vector2(10, 3.5), 2.0, color, true, -1.0, true)
			for x: float in [6.5, 13.5]:
				draw_circle(Vector2(x, 14), 2.0, Color(1, 0.97, 0.9), true, -1.0, true)
		&"pencil":
			draw_line(Vector2(8, 16), Vector2(18, 6), color, 5.0, true)
			draw_colored_polygon([Vector2(3, 21), Vector2(4.8, 15.2), Vector2(8.8, 19.2)], color)
		&"play":
			draw_polyline([Vector2(7, 3), Vector2(18, 12), Vector2(7, 21)], color, 6.0, true)
		&"house":
			draw_colored_polygon([Vector2(12, 3), Vector2(22, 12), Vector2(2, 12)], color)
			draw_rect(Rect2(5, 11, 14, 10), color)
		&"cross":
			draw_line(Vector2(6, 6), Vector2(18, 18), color, 3.4, true)
			draw_line(Vector2(18, 6), Vector2(6, 18), color, 3.4, true)
		&"back":
			draw_polyline([Vector2(15, 4), Vector2(7, 12), Vector2(15, 20)], color, 4.0, true)
		&"plus":
			_plus(middle, 8.0, 3.6)


func _plus(at: Vector2, reach: float, width: float) -> void:
	draw_line(at - Vector2(reach, 0), at + Vector2(reach, 0), color, width, true)
	draw_line(at - Vector2(0, reach), at + Vector2(0, reach), color, width, true)


func _block(rect: Rect2, corner: float) -> void:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(int(corner))
	draw_style_box(box, rect)


static func _dome(foot: Vector2, radius: float) -> PackedVector2Array:
	var out: PackedVector2Array = []
	for i: int in 17:
		out.append(foot + Vector2.from_angle(PI + PI * i / 16.0) * radius)
	return out
