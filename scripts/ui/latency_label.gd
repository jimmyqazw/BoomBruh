class_name LatencyLabel
extends Label
## "延遲 48 ms" in a corner of an online match, when the player wants it (settings, T-729): the time from a press until
## the server's answer to it is here. Green, yellow and red as it gets worse.

const EVERY: float = 0.25
const GOOD: float = 0.08
const FAIR: float = 0.15
const COLORS: Array[Color] = [Color(0.62, 0.86, 0.5), Color(0.97, 0.82, 0.4), Color(0.96, 0.5, 0.42)]

var _next: float = 0.0


func _ready() -> void:
	HudStyle.plain(self, 18)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 14)
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	hide()


## Called for every picture; 0 while there is nothing to measure.
func show_seconds(seconds: float) -> void:
	visible = GameSettings.show_latency() and seconds > 0.0
	var time: float = NetClient.now()
	if not visible or time < _next:
		return
	_next = time + EVERY
	text = "延遲 %d ms" % mini(roundi(seconds * 1000.0), 9999)
	add_theme_color_override(&"font_color", COLORS[0 if seconds <= GOOD else 1 if seconds <= FAIR else 2])
