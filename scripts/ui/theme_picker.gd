class_name ThemePicker
extends PanelContainer
## The panel where a player changes a character's look: whose, theme, both colours and rim light, with a preview to turn by dragging.
## Everything goes through ThemeManager, so the characters on the field change while the panel is open. Mouse or touch
## only: the buttons never take the keyboard, so the game stays playable.
##   picker.owners = {"P1": "玩家 1", "Bot": "電腦"}     picker.model_of = func(owner): return "res://…/teddy_bear.glb"

signal closed

const SHADER: Shader = preload("res://assets/materials/spaz_parts.gdshader")
## Muted cloth dyes.
const DYES: Array[Color] = [
	Color(0.85, 0.79, 0.68), Color(0.70, 0.55, 0.38), Color(0.45, 0.28, 0.17), Color(0.22, 0.16, 0.13),
	Color(0.58, 0.17, 0.15), Color(0.76, 0.40, 0.20), Color(0.78, 0.60, 0.24), Color(0.40, 0.42, 0.20),
	Color(0.16, 0.33, 0.24), Color(0.20, 0.42, 0.45), Color(0.17, 0.27, 0.45), Color(0.38, 0.27, 0.46),
	Color(0.68, 0.40, 0.45), Color(0.60, 0.60, 0.60), Color(0.32, 0.33, 0.36), Color(0.10, 0.10, 0.12),
]
const CELL: Vector2 = Vector2(104, 60)
const DRAG_SPEED: float = 0.01  ## Radians per pixel
const FRONT: Vector2 = Vector2(PI - 0.4, 0.0)  ## Turn and tilt of the preview at first
const MAX_TILT: float = 0.9

## Owner in ThemeManager -> name on the panel.
var owners: Dictionary[String, String] = {"P1": "玩家 1"}
## owner -> path of the model file to preview. An invalid Callable or "" shows none.
var model_of: Callable
var owner_id: String = "P1"
## Menus (the profile editor) let the keyboard and pads walk the buttons; in a match they stay with the game.
var focusable: bool = false
## Off hides the panel's own close button (when a menu around it closes it).
var closable: bool = true

var _owner_row: HBoxContainer
var _themes: Dictionary[StringName, Button] = {}
var _primary_picker: ColorPickerButton
var _secondary_picker: ColorPickerButton
var _rim: HSlider
var _view: SubViewport
var _stand: Node3D
var _camera: Camera3D
var _angle: Vector2 = FRONT
var _paints: Array[ShaderMaterial] = []
var _shown_model: String = ""
var _busy: bool = false


func _ready() -> void:
	add_theme_stylebox_override(&"panel", _box(Color(0.12, 0.11, 0.11, 0.94), 12, 14))
	var rows: VBoxContainer = VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 8)
	add_child(rows)
	var head: HBoxContainer = HBoxContainer.new()
	rows.add_child(head)
	var title: Label = Label.new()
	title.text = "角色外觀"
	title.add_theme_font_size_override(&"font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	_owner_row = HBoxContainer.new()
	head.add_child(_owner_row)
	if closable:
		head.add_child(_button("關閉", close, Vector2(56, 34)))
	var columns: HBoxContainer = HBoxContainer.new()
	columns.add_theme_constant_override(&"separation", 14)
	rows.add_child(columns)
	columns.add_child(_build_preview())
	var right: VBoxContainer = VBoxContainer.new()
	right.add_theme_constant_override(&"separation", 6)
	columns.add_child(right)
	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	right.add_child(grid)
	for entry: ThemeConfig in ThemeManager.themes():
		var button: Button = _theme_button(entry)
		_themes[entry.theme_id] = button
		grid.add_child(button)
	_primary_picker = _build_dyes(right, "主色（身體）", 0)
	_secondary_picker = _build_dyes(right, "副色（肚子、手腳）", 1)
	var rim_row: HBoxContainer = HBoxContainer.new()
	right.add_child(rim_row)
	var rim_name: Label = Label.new()
	rim_name.text = "邊緣光"
	rim_row.add_child(rim_name)
	_rim = HSlider.new()
	_rim.max_value = ThemeManager.MAX_RIM
	_rim.step = 0.05
	_rim.custom_minimum_size = Vector2(150, 30)
	_rim.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rim.focus_mode = Control.FOCUS_ALL if focusable else Control.FOCUS_NONE
	_rim.add_theme_stylebox_override(&"slider", _box(Color(0.42, 0.39, 0.38), 3, 3))
	_rim.value_changed.connect(_on_rim)
	rim_row.add_child(_rim)
	rim_row.add_child(_button("主題預設", _on_reset, Vector2(88, 34)))
	hide()


## Dragging turns the character sideways and tilts it a little, a double click shows the front again.
func _on_preview_input(event: InputEvent) -> void:
	var click: InputEventMouseButton = event as InputEventMouseButton
	if click != null and click.button_index == MOUSE_BUTTON_LEFT and click.double_click:
		_turn_to(FRONT)
	var drag: InputEventMouseMotion = event as InputEventMouseMotion
	if drag != null and drag.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_turn_to(_angle + drag.relative * DRAG_SPEED)


func _turn_to(angle: Vector2) -> void:
	if not angle.is_finite():
		return
	_angle = Vector2(wrapf(angle.x, -PI, PI), clampf(angle.y, -MAX_TILT, MAX_TILT))
	_stand.basis = Basis(Vector3.RIGHT, _angle.y) * Basis(Vector3.UP, _angle.x)


func open() -> void:
	if not owners.has(owner_id) and not owners.is_empty():
		owner_id = owners.keys()[0]
	for old: Node in _owner_row.get_children():
		_owner_row.remove_child(old)
		old.queue_free()
	for id: String in owners:
		var tab: Button = _button(owners[id], show_owner.bind(id), Vector2(64, 34))
		tab.toggle_mode = true
		tab.name = id
		_owner_row.add_child(tab)
	_view.render_target_update_mode = SubViewport.UPDATE_WHEN_PARENT_VISIBLE
	show()
	refresh()


func close() -> void:
	if not visible:
		return
	hide()
	for picker: ColorPickerButton in [_primary_picker, _secondary_picker]:
		if picker.get_popup() != null:
			picker.get_popup().hide()
	closed.emit()


func show_owner(id: String) -> void:
	if owners.has(id):
		owner_id = id
	refresh()


## Reads everything again from ThemeManager.
func refresh() -> void:
	if not is_node_ready():
		return
	_busy = true
	for tab: Node in _owner_row.get_children():
		(tab as Button).set_pressed_no_signal(String(tab.name) == owner_id)
	var mine: ThemeManager.Choice = ThemeManager.choice(owner_id)
	for id: StringName in _themes:
		_themes[id].set_pressed_no_signal(id == mine.theme_id)
	var look: ThemeConfig = ThemeManager.look_for(owner_id)
	_primary_picker.color = look.primary_color
	_secondary_picker.color = look.secondary_color
	_rim.set_value_no_signal(look.rim_light_energy)
	_show_preview(look)
	_busy = false


func _on_theme(id: StringName) -> void:
	ThemeManager.choose(owner_id, id)
	refresh()


func _on_dye(color: Color, slot: int) -> void:
	if _busy:
		return
	var pair: Array[Color] = ThemeManager.colors(owner_id)
	# The original look has no colours of its own yet: start from calm ones.
	if not ThemeManager.look_for(owner_id).recolor:
		pair = [DYES[1], DYES[0]]
	pair[slot] = color
	ThemeManager.set_colors(owner_id, pair[0], pair[1])
	refresh()


func _on_rim(value: float) -> void:
	if not _busy:
		ThemeManager.set_rim(owner_id, value)
		refresh()


func _on_reset() -> void:
	ThemeManager.choose(owner_id, ThemeManager.choice(owner_id).theme_id)
	refresh()


func _build_preview() -> Control:
	var frame: SubViewportContainer = SubViewportContainer.new()
	frame.stretch = true
	frame.custom_minimum_size = Vector2(210, 300)
	frame.mouse_default_cursor_shape = Control.CURSOR_DRAG
	frame.gui_input.connect(_on_preview_input)
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.transparent_bg = true
	_view.msaa_3d = Viewport.MSAA_2X
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	frame.add_child(_view)
	var air: WorldEnvironment = WorldEnvironment.new()
	air.environment = Environment.new()
	air.environment.background_mode = Environment.BG_COLOR
	air.environment.background_color = Color(0.0, 0.0, 0.0, 0.0)
	air.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	air.environment.ambient_light_color = Color(0.85, 0.88, 0.95)
	air.environment.ambient_light_energy = 0.55
	_view.add_child(air)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38.0, 32.0, 0.0)
	sun.light_energy = 1.1
	_view.add_child(sun)
	_stand = Node3D.new()
	_view.add_child(_stand)
	_turn_to(FRONT)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.keep_aspect = Camera3D.KEEP_WIDTH
	_camera.position = Vector3(0.0, 0.0, 4.0)
	_view.add_child(_camera)
	var hint: Label = Label.new()
	hint.text = "拖曳轉動角色，點兩下回正面"
	hint.add_theme_font_size_override(&"font_size", 13)
	hint.modulate.a = 0.65
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var column: VBoxContainer = VBoxContainer.new()
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(frame)
	column.add_child(hint)
	return column


func _show_preview(look: ThemeConfig) -> void:
	var path: String = str(model_of.call(owner_id)) if model_of.is_valid() else ""
	if path != _shown_model:
		_shown_model = path
		_paints.clear()
		for old: Node in _stand.get_children():
			_stand.remove_child(old)
			old.queue_free()
		var scene: PackedScene = load(path) as PackedScene if not path.is_empty() and ResourceLoader.exists(path) else null
		if scene != null:
			_add_preview(scene)
	for paint: ShaderMaterial in _paints:
		ThemeManager.paint(paint, look, path)


func _add_preview(scene: PackedScene) -> void:
	var model: Node3D = scene.instantiate() as Node3D
	if model == null:
		return
	_stand.add_child(model)
	var paint: ShaderMaterial = ShaderMaterial.new()
	paint.shader = SHADER
	paint.set_shader_parameter(&"posed", false)
	_place_arms(model)
	var bounds: AABB = AABB()
	for node: Node in model.find_children("*", "MeshInstance3D", true, false):
		var part: MeshInstance3D = node as MeshInstance3D
		var own: BaseMaterial3D = part.mesh.surface_get_material(0) as BaseMaterial3D
		if own != null and _paints.is_empty():
			paint.set_shader_parameter(&"albedo_map", own.albedo_texture)
			_paints.append(paint)
		part.material_override = paint
		var place: Transform3D = _stand.global_transform.affine_inverse() * part.global_transform
		bounds = place * part.get_aabb() if bounds.size == Vector3.ZERO else bounds.merge(place * part.get_aabb())
	model.position -= bounds.get_center()
	# Wide enough for horns and arms at every turn; the frame is taller than wide, so the height fits too.
	_camera.size = maxf(Vector2(bounds.size.x, bounds.size.z).length(), bounds.size.y * 0.6) + 0.05


## The arm parts of a model file lie inside its fat trunk; the game draws them at its sides, so do the same here.
func _place_arms(model: Node3D) -> void:
	var torso: MeshInstance3D = model.find_child("Torso", true, false) as MeshInstance3D
	var pelvis: MeshInstance3D = model.find_child("Pelvis", true, false) as MeshInstance3D
	if torso == null or pelvis == null:
		return
	var arms: Dictionary[int, Transform3D] = SpazBody.standing_arms(torso.mesh, pelvis.mesh, torso.transform.affine_inverse() * pelvis.transform)
	for index: int in arms:
		var arm: Node3D = model.find_child(String(SpazBody.PART_NAMES[index]), true, false) as Node3D
		if arm != null:
			arm.transform = torso.transform * arms[index]


func _build_dyes(parent: Control, text: String, slot: int) -> ColorPickerButton:
	var row: HBoxContainer = HBoxContainer.new()
	parent.add_child(row)
	var label: Label = Label.new()
	label.text = text
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var own: Label = Label.new()
	own.text = "自訂"
	row.add_child(own)
	var picker: ColorPickerButton = ColorPickerButton.new()
	picker.edit_alpha = false
	picker.focus_mode = Control.FOCUS_ALL if focusable else Control.FOCUS_NONE
	picker.custom_minimum_size = Vector2(52, 30)
	picker.color_changed.connect(_on_dye.bind(slot))
	row.add_child(picker)
	var dyes: GridContainer = GridContainer.new()
	dyes.columns = 8
	parent.add_child(dyes)
	for color: Color in DYES:
		var dye: Button = _button("", _on_dye.bind(color, slot), Vector2(36, 30))
		for state: StringName in [&"normal", &"hover", &"pressed"]:
			var paint: StyleBoxFlat = _box(color, 5, 0)
			paint.set_border_width_all(1 if state == &"normal" else 3)
			paint.border_color = Color(1.0, 1.0, 1.0, 0.25 if state == &"normal" else 0.9)
			dye.add_theme_stylebox_override(state, paint)
		dyes.add_child(dye)
	return picker


func _theme_button(entry: ThemeConfig) -> Button:
	var button: Button = _button(entry.display_name if not entry.display_name.is_empty() else String(entry.theme_id),
		_on_theme.bind(entry.theme_id), CELL)
	button.toggle_mode = true
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.icon = _swatch(entry)
	return button


## Main and second colour side by side; the original shows a neutral pair.
func _swatch(entry: ThemeConfig) -> Texture2D:
	var picture: Image = Image.create(64, 16, false, Image.FORMAT_RGB8)
	picture.fill(entry.primary_color if entry.recolor else Color(0.62, 0.42, 0.28))
	picture.fill_rect(Rect2i(42, 0, 22, 16), entry.secondary_color if entry.recolor else Color(0.90, 0.80, 0.66))
	return ImageTexture.create_from_image(picture)


func _button(text: String, action: Callable, least: Vector2) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.custom_minimum_size = least
	button.focus_mode = Control.FOCUS_ALL if focusable else Control.FOCUS_NONE
	button.pressed.connect(action)
	if focusable:
		var ring: StyleBoxFlat = _box(Color(0, 0, 0, 0), 6, 4)
		ring.draw_center = false
		ring.set_border_width_all(3)
		ring.border_color = MenuStyle.FOCUS
		button.add_theme_stylebox_override(&"focus", ring)
	button.add_theme_stylebox_override(&"normal", _box(Color(0.22, 0.20, 0.20), 6, 4))
	button.add_theme_stylebox_override(&"hover", _box(Color(0.30, 0.28, 0.27), 6, 4))
	var on: StyleBoxFlat = _box(Color(0.36, 0.30, 0.24), 6, 4)
	on.set_border_width_all(2)
	on.border_color = Color(0.93, 0.78, 0.50)
	button.add_theme_stylebox_override(&"pressed", on)
	button.add_theme_stylebox_override(&"hover_pressed", on)
	return button


func _box(color: Color, corner: int, margin: int) -> StyleBoxFlat:
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(corner)
	box.set_content_margin_all(margin)
	return box
