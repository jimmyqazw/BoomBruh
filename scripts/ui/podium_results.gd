class_name PodiumResults
extends Control
## The end of a series (T-705): the top three on a felt podium in their own characters and colours (a small 3D stage
## of its own, apart from the arena), the winner on a ribbon, the awards beside it (MVP, most knock-outs, most
## falls, most self-blasts; or the co-op stars), and "continue". Places, names and models come from the caller.
##   podium.show_results(title, [{name, model, owner, place, line}], ["MVP：小熊 12 分", …])

signal continued
## One of the buttons added with offer().
signal chose(id: StringName)

const SHADER: Shader = preload("res://assets/materials/spaz_parts.gdshader")
const BLOCK_HEIGHTS: Array[float] = [1.35, 1.05, 0.8]
## Where 1st, 2nd and 3rd stand, left to right as 2 – 1 – 3.
const BLOCK_X: Array[float] = [0.0, -1.35, 1.35]
const BLOCK_COLORS: Array[Color] = [Color(0.78, 0.60, 0.26), Color(0.60, 0.58, 0.55), Color(0.62, 0.36, 0.22)]
const TURN_SPEED: float = 0.35

var _view: SubViewport
var _stage: Node3D
var _title: Label
var _awards: Label
var _continue: Button
var _buttons: HBoxContainer
var _offers: Array[StringName] = []
var _models: Array[Node3D] = []
var _time: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	theme = MenuStyle.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var frame: SubViewportContainer = SubViewportContainer.new()
	frame.stretch = true
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(frame)
	_view = SubViewport.new()
	_view.own_world_3d = true
	_view.msaa_3d = Viewport.MSAA_2X
	frame.add_child(_view)
	_build_stage()
	var top: VBoxContainer = VBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH
	top.offset_top = 22.0
	add_child(top)
	_title = Label.new()
	HudStyle.ribbon(_title, 44)
	top.add_child(_title)
	var side: PanelContainer = PanelContainer.new()
	side.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	side.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	side.grow_vertical = Control.GROW_DIRECTION_BEGIN
	side.offset_right = -28.0
	side.offset_bottom = -26.0
	add_child(side)
	_awards = Label.new()
	_awards.add_theme_font_size_override(&"font_size", 20)
	side.add_child(_awards)
	_continue = Button.new()
	_continue.text = "繼續"
	_continue.custom_minimum_size = Vector2(220, 0)
	_continue.pressed.connect(func() -> void: continued.emit())
	_buttons = HBoxContainer.new()
	_buttons.add_theme_constant_override(&"separation", 14)
	_buttons.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_buttons.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_buttons.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_buttons.offset_bottom = -26.0
	add_child(_buttons)
	_buttons.add_child(_continue)


func _process(delta: float) -> void:
	_time += delta
	for i: int in _models.size():
		if is_instance_valid(_models[i]):
			_models[i].rotation.y = PI + sin(_time * TURN_SPEED + i) * 0.5


func _unhandled_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		if _offers.has(&"leave"):
			chose.emit(&"leave")
		else:
			continued.emit()


## Another button beside "continue": the way out on its left, the rest on its right.
func offer(id: StringName, text: String) -> void:
	var button: Button = MenuStyle.button(text, func() -> void: chose.emit(id))
	button.custom_minimum_size = Vector2(170, 0)
	_buttons.add_child(button)
	if id == &"leave":
		_buttons.move_child(button, 0)
	_offers.append(id)


func name_continue(text: String) -> void:
	_continue.text = text


## `places`: up to three {name, model (file), owner (ThemeManager), place (1-3), line (under the name)}.
func show_results(title: String, places: Array[Dictionary], awards: PackedStringArray) -> void:
	_title.text = title
	_awards.text = "\n".join(awards) if not awards.is_empty() else ""
	(_awards.get_parent() as Control).visible = not awards.is_empty()
	for model: Node3D in _models:
		if is_instance_valid(model):
			model.queue_free()
	_models.clear()
	for old: Node in _stage.get_children():
		if old.has_meta(&"name_tag"):
			old.queue_free()
	for entry: Dictionary in places:
		var place: int = clampi(int(entry.get("place", 1)), 1, 3)
		var top: Vector3 = Vector3(BLOCK_X[place - 1], BLOCK_HEIGHTS[place - 1], 0)
		var model: Node3D = _model(str(entry.get("model", "")), str(entry.get("owner", "")))
		if model != null:
			model.position = top
			_models.append(model)
		var tag: Label3D = Label3D.new()
		tag.set_meta(&"name_tag", true)
		tag.text = "%s・%s" % [entry.get("name", ""), entry.get("line", "")] if not str(entry.get("line", "")).is_empty() \
			else str(entry.get("name", ""))
		tag.font = HudStyle.font()
		tag.font_size = 40
		tag.outline_size = 10
		tag.modulate = HudStyle.INK
		tag.outline_modulate = HudStyle.EDGE
		tag.pixel_size = 0.0034
		tag.position = Vector3(top.x, 0.2, 0.56)
		_stage.add_child(tag)
	_continue.grab_focus.call_deferred()


## How many characters stand on the podium (tests).
func standing() -> int:
	return _models.filter(func(m: Node3D) -> bool: return is_instance_valid(m)).size()


func _build_stage() -> void:
	_stage = Node3D.new()
	_view.add_child(_stage)
	var world: WorldEnvironment = WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.20, 0.15, 0.12)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color(0.62, 0.58, 0.55)
	_stage.add_child(world)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -24, 0)
	sun.shadow_enabled = true
	_stage.add_child(sun)
	var camera: Camera3D = Camera3D.new()
	camera.fov = 38.0
	_stage.add_child(camera)
	camera.look_at_from_position(Vector3(0, 2.4, 6.6), Vector3(0, 1.3, 0))
	camera.current = true
	var floor_mesh: MeshInstance3D = MeshInstance3D.new()
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(30, 30)
	floor_mesh.mesh = plane
	floor_mesh.material_override = _felt(Color(0.33, 0.24, 0.19))
	_stage.add_child(floor_mesh)
	for i: int in 3:
		var block: MeshInstance3D = MeshInstance3D.new()
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(1.25, BLOCK_HEIGHTS[i], 1.1)
		block.mesh = box
		block.material_override = _felt(BLOCK_COLORS[i])
		block.position = Vector3(BLOCK_X[i], BLOCK_HEIGHTS[i] * 0.5, 0)
		_stage.add_child(block)
		var number: Label3D = Label3D.new()
		number.text = str(i + 1)
		number.font = HudStyle.font()
		number.font_size = 96
		number.outline_size = 18
		number.modulate = HudStyle.INK
		number.outline_modulate = HudStyle.EDGE
		number.pixel_size = 0.0038
		number.position = Vector3(BLOCK_X[i], BLOCK_HEIGHTS[i] - 0.26, 0.56)
		_stage.add_child(number)


func _felt(color: Color) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	return material


func _model(path: String, owner: String) -> Node3D:
	return stand_model(_stage, path, owner)


## The character as it looks in the game: its model with arms at its sides, painted with the owner's colours,
## feet on y = 0 of a new holder under `parent` (also the party lobby's stage, T-707).
static func stand_model(parent: Node3D, path: String, owner: String) -> Node3D:
	var scene: PackedScene = load(ModelQuality.path(path)) as PackedScene if not path.is_empty() and ResourceLoader.exists(path) else null
	var model: Node3D = scene.instantiate() as Node3D if scene != null else null
	if model == null:
		return null
	var holder: Node3D = Node3D.new()
	parent.add_child(holder)
	holder.add_child(model)
	var torso: MeshInstance3D = model.find_child("Torso", true, false) as MeshInstance3D
	var pelvis: MeshInstance3D = model.find_child("Pelvis", true, false) as MeshInstance3D
	if torso != null and pelvis != null:
		var arms: Dictionary[int, Transform3D] = SpazBody.standing_arms(torso.mesh, pelvis.mesh, torso.transform.affine_inverse() * pelvis.transform)
		for index: int in arms:
			var arm: Node3D = model.find_child(String(SpazBody.PART_NAMES[index]), true, false) as Node3D
			if arm != null:
				arm.transform = torso.transform * arms[index]
	var paint: ShaderMaterial = ShaderMaterial.new()
	paint.shader = SHADER
	paint.set_shader_parameter(&"posed", false)
	var lowest: float = INF
	for node: Node in model.find_children("*", "MeshInstance3D", true, false):
		var part: MeshInstance3D = node as MeshInstance3D
		var own: BaseMaterial3D = part.mesh.surface_get_material(0) as BaseMaterial3D
		if own != null and paint.get_shader_parameter(&"albedo_map") == null:
			paint.set_shader_parameter(&"albedo_map", own.albedo_texture)
		part.material_override = paint
		var box: AABB = (holder.global_transform.affine_inverse() * part.global_transform) * part.get_aabb()
		lowest = minf(lowest, box.position.y)
	ThemeManager.paint(paint, ThemeManager.look_for(owner if not owner.is_empty() else GameSession.BOT_OWNER), path)
	if is_finite(lowest):
		model.position.y -= lowest
	return holder
