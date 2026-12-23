class_name RoomStyle
extends RefCounted
## The room's look (T-713; cloth since T-714): sewn from what the toys are made of. A teddy-brown canvas board, a rust
## corduroy band, walnut pockets and cream cotton patches with sewn seams, in the toys' muted colours. The cloth
## itself is assets/materials/ui/cloth.gdshader with the patterns of assets/materials/patterns.

const INK: Color = Color(0.23, 0.14, 0.09)
const FAINT: Color = Color(0.23, 0.14, 0.09, 0.78)
const CREAM: Color = Color(0.96, 0.91, 0.80)
const THREAD: Color = Color(0.93, 0.86, 0.72)
const BOARD: Color = Color(0.56, 0.36, 0.215)
const BAND: Color = Color(0.60, 0.29, 0.19)
const WELL: Color = Color(0.31, 0.22, 0.17)
const CARD: Color = Color(0.90, 0.82, 0.68)
const EMPTY: Color = Color(0.70, 0.59, 0.45)
const GO: Color = Color(0.56, 0.63, 0.30)
const BLUE: Color = Color(0.25, 0.37, 0.53)
const ORANGE: Color = Color(0.74, 0.36, 0.17)
const GOLD: Color = Color(0.93, 0.70, 0.30)
const SAND: Color = Color(0.52, 0.41, 0.29)
## The four teams' headers, numbered as in TeamManager (blue, red, green, yellow).
const TEAMS: Array[Color] = [Color(0.31, 0.43, 0.61), Color(0.69, 0.26, 0.21), Color(0.41, 0.52, 0.25), Color(0.80, 0.56, 0.17)]

const CLOTH: Shader = preload("res://assets/materials/ui/cloth.gdshader")
const LINEN: Texture2D = preload("res://assets/materials/patterns/linen.png")
const CORDUROY: Texture2D = preload("res://assets/materials/patterns/corduroy.png")
const TWEED: Texture2D = preload("res://assets/materials/patterns/tweed.png")
## How far a piece draws past its own edge, for its shadow.
const MARGIN: float = 10.0
## Share of every piece's `weave_depth` that shows: how strong the woven pattern looks (PO 2026-12-23: fainter).
const WEAVE: float = 0.4

static var _blank: ImageTexture


## A style box the cloth is drawn on: its colour and the room round what is inside.
static func box(color: Color, pad: Vector2 = Vector2.ZERO) -> StyleBoxTexture:
	if _blank == null:
		var white: Image = Image.create_empty(4, 4, false, Image.FORMAT_RGBA8)
		white.fill(Color.WHITE)
		_blank = ImageTexture.create_from_image(white)
	var made: StyleBoxTexture = StyleBoxTexture.new()
	made.texture = _blank
	made.modulate_color = color
	made.set_expand_margin_all(MARGIN)
	made.content_margin_left = pad.x
	made.content_margin_right = pad.x
	made.content_margin_top = pad.y
	made.content_margin_bottom = pad.y
	return made


## Makes what `target` draws itself a piece of cloth. `more` sets other numbers of the shader (weave, thread, shadow...).
static func dress(target: Control, corner: float, more: Dictionary = {}) -> ShaderMaterial:
	var cloth: ShaderMaterial = target.material as ShaderMaterial
	if cloth == null:
		cloth = ShaderMaterial.new()
		cloth.shader = CLOTH
		cloth.set_shader_parameter(&"margin", MARGIN)
		cloth.set_shader_parameter(&"weave", LINEN)
		cloth.set_shader_parameter(&"weave_depth", 0.25 * WEAVE)
		target.material = cloth
		var fit: Callable = func() -> void: cloth.set_shader_parameter(&"extent", target.size)
		target.resized.connect(fit)
		target.ready.connect(fit)
		fit.call()
	cloth.set_shader_parameter(&"corners", Vector4.ONE * corner)
	for key: String in more:
		cloth.set_shader_parameter(key, float(more[key]) * WEAVE if key == "weave_depth" else more[key])
	return cloth


static func panel(color: Color, corner: float, pad: Vector2 = Vector2.ZERO, more: Dictionary = {}) -> PanelContainer:
	var made: PanelContainer = PanelContainer.new()
	made.add_theme_stylebox_override(&"panel", box(color, pad))
	dress(made, corner, more)
	return made


static func recolor(target: PanelContainer, color: Color) -> void:
	(target.get_theme_stylebox(&"panel") as StyleBoxTexture).modulate_color = color


static func label(text: String, size: int, color: Color = INK) -> Label:
	var made: Label = Label.new()
	made.text = text
	made.add_theme_font_size_override(&"font_size", size)
	made.add_theme_color_override(&"font_color", color)
	made.add_theme_constant_override(&"outline_size", 0)
	made.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return made


## A cushion of a button with an icon and words side by side (`words(button)`), either may be missing.
static func button(icon: StringName, text: String, action: Callable, color: Color = CARD, size: int = 19, tint: Color = BLUE) -> Button:
	var made: Button = Button.new()
	if action.is_valid():
		made.pressed.connect(action)
	paint(made, color, 16)
	var line: HBoxContainer = HBoxContainer.new()
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_theme_constant_override(&"separation", 8)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	made.add_child(line)
	if not icon.is_empty():
		var drawn: RoomIcon = RoomIcon.create(icon, size + 5.0, tint)
		line.add_child(drawn)
		made.set_meta(&"icon", drawn)
	if not text.is_empty():
		var said: Label = label(text, size)
		line.add_child(said)
		made.set_meta(&"words", said)
	made.custom_minimum_size = Vector2(size + 25.0, size + 25.0)
	if not text.is_empty():
		# The words' width is only known once the theme's font is there.
		line.minimum_size_changed.connect(func() -> void:
			made.custom_minimum_size.x = maxf(made.custom_minimum_size.x, line.get_combined_minimum_size().x + 32.0))
	return made


## A button's states in one colour of cloth; a gold cord shows the focus. `sewn` gives it a seam.
static func paint(target: Button, color: Color, corner: int, shadow: bool = true, sewn: bool = true) -> void:
	target.add_theme_stylebox_override(&"normal", box(color))
	target.add_theme_stylebox_override(&"hover", box(color.lightened(0.16)))
	target.add_theme_stylebox_override(&"pressed", box(color.darkened(0.14)))
	target.add_theme_stylebox_override(&"disabled", box(Color(color.lerp(SAND, 0.5), color.a)))
	target.add_theme_stylebox_override(&"focus", StyleBoxEmpty.new())
	var fresh: bool = target.material == null
	var thread: Color = Color(0.60, 0.40, 0.25) if color.get_luminance() > 0.45 else THREAD
	dress(target, corner, {"weave": LINEN, "weave_size": 256.0, "weave_depth": 0.26, "seam": 5.0, "puff": 8.0, "shadow": 0.5 if shadow else 0.0,
		"thread": Color(thread, 0.75 if sewn else 0.0)})
	if fresh:
		target.focus_entered.connect(func() -> void: cord(target, target.has_focus(true)))
		target.focus_exited.connect(func() -> void: cord(target, false))


## A plain disc or tile without cloth, for pictures cut to its shape.
static func plain(target: Button, color: Color, corner: int) -> void:
	for state: StringName in [&"normal", &"hover", &"pressed", &"disabled", &"focus"]:
		var flat: StyleBoxFlat = StyleBoxFlat.new()
		flat.bg_color = color.lightened(0.12) if state == &"hover" else color
		flat.set_corner_radius_all(corner)
		target.add_theme_stylebox_override(state, flat)


## The gold cord round a piece.
static func cord(target: Control, on: bool) -> void:
	(target.material as ShaderMaterial).set_shader_parameter(&"ring", GOLD if on else Color(GOLD, 0.0))


static func words(target: Button) -> Label:
	return target.get_meta(&"words") as Label


static func icon(target: Button) -> RoomIcon:
	return target.get_meta(&"icon") as RoomIcon
