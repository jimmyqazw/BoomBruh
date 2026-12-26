class_name LatencyLabel
extends Label
## "延遲 48 ms　丟包率 2%" in a corner of an online match, each when the player wants it (settings, T-729, T-739): the time
## from a press until the server's answer to it is here, and the share of packets that never arrive. Green, yellow and
## red as it gets worse, by the worse of what is shown.

const EVERY: float = 0.25
## Up to here green, and up to here yellow: seconds, and shares.
const DELAY: Vector2 = Vector2(0.08, 0.15)
const LOSS: Vector2 = Vector2(0.01, 0.05)
const COLORS: Array[Color] = [Color(0.62, 0.86, 0.5), Color(0.97, 0.82, 0.4), Color(0.96, 0.5, 0.42)]

var _next: float = 0.0


func _ready() -> void:
	HudStyle.plain(self, 18)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 14)
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	hide()


## Called for every picture; `seconds` is 0 while there is nothing to measure. `loss` gives the share lost, 0..1, and is
## only asked when it is to be shown.
func show_line(seconds: float, loss: Callable = Callable()) -> void:
	var delay_on: bool = GameSettings.show_latency()
	var loss_on: bool = GameSettings.show_loss() and loss.is_valid()
	visible = (delay_on or loss_on) and seconds > 0.0
	var time: float = NetClient.now()
	if not visible or time < _next:
		return
	_next = time + EVERY
	var words: PackedStringArray = []
	var worst: int = 0
	if delay_on:
		words.append("延遲 %d ms" % mini(roundi(seconds * 1000.0), 9999))
		worst = _grade(seconds, DELAY)
	if loss_on:
		var share: float = clampf(float(loss.call()), 0.0, 1.0)
		words.append("丟包率 %s%%" % (("%.1f" % (share * 100.0)) if share > 0.0 and share < 0.0995 else str(roundi(share * 100.0))))
		worst = maxi(worst, _grade(share, LOSS))
	text = "　".join(words)
	add_theme_color_override(&"font_color", COLORS[worst])


static func _grade(value: float, limits: Vector2) -> int:
	return 0 if value <= limits.x else 1 if value <= limits.y else 2
