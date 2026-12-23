class_name MenuStyle
extends RefCounted
## The menus' look (T-702 onwards): the HUD's felt (HudStyle) for buttons, panels and fields, cream letters with a
## dark brown edge, and a clear stitched outline on whatever the keyboard or pad has in focus.
##   control.theme = MenuStyle.theme()

const FOCUS: Color = Color(0.98, 0.84, 0.52)
const SIZE: int = 22

static var _theme: Theme


static func theme() -> Theme:
	if _theme != null:
		return _theme
	_theme = Theme.new()
	_theme.default_font = HudStyle.font()
	_theme.default_font_size = SIZE
	var patch: StyleBoxTexture = HudStyle._box(HudStyle.PANEL, Vector4(22, 20, 22, 20), Vector2(22, 10))
	var hover: StyleBoxTexture = patch.duplicate() as StyleBoxTexture
	hover.modulate_color = Color(1.18, 1.12, 1.05)
	var pressed: StyleBoxTexture = patch.duplicate() as StyleBoxTexture             # chosen: the patch dyed warm
	pressed.modulate_color = Color(1.45, 0.95, 0.62)
	var focus: StyleBoxFlat = StyleBoxFlat.new()
	focus.draw_center = false
	focus.set_border_width_all(3)
	focus.border_color = FOCUS
	focus.set_corner_radius_all(12)
	focus.set_expand_margin_all(3)
	var faded: StyleBoxTexture = patch.duplicate() as StyleBoxTexture
	faded.modulate_color = Color(0.7, 0.7, 0.7, 0.6)
	for kind: StringName in [&"Button", &"OptionButton", &"CheckButton"]:
		_theme.set_stylebox(&"normal", kind, patch)
		_theme.set_stylebox(&"hover", kind, hover)
		_theme.set_stylebox(&"pressed", kind, pressed)
		_theme.set_stylebox(&"hover_pressed", kind, pressed)
		_theme.set_stylebox(&"focus", kind, focus)
		_theme.set_stylebox(&"disabled", kind, faded)
		_letters(kind)
		_theme.set_color(&"font_hover_color", kind, Color.WHITE)
		_theme.set_color(&"font_focus_color", kind, Color.WHITE)
		_theme.set_color(&"font_pressed_color", kind, Color.WHITE)
		_theme.set_color(&"font_disabled_color", kind, Color(HudStyle.INK, 0.5))
	var field: StyleBoxFlat = StyleBoxFlat.new()
	field.bg_color = Color(0.16, 0.12, 0.10, 0.9)
	field.set_corner_radius_all(8)
	field.set_content_margin_all(10)
	field.border_color = Color(0.55, 0.42, 0.30)
	field.set_border_width_all(2)
	_theme.set_stylebox(&"normal", &"LineEdit", field)
	_theme.set_stylebox(&"focus", &"LineEdit", focus)
	_theme.set_color(&"font_color", &"LineEdit", HudStyle.INK)
	_letters(&"Label")
	var panel: StyleBoxTexture = HudStyle._box(HudStyle.PANEL, Vector4(22, 20, 22, 20), Vector2(28, 24))
	_theme.set_stylebox(&"panel", &"PanelContainer", panel)
	_theme.set_stylebox(&"panel", &"Panel", panel)
	_theme.set_stylebox(&"slider", &"HSlider", field)
	_theme.set_stylebox(&"focus", &"HSlider", focus)
	return _theme


## A big title on the ribbon.
static func title(text: String, size: int = 40) -> Label:
	var label: Label = Label.new()
	label.text = text
	HudStyle.ribbon(label, size)
	return label


## Rows over the whole screen, with the menus' margin.
static func page(parent: Control, margin: int = 24) -> VBoxContainer:
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["left", "right", "top", "bottom"]:
		frame.add_theme_constant_override("margin_" + side, margin)
	parent.add_child(frame)
	var rows: VBoxContainer = VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override(&"separation", 10)
	frame.add_child(rows)
	return rows


## A window's top as in the original: back on the left, the title in the middle. Returns the title.
static func back_bar(rows: VBoxContainer, text: String, action: Callable) -> Label:
	var top: HBoxContainer = HBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_child(top)
	var away: Button = button("返回", action)
	away.custom_minimum_size = Vector2(110, 0)
	away.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(away)
	var head: Label = title(text, 32)
	head.size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	top.add_child(head)
	var other: Control = Control.new()                      # as wide as the button, so the title stays centred
	other.custom_minimum_size = Vector2(110, 0)
	top.add_child(other)
	return head


## A picture that fills the room it is given.
static func picture(texture: Texture2D) -> TextureRect:
	var image: TextureRect = TextureRect.new()
	image.texture = texture
	image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	image.clip_contents = true
	image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return image


## Small centred help text that takes the room it is given.
static func hint() -> Label:
	var label: Label = Label.new()
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override(&"font_size", 18)
	return label


## Takes up the free height, letting what is behind show through.
static func space() -> Control:
	var gap: Control = Control.new()
	gap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return gap


static func button(text: String, action: Callable, focusable: bool = true) -> Button:
	var made: Button = Button.new()
	made.text = text
	made.focus_mode = Control.FOCUS_ALL if focusable else Control.FOCUS_NONE
	made.pressed.connect(action)
	return made


## A card: a button of exactly `size` with a picture and its words under it (`words(card)`).
static func picture_button(text: String, texture: Texture2D, size: Vector2, letters: int) -> Button:
	var made: Button = Button.new()
	made.custom_minimum_size = size
	made.focus_mode = Control.FOCUS_ALL
	var rows: VBoxContainer = VBoxContainer.new()
	rows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10 if texture != null else 5)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override(&"separation", 2)
	made.add_child(rows)
	if texture != null:
		var image: TextureRect = picture(texture)
		image.size_flags_vertical = Control.SIZE_EXPAND_FILL
		rows.add_child(image)
	var label: Label = Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.add_theme_font_size_override(&"font_size", letters)
	if texture == null:
		label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rows.add_child(label)
	made.set_meta(&"words", label)
	return made


## The words of a picture_button().
static func words(card: Button) -> Label:
	return card.get_meta(&"words") as Label


static func _letters(kind: StringName) -> void:
	_theme.set_color(&"font_color", kind, HudStyle.INK)
	_theme.set_color(&"font_outline_color", kind, HudStyle.EDGE)
	_theme.set_constant(&"outline_size", kind, 6)
