class_name HitFeedback
extends Node3D
## The original's extra hit feedback (bascenev1lib/actor/spaz.py HitMessage, scene_v1/node/spaz_node.cc),
## driven by EventBus.entity_damaged:
## - Punches: sweat drops thrown up and along the punch (count 1 + damage * 0.04, at most 30), a 60 ms
##   orange flash and light at the fist (bigger with damage), and from 35% of full health a red
##   "-NN%" that drifts along the punch for 1 s, fading over the last 0.3 s.
## - Any change of health: a life bar above the torso for 2 s (fading as o^2). Green is what is left,
##   red the part just lost, which shrinks 0.4 s after the change at 0.03 per original step.
## Damage is compared in the original's units (1000 = full health).

const SOURCE_STEP: float = 0.008
const ORIGINAL_FULL_HEALTH: float = 1000.0
## Every damage count, a lethal hit too (PO 2026-12-23; the original greys that one).
const COUNT_COLOR := Color(1.0, 0.25, 0.25)
const FLASH_COLOR := Color(1.0, 0.8, 0.4)
const FLASH_SECONDS: float = 0.06
const SWEAT_MAX: int = 30
const DAMAGE_COUNT_FROM: float = 350.0
const DAMAGE_COUNT_SECONDS: float = 1.0
const BAR_SECONDS: float = 2.0
const BAR_SHRINK_DELAY: float = 0.4
const BAR_SHRINK_PER_STEP: float = 0.03
## Original bar: 0.5 m wide, 0.05 m tall, its left end 0.25 m left of and 1.35 m above the torso.
const BAR_SIZE := Vector2(0.5, 0.05)
const BAR_HEIGHT: float = 1.35
## Bursts alive at once; more are dropped rather than slowing the frame.
const MAX_BURSTS: int = 24

@export var enabled: bool = true

## entity id -> {"entity", "hurt", "smoothed", "changed", "health", "bar"}
var _bars: Dictionary[int, Dictionary] = {}
## {"node", "left"} for flashes, sweat and damage counts.
var _bursts: Array[Dictionary] = []
var _clock: float = 0.0
var _sweat_mesh: SphereMesh
var _sweat_material: StandardMaterial3D
var _glow: Texture2D


func _enter_tree() -> void:
	if not EventBus.entity_damaged.is_connected(_on_damaged):
		EventBus.entity_damaged.connect(_on_damaged)


func _exit_tree() -> void:
	if EventBus.entity_damaged.is_connected(_on_damaged):
		EventBus.entity_damaged.disconnect(_on_damaged)


func _ready() -> void:
	_sweat_material = StandardMaterial3D.new()
	_sweat_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_sweat_material.albedo_color = Color(0.75, 0.88, 1.0, 0.75)
	_sweat_material.roughness = 0.1
	_sweat_material.vertex_color_use_as_albedo = true
	_sweat_mesh = SphereMesh.new()
	_sweat_mesh.radius = 0.025
	_sweat_mesh.height = 0.05
	_sweat_mesh.radial_segments = 6
	_sweat_mesh.rings = 3
	_sweat_mesh.material = _sweat_material
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(1, 1, 1, 0))
	var glow := GradientTexture2D.new()
	glow.gradient = gradient
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(0.5, 0.0)
	glow.width = 64
	glow.height = 64
	_glow = glow


func bar_count() -> int:
	return _bars.size()


func burst_count() -> int:
	return _bursts.size()


func _on_damaged(entity: Node3D, damage: float, _stun: float, source: Node3D, weapon: StringName) -> void:
	if not enabled or not is_instance_valid(entity) or not is_finite(damage) or damage <= 0.0:
		return
	var health: HealthComponent = entity.get_node_or_null(^"Health") as HealthComponent
	if health == null or health.max_health() <= 0.0:
		return
	_track(entity, health)
	if weapon != &"punch":
		return
	var amount: float = damage / health.max_health() * ORIGINAL_FULL_HEALTH
	var body: SpazBody = entity as SpazBody
	var centre: Vector3 = body.torso().global_position if body != null and body.torso() != null else entity.global_position
	var from: Vector3 = source.global_position if is_instance_valid(source) else centre - entity.global_basis.z
	var along: Vector3 = Vector3(centre.x - from.x, 0.0, centre.z - from.z)
	along = along.normalized() if along.length_squared() > 0.0001 else Vector3.FORWARD
	# The fist meets the body on the attacker's side.
	var at: Vector3 = centre - along * 0.2
	_sweat(at, along, amount)
	_flash(at + along * 0.02, amount)
	if amount >= DAMAGE_COUNT_FROM:
		_damage_count("-%d%%" % int(amount / 10.0), at, along)


func _track(entity: Node3D, health: HealthComponent) -> void:
	var id: int = entity.get_instance_id()
	if not _bars.has(id):
		_bars[id] = {"entity": weakref(entity), "hurt": 0.0, "smoothed": 0.0, "changed": -INF,
			"health": health.max_health(), "bar": null}


func _process(delta: float) -> void:
	var dt: float = clampf(delta, 0.0, 0.1) if is_finite(delta) else 0.0
	_clock += dt
	for burst: Dictionary in _bursts.duplicate():
		burst["left"] = float(burst["left"]) - dt
		var node: Node3D = burst["node"]
		if not is_instance_valid(node) or float(burst["left"]) <= 0.0:
			if is_instance_valid(node):
				node.queue_free()
			_bursts.erase(burst)
		elif burst.has("count"):
			_move_count(burst)
	if not enabled:
		for id: int in _bars.keys():
			_drop_bar(id)
		return
	for id: int in _bars.keys():
		_update_bar(id, dt)


func _update_bar(id: int, dt: float) -> void:
	var entry: Dictionary = _bars[id]
	var entity: Node3D = (entry["entity"] as WeakRef).get_ref() as Node3D
	var health: HealthComponent = entity.get_node_or_null(^"Health") as HealthComponent if is_instance_valid(entity) else null
	if health == null or not entity.is_inside_tree():
		_drop_bar(id)
		return
	var now_health: float = 0.0 if health.is_dead else health.current_health
	var hurt: float = clampf(1.0 - now_health / maxf(health.max_health(), 0.001), 0.0, 1.0)
	if not is_equal_approx(hurt, float(entry["hurt"])):
		entry["hurt"] = hurt
		entry["changed"] = _clock
	var since: float = _clock - float(entry["changed"])
	if since > BAR_SHRINK_DELAY:
		var step: float = BAR_SHRINK_PER_STEP * dt / SOURCE_STEP
		entry["smoothed"] = move_toward(float(entry["smoothed"]), hurt, step)
	if since >= BAR_SECONDS:
		if entry["bar"] != null:
			(entry["bar"] as Node3D).queue_free()
			entry["bar"] = null
		if since > BAR_SECONDS + 5.0 and is_equal_approx(float(entry["smoothed"]), hurt) and hurt <= 0.0:
			_bars.erase(id)
		return
	if entry["bar"] == null:
		entry["bar"] = _make_bar()
	var bar: Node3D = entry["bar"]
	var body: SpazBody = entity as SpazBody
	var centre: Vector3 = body.torso().global_position if body != null and body.torso() != null else entity.global_position
	bar.global_position = centre + Vector3(0.0, BAR_HEIGHT, -0.2)
	var fade: float = 1.0 - since / BAR_SECONDS
	fade *= fade
	var smoothed: float = float(entry["smoothed"])
	var p_left: float = 1.0 - maxf(hurt, smoothed)
	var p_right: float = 1.0 - minf(hurt, smoothed)
	if since < 0.1:
		# A glimpse of green before the lost part turns red.
		p_left += (p_right - p_left) * (1.0 - since / 0.1)
	var flicker: bool = health.is_dead and int(_clock / SOURCE_STEP) % 10 < 5
	_set_segment(bar, 0, 0.0, 1.0, Color(0.0, 0.0, 0.0, 0.3 * fade), 1.1, 2.0)
	# The original draws premultiplied (0, 0.35, 0, 0.3): green brighter than its own cover.
	_set_segment(bar, 1, 0.0, p_left, Color(0.1, 1.0, 0.1, 0.4 * fade))
	_set_segment(bar, 2, p_left, p_right, Color(1.0, 0.3 if flicker else 0.0, 0.0, fade))
	_set_segment(bar, 3, p_right, 1.0, Color(0.55 if flicker else 0.01, 0.0, 0.0, 0.4 * fade))


func _drop_bar(id: int) -> void:
	var bar: Variant = _bars[id].get("bar")
	if bar != null and is_instance_valid(bar):
		(bar as Node3D).queue_free()
	_bars.erase(id)


## A billboard holding the background and the three coloured parts, drawn over everything.
func _make_bar() -> Node3D:
	var bar := Node3D.new()
	bar.name = "LifeBar"
	add_child(bar)
	var pivot := Node3D.new()
	pivot.name = "Parts"
	bar.add_child(pivot)
	for i: int in 4:
		var part := MeshInstance3D.new()
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		part.mesh = quad
		var paint := StandardMaterial3D.new()
		paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		paint.no_depth_test = true
		paint.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		paint.billboard_keep_scale = true
		paint.render_priority = i
		part.material_override = paint
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(part)
	return bar


## Part `index` spans from..to of the bar (0 left, 1 right); width and height scale the background.
func _set_segment(bar: Node3D, index: int, from: float, to: float, color: Color,
		width: float = 1.0, height: float = 1.0) -> void:
	var part: MeshInstance3D = bar.get_child(0).get_child(index) as MeshInstance3D
	var span: float = maxf(to - from, 0.0) * width
	part.visible = span > 0.0005 and color.a > 0.002
	if not part.visible:
		return
	# Billboards keep scale but not offset direction, so the offset is applied in view space by the
	# quad's own transform: place the centre along the bar and stretch the quad.
	var centre: float = (from + to) * 0.5 - 0.5
	var quad := part.mesh as QuadMesh
	if quad.size != Vector2(span * BAR_SIZE.x, BAR_SIZE.y * height):
		var fresh := QuadMesh.new()
		fresh.size = Vector2(span * BAR_SIZE.x, BAR_SIZE.y * height)
		fresh.center_offset = Vector3(centre * BAR_SIZE.x, 0.0, 0.0)
		part.mesh = fresh
	elif not is_equal_approx(quad.center_offset.x, centre * BAR_SIZE.x):
		quad.center_offset = Vector3(centre * BAR_SIZE.x, 0.0, 0.0)
	(part.material_override as StandardMaterial3D).albedo_color = color


func _sweat(at: Vector3, along: Vector3, amount: float) -> void:
	var count: int = mini(SWEAT_MAX, 1 + int(amount * 0.04))
	if count <= 0 or _bursts.size() >= MAX_BURSTS:
		return
	var drops := GPUParticles3D.new()
	drops.name = "Sweat"
	drops.one_shot = true
	drops.amount = count
	drops.lifetime = 1.0
	drops.explosiveness = 1.0
	drops.local_coords = false
	drops.draw_pass_1 = _sweat_mesh
	var process := ParticleProcessMaterial.new()
	var launch: Vector3 = along * 1.3 + Vector3.UP * 5.0
	process.direction = launch.normalized()
	process.spread = 20.0
	process.initial_velocity_min = launch.length() * 0.6
	process.initial_velocity_max = launch.length() * 1.1
	process.gravity = Vector3(0.0, -9.8, 0.0)
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.1
	process.scale_min = 0.6
	process.scale_max = 1.3
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_offset(1, 1.0)
	fade.set_color(1, Color(1, 1, 1, 0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	drops.process_material = process
	add_child(drops)
	drops.global_position = at
	drops.emitting = true
	_bursts.append({"node": drops, "left": drops.lifetime + 0.1})


func _flash(at: Vector3, amount: float) -> void:
	if _bursts.size() >= MAX_BURSTS:
		return
	var hurtiness: float = amount * 0.003
	var flash := Node3D.new()
	flash.name = "PunchFlash"
	add_child(flash)
	flash.global_position = at
	var light := OmniLight3D.new()
	light.light_color = FLASH_COLOR
	light.omni_range = (0.12 + hurtiness * 0.12) * 8.0
	light.light_energy = 0.3 * (1.0 + hurtiness) * 6.0
	light.shadow_enabled = false
	flash.add_child(light)
	var glow := Sprite3D.new()
	glow.texture = _glow
	glow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	glow.shaded = false
	glow.no_depth_test = true
	glow.modulate = FLASH_COLOR
	var size: float = 0.17 + 0.17 * hurtiness
	glow.pixel_size = size * 2.0 / 64.0
	glow.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
	glow.render_priority = 10
	flash.add_child(glow)
	_bursts.append({"node": flash, "left": FLASH_SECONDS})


func _damage_count(text: String, at: Vector3, along: Vector3) -> void:
	if _bursts.size() >= MAX_BURSTS:
		return
	var label := Label3D.new()
	label.name = "DamageCount"
	label.text = text
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = false
	label.font_size = 64
	label.pixel_size = 0.0035
	label.outline_size = 12
	label.outline_modulate = Color(0, 0, 0, 0.7)
	label.modulate = COUNT_COLOR
	label.render_priority = 20
	label.outline_render_priority = 19
	add_child(label)
	label.global_position = at
	# The original drifts it along the punch 0.07, 0.035, ... (about 0.14 in all) over its life.
	var direction: Vector3 = (along + Vector3.UP * 0.5).normalized()
	_bursts.append({"node": label, "left": DAMAGE_COUNT_SECONDS, "count": true, "from": at, "along": direction})


func _move_count(burst: Dictionary) -> void:
	var label: Label3D = burst["node"]
	var age: float = DAMAGE_COUNT_SECONDS - float(burst["left"])
	var t: float = clampf(age / DAMAGE_COUNT_SECONDS, 0.0, 1.0)
	# Sum of 0.07 * 0.5^i over the first 6 * t steps, as a smooth curve.
	var travel: float = 0.14 * (1.0 - pow(0.5, 6.0 * t))
	label.global_position = (burst["from"] as Vector3) + (burst["along"] as Vector3) * travel
	var opacity: float = 1.0 if t < 0.7 else 1.0 - (t - 0.7) / 0.3
	label.modulate.a = opacity
	label.outline_modulate.a = 0.7 * opacity
