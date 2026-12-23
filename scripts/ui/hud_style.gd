class_name HudStyle
extends RefCounted
## Words of a match on felt (T-526): the score line on a stitched walnut patch, big news (winner, the match's
## title) on a rust ribbon, cream letters with a dark brown edge. The pictures come from tools/blender/ui_build.py;
## the margins here are those it paints. The font is the system's rounded one, nothing is bundled.

const PANEL: Texture2D = preload("res://assets/ui/hud_panel.png")
const RIBBON: Texture2D = preload("res://assets/ui/hud_ribbon.png")
const INK: Color = Color(0.96, 0.92, 0.84)
const EDGE: Color = Color(0.17, 0.11, 0.08)
const FONTS: PackedStringArray = ["Arial Rounded MT Bold", "PingFang TC", "Noto Sans CJK TC", "sans-serif"]

static var _font: SystemFont


static func font() -> Font:
	if _font == null:
		_font = SystemFont.new()
		_font.font_names = FONTS
		_font.font_weight = 700
		_font.allow_system_fallback = true  # Chinese from the system when the rounded face has none
	return _font


## The score line: small, on the walnut patch.
static func score(label: Label, size: int = 24) -> void:
	_letters(label, size, 5)
	label.add_theme_stylebox_override(&"normal", _box(PANEL, Vector4(22, 20, 22, 20), Vector2(26, 9)))


## Big news on the ribbon: the winner, the match's title and goal.
static func ribbon(label: Label, size: int = 44) -> void:
	_letters(label, size, 8)
	label.add_theme_stylebox_override(&"normal", _box(RIBBON, Vector4(60, 22, 60, 22), Vector2(72, 18)))


## Help text: the same letters, no cloth behind.
static func plain(label: Label, size: int = 15) -> void:
	_letters(label, size, 4)


static func _letters(label: Label, size: int, edge: int) -> void:
	if not is_instance_valid(label):
		return
	label.add_theme_font_override(&"font", font())
	label.add_theme_font_size_override(&"font_size", maxi(size, 1))
	label.add_theme_color_override(&"font_color", INK)
	label.add_theme_color_override(&"font_outline_color", EDGE)
	label.add_theme_constant_override(&"outline_size", maxi(edge, 0))
	label.add_theme_color_override(&"font_shadow_color", Color(EDGE, 0.45))
	label.add_theme_constant_override(&"shadow_offset_y", 2)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER


## A nine-patch of `texture`: `margins` left, top, right, bottom in pixels; `pad` the room around the words.
static func _box(texture: Texture2D, margins: Vector4, pad: Vector2) -> StyleBoxTexture:
	var box: StyleBoxTexture = StyleBoxTexture.new()
	box.texture = texture
	box.texture_margin_left = margins.x
	box.texture_margin_top = margins.y
	box.texture_margin_right = margins.z
	box.texture_margin_bottom = margins.w
	box.content_margin_left = pad.x
	box.content_margin_right = pad.x
	box.content_margin_top = pad.y
	box.content_margin_bottom = pad.y
	return box
